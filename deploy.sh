#!/usr/bin/env bash
set -euo pipefail

REPO_NAME="${1:-ascii-studio}"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

echo "==> Checking for accidental secrets in config.js..."
if grep -Ev '^\s*(//|/\*|\*)' config.js | grep -Eqi "service_role|postgres://|ghp_|github_pat_"; then
  echo "ERROR: Potential secret detected in config.js! Only public supabaseUrl and anon key are allowed." >&2
  exit 1
fi

if [ ! -d .git ]; then
  echo "==> Initializing Git repository on main branch..."
  git init -b main
else
  git branch -M main
fi

git add -A
if ! git diff --cached --quiet; then
  git commit -m "feat: deploy ASCII Studio living portrait app"
fi

echo "==> Verifying GitHub CLI authentication..."
if ! gh auth status >/dev/null 2>&1; then
  echo "ERROR: gh is not authenticated. Run: gh auth login && bash deploy.sh ${REPO_NAME}" >&2
  exit 1
fi

OWNER="$(gh api user --jq .login)"
FULL_REPO="${OWNER}/${REPO_NAME}"

if gh repo view "${FULL_REPO}" >/dev/null 2>&1; then
  echo "==> Repository ${FULL_REPO} exists. Pushing main..."
  if ! git remote get-url origin >/dev/null 2>&1; then
    git remote add origin "https://github.com/${FULL_REPO}.git"
  fi
  git push -u origin main
else
  echo "==> Creating public repository ${FULL_REPO} and pushing main..."
  gh repo create "${REPO_NAME}" --public --source=. --remote=origin --push
fi

echo "==> Enabling GitHub Pages (GitHub Actions workflow build_type)..."
gh api -X POST "repos/${FULL_REPO}/pages" -f build_type="workflow" >/dev/null 2>&1 \
  || gh api -X PUT "repos/${FULL_REPO}/pages" -f build_type="workflow" >/dev/null 2>&1 \
  || true

PAGES_URL="https://${OWNER}.github.io/${REPO_NAME}/"
echo ""
echo "=========================================================="
echo "ASCII Studio pushed to https://github.com/${FULL_REPO}"
echo "Live Viewer / Landing : ${PAGES_URL}"
echo "Admin Studio          : ${PAGES_URL}#/admin"
echo "=========================================================="
