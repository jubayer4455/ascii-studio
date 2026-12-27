-- ============================================================================
-- ASCII Studio — Dedicated Supabase Schema & Unlisted Privacy Model
-- Safe to re-run (idempotent). Run inside a NEW, dedicated Supabase project.
-- ============================================================================

-- 1. Core Table
create table if not exists public.portraits (
  id text primary key check (id ~ '^[a-zA-Z0-9_-]{3,64}$'),
  owner_id uuid references auth.users(id) on delete cascade default auth.uid(),
  title text not null default 'Untitled Portrait',
  message text not null default '',
  image_data text not null,
  settings jsonb not null default '{}'::jsonb,
  views bigint not null default 0,
  max_views integer check (max_views is null or max_views >= 1),
  expires_at timestamptz,
  passcode_hash text,
  is_public boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

-- 2. Safe Upgrade Migrations (if upgrading an earlier table version)
alter table public.portraits add column if not exists owner_id uuid references auth.users(id) on delete cascade default auth.uid();
alter table public.portraits add column if not exists title text not null default 'Untitled Portrait';
alter table public.portraits add column if not exists message text not null default '';
alter table public.portraits add column if not exists image_data text;
alter table public.portraits add column if not exists settings jsonb not null default '{}'::jsonb;
alter table public.portraits add column if not exists views bigint not null default 0;
alter table public.portraits add column if not exists max_views integer;
alter table public.portraits add column if not exists expires_at timestamptz;
alter table public.portraits add column if not exists passcode_hash text;
alter table public.portraits add column if not exists is_public boolean not null default true;
alter table public.portraits add column if not exists created_at timestamptz not null default now();
alter table public.portraits add column if not exists updated_at timestamptz not null default now();

do $$
begin
  if not exists (
    select 1 from pg_constraint
    where conname = 'portraits_max_views_check'
      and conrelid = 'public.portraits'::regclass
  ) then
    alter table public.portraits
      add constraint portraits_max_views_check
      check (max_views is null or max_views >= 1);
  end if;
exception
  when duplicate_object then null;
end $$;

-- 3. updated_at Trigger
create or replace function public.set_portraits_updated_at()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  new.updated_at := now();
  return new;
end;
$$;

drop trigger if exists trg_portraits_updated_at on public.portraits;
create trigger trg_portraits_updated_at
before update on public.portraits
for each row
execute function public.set_portraits_updated_at();

-- 4. Owner Index
create index if not exists idx_portraits_owner_created
  on public.portraits (owner_id, created_at desc);

-- 5. Strict Owner-Only Row Level Security (Zero Direct Public/Anon Listing)
alter table public.portraits enable row level security;

-- Drop any legacy or previous policies idempotently
drop policy if exists "Public portraits are viewable by everyone" on public.portraits;
drop policy if exists "Anyone can view public portraits" on public.portraits;
drop policy if exists "portraits_public_read" on public.portraits;
drop policy if exists "portraits_select_public" on public.portraits;
drop policy if exists "portraits_owner_select" on public.portraits;
drop policy if exists "portraits_owner_insert" on public.portraits;
drop policy if exists "portraits_owner_update" on public.portraits;
drop policy if exists "portraits_owner_delete" on public.portraits;

create policy "portraits_owner_select"
  on public.portraits
  for select
  to authenticated
  using (auth.uid() = owner_id);

create policy "portraits_owner_insert"
  on public.portraits
  for insert
  to authenticated
  with check (auth.uid() = owner_id);

create policy "portraits_owner_update"
  on public.portraits
  for update
  to authenticated
  using (auth.uid() = owner_id)
  with check (auth.uid() = owner_id);

create policy "portraits_owner_delete"
  on public.portraits
  for delete
  to authenticated
  using (auth.uid() = owner_id);

-- Revoke all direct table access from anon & public
revoke all on table public.portraits from public;
revoke all on table public.portraits from anon;
grant select, insert, update, delete on table public.portraits to authenticated;

-- Remove legacy view increment helper if present
drop function if exists public.increment_portrait_views(text);

-- 6. Single-Row Unlisted Viewer RPC (Zero Login Required for Link Holder)
create or replace function public.get_portrait_by_link(
  p_id text,
  p_passcode_hash text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_row public.portraits%rowtype;
  v_updated public.portraits%rowtype;
begin
  -- Validate exact slug/token format (3..64 URL-safe chars)
  if p_id is null or p_id !~ '^[a-zA-Z0-9_-]{3,64}$' then
    return jsonb_build_object('status', 'not_found');
  end if;

  select *
    into v_row
    from public.portraits
   where id = p_id;

  if not found then
    return jsonb_build_object('status', 'not_found');
  end if;

  -- Authenticated owner preview bypasses lock/expiry/limit/passcode without incrementing views
  if auth.uid() is not null and v_row.owner_id is not null and auth.uid() = v_row.owner_id then
    return jsonb_build_object(
      'status', 'ok',
      'is_owner', true,
      'portrait', jsonb_build_object(
        'id', v_row.id,
        'title', v_row.title,
        'message', v_row.message,
        'image_data', v_row.image_data,
        'settings', v_row.settings,
        'views', v_row.views,
        'max_views', v_row.max_views,
        'expires_at', v_row.expires_at,
        'is_public', v_row.is_public,
        'created_at', v_row.created_at
      )
    );
  end if;

  -- Enforce unlisted privacy gates in strict order
  if not v_row.is_public then
    return jsonb_build_object('status', 'revoked');
  end if;

  if v_row.expires_at is not null and v_row.expires_at <= now() then
    return jsonb_build_object('status', 'expired');
  end if;

  if v_row.max_views is not null and v_row.views >= v_row.max_views then
    return jsonb_build_object('status', 'limit_reached');
  end if;

  if v_row.passcode_hash is not null and length(v_row.passcode_hash) > 0 then
    if p_passcode_hash is null or length(trim(p_passcode_hash)) = 0 then
      return jsonb_build_object('status', 'passcode_required');
    end if;
    if lower(trim(p_passcode_hash)) <> lower(v_row.passcode_hash) then
      return jsonb_build_object('status', 'wrong_passcode');
    end if;
  end if;

  -- Atomic view increment re-verifying active state & view cap under concurrency
  update public.portraits
     set views = views + 1
   where id = p_id
     and is_public = true
     and (expires_at is null or expires_at > now())
     and (max_views is null or views < max_views)
  returning * into v_updated;

  if not found then
    select * into v_row from public.portraits where id = p_id;
    if not found then
      return jsonb_build_object('status', 'not_found');
    elsif not v_row.is_public then
      return jsonb_build_object('status', 'revoked');
    elsif v_row.expires_at is not null and v_row.expires_at <= now() then
      return jsonb_build_object('status', 'expired');
    else
      return jsonb_build_object('status', 'limit_reached');
    end if;
  end if;

  -- Return ONLY safe viewer fields (NEVER owner_id or passcode_hash)
  return jsonb_build_object(
    'status', 'ok',
    'is_owner', false,
    'portrait', jsonb_build_object(
      'id', v_updated.id,
      'title', v_updated.title,
      'message', v_updated.message,
      'image_data', v_updated.image_data,
      'settings', v_updated.settings,
      'views', v_updated.views,
      'max_views', v_updated.max_views,
      'expires_at', v_updated.expires_at,
      'is_public', v_updated.is_public,
      'created_at', v_updated.created_at
    )
  );
end;
$$;

revoke all on function public.get_portrait_by_link(text, text) from public;
grant execute on function public.get_portrait_by_link(text, text) to anon, authenticated;

-- 7. Moving Video Storage Bucket (Required for Shareable Video Links)
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values (
  'portrait-videos',
  'portrait-videos',
  true,
  52428800,
  array['video/mp4', 'video/webm', 'video/quicktime', 'video/x-m4v']
)
on conflict (id) do update
  set public = true,
      file_size_limit = excluded.file_size_limit,
      allowed_mime_types = excluded.allowed_mime_types;

drop policy if exists "portrait_videos_owner_select" on storage.objects;
drop policy if exists "portrait_videos_owner_insert" on storage.objects;
drop policy if exists "portrait_videos_owner_update" on storage.objects;
drop policy if exists "portrait_videos_owner_delete" on storage.objects;

-- Only authenticated owners can select/upload/update/delete inside their own <uid>/ folder
-- (SELECT is required by Supabase Storage upsert: true).
-- No anon SELECT policy is created, preventing bucket directory listing while public
-- unguessable link URLs stream directly with HTTP Range support.
create policy "portrait_videos_owner_select"
  on storage.objects
  for select
  to authenticated
  using (
    bucket_id = 'portrait-videos'
    and (storage.foldername(name))[1] = auth.uid()::text
  );

create policy "portrait_videos_owner_insert"
  on storage.objects
  for insert
  to authenticated
  with check (
    bucket_id = 'portrait-videos'
    and (storage.foldername(name))[1] = auth.uid()::text
  );

create policy "portrait_videos_owner_update"
  on storage.objects
  for update
  to authenticated
  using (
    bucket_id = 'portrait-videos'
    and (storage.foldername(name))[1] = auth.uid()::text
  )
  with check (
    bucket_id = 'portrait-videos'
    and (storage.foldername(name))[1] = auth.uid()::text
  );

create policy "portrait_videos_owner_delete"
  on storage.objects
  for delete
  to authenticated
  using (
    bucket_id = 'portrait-videos'
    and (storage.foldername(name))[1] = auth.uid()::text
  );
