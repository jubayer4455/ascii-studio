# ASCII Studio

Production-ready **Living Colored ASCII Art Portrait Studio** with an authenticated Admin Studio (`#/admin`) and **private, unlisted shareable links** (`/?p=<token>` and `/#/p/<token>`) where recipients view portraits with **zero login required**.

Zero build step required — pure HTML, CSS, and Canvas2D JavaScript deployed directly to GitHub Pages and backed by a **new, dedicated Supabase project**.

---

## Key Features

- **Luxury Pure-Black (`#000000`) Stage:** Frosted-glass controls, DPR-scaled monospace canvas, `<meta name="robots" content="noindex, nofollow">` and `<meta name="referrer" content="no-referrer">`.
- **White Outline Falling Hearts (Stroke-Only):** Every reveal heart, ambient falling heart, and fingertip trail heart is drawn exclusively as a pure-white cubic Bezier stroke (`ctx.stroke()` only, zero `ctx.fill()`).
- **Living Portrait Physics Engine:**
  - **Dual-Density HD Face Focus:** Live `2×2` micro-ASCII sub-cells inside the face oval for sharp facial likeness without blocking animation.
  - **Zero-Click AI Face Landmarks + 3-Click Manual Calibration:** MediaPipe `FaceLandmarker` auto-detects eyes, irises, and chin so portraits blink naturally and track cursor / touch / mobile gyroscope tilt (`deviceorientation`).
  - **Soft Breathing, Hair Breeze & Sub-pixel Flyaway Wisps (`- / | \ ~`):** ~60px BFS soft edge feathering, local unsharp detail boost, `3%–97%` percentile auto-tone, cinematic eye close-up pull-back intro, `1/3`-res additive Cinema Bloom, and Hold-to-Peek original photo cross-fade.
- **6 Reveal Presets:** `Falling Hearts (Outline)` *(default)*, `Center Bloom`, `Radial Scatter`, `Scanline Sweep`, `Glitch Decode`, `Spiral Vortex`.
- **6 Character Modes & 6 Color Themes:** `Classic ASCII`, `Custom Name / Text` (up to 40 chars), `Binary (01)`, `Heart Symbols`, `Halftone Dots`, `Shade Blocks`; `Truecolor RGB`, `Rose Romantic`, `Luxury Gold`, `Cyberpunk Neon`, `Retro Amber`, `Mono Silver`.
- **Audio-Reactive Web Audio Engine:** `Silent`, `Dreamy Music Box` *(default)*, `Soft Piano Pad`, `Subtle Decode Chimes`, or validated `http(s)://` `Custom Audio URL` with `AnalyserNode` shimmer pulse and autoplay-safe **Tap for Sound** pill.
- **3 Input Sources + Smart AI Cutout + Direct Exporters:**
  - `Photo` (JPEG `920px` auto-compression; preserves `PNG` alpha for cutouts), `Video Clip` live ASCII + frame capture, `Live Camera` front/rear flip + snapshot.
  - Lazy MediaPipe `ImageSegmenter` (`selfie_segmenter` float16) with mask-polarity sanity check and graceful offline flood-fill fallback.
  - Direct 30fps `MediaRecorder` Video Export (`9:16`, `1:1`, `16:9` for `6s`, `9s`, `12s` in MP4/WebM) and 100% self-contained **Standalone Single-File HTML** export.

---

## Routes

| Route | Access | Purpose |
|---|---|---|
| `/` | Public | Ambient ASCII wave + white outline hearts landing page & case-preserving token/URL input |
| `/?p=<token>` or `/#/p/<token>` | **Unlisted (Zero Login)** | Private portrait viewer via `get_portrait_by_link` RPC (supports passcode unlock, view caps, expiry, revocation) |
| `#/admin` | **Supabase Auth Only** | Studio Editor, My Portraits manager (Share QR, Lock/Unlock, Edit, Standalone HTML, Delete), and Hosting & DB tools |

---

## Dedicated Supabase Setup & Security Checklist

1. **Create a NEW, dedicated Supabase project** at [supabase.com](https://supabase.com) (never reuse an unrelated production database).
2. Open **SQL Editor** in Supabase, paste the full contents of [`supabase/schema.sql`](supabase/schema.sql), and click **Run**.
3. Open [`config.js`](config.js) and paste **only** your new project's **Project URL** (`supabaseUrl`) and **public `anon` / publishable key** (`supabaseAnonKey`).
   - **NEVER** put a `service_role` key, database password, or GitHub token in `config.js` or git.
4. Push `main` to GitHub (GitHub Actions deploys automatically to GitHub Pages).
5. Visit `<your-live-url>/#/admin`, create your Admin account once via **Sign Up**, and then **turn OFF "Allow new users to sign up"** in **Supabase Dashboard → Authentication → Providers / User Signups** so nobody else can register.

### Unlisted Privacy Guarantees
- `anon` has **zero** direct `SELECT`, `INSERT`, `UPDATE`, or `DELETE` privileges on `public.portraits`.
- Row Level Security restricts direct table access strictly to `authenticated` rows where `auth.uid() = owner_id`.
- Link recipients fetch only a single portrait through `public.get_portrait_by_link(p_id, p_passcode_hash)`, which atomically enforces `is_public`, `expires_at`, `max_views`, and SHA-256 passcode verification without ever exposing `owner_id` or `passcode_hash`.
