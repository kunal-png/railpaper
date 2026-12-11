#!/bin/bash
# Builds and deploys the website + engine + art to Cloudflare Pages (project "railpaper",
# https://railpaper.pages.dev). Needs `npx wrangler login` once, and the ticket secret:
#   cd cloudflare && npx wrangler pages secret put GITHUB_TOKEN --project-name railpaper
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
"$ROOT/scripts/build-site.sh"
cd "$ROOT/cloudflare"
npx -y wrangler@4 pages deploy "$ROOT/build/site" --project-name railpaper --branch main --commit-dirty=true
