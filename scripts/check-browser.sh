#!/usr/bin/env bash
# Browser checks over a check-render output that ran the site area: axe on the plain (x) and
# Astro (y) site starters, in light and dark, with the tags the web app's own a11y spec uses;
# the text of two social cards stays inside the card; then the docs checks on the template's
# docs and one generated docs site (m), and the chooser.
# scripts/check-browser.sh OUT
#
# BROWSER_PORT (default 8101) and the port after it serve the sites. BROWSER_CACHE, when set,
# holds the pnpm store and Playwright's browsers, for CI to cache.
set -euo pipefail
out=${1:?usage: scripts/check-browser.sh OUT}
repo=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
ci_pin() { sed -n "s/^ *$1: *//p" "$repo/.github/workflows/ci.yml"; }
playwright=${PLAYWRIGHT_VERSION:-$(ci_pin PLAYWRIGHT_VERSION)}
axe=${AXE_PLAYWRIGHT_VERSION:-$(ci_pin AXE_PLAYWRIGHT_VERSION)}
site=${BROWSER_PORT:-8101}
srv=$((site + 1))
store_dir=
if [ -n "${BROWSER_CACHE:-}" ]; then
  store_dir=$BROWSER_CACHE/pnpm
  export PLAYWRIGHT_BROWSERS_PATH=$BROWSER_CACHE/ms-playwright
fi

work=$out/browser
rm -rf "$work"
# Astro builds for the Pages base, /site-me/, so its site is served from under it.
mkdir -p "$work/srv"
cp -R "$out/site-work/y/site/dist" "$work/srv/site-me"
cp -R "$out/site-work/m/_docs" "$work/srv/mutate-me"
python3 -m http.server "$site" -b 127.0.0.1 -d "$out/site-work/x/_site" >/dev/null 2>&1 &
servers=("$!")
python3 -m http.server "$srv" -b 127.0.0.1 -d "$work/srv" >/dev/null 2>&1 &
servers+=("$!")
trap 'kill "${servers[@]}" 2>/dev/null || true' EXIT

cd "$work"
printf '{"private": true, "devDependencies": {"@playwright/test": "%s", "@axe-core/playwright": "%s"}}\n' \
  "$playwright" "$axe" >package.json
# Like a scaffold's dlx, the install waits a week for every package it resolves.
{
  echo 'minimumReleaseAge: 10080'
  [ -z "$store_dir" ] || echo "storeDir: $store_dir"
} >pnpm-workspace.yaml
pnpm install -s >/dev/null
# The browser checks' own dependencies must be ones this MIT project can take.
pnpm licenses list --json | node "$repo/scripts/check-licenses.mjs"
pnpm exec playwright install chromium >/dev/null
# The scripts import from this directory's node_modules.
cp "$repo"/scripts/{check-sites-axe,check-docs,check-chooser-browser,check-og-card}.mjs .
curl -fsS --retry 10 --retry-connrefused --retry-delay 1 -o /dev/null "http://127.0.0.1:$site/"
curl -fsS --retry 10 --retry-connrefused --retry-delay 1 -o /dev/null "http://127.0.0.1:$srv/site-me/"
# A long name and description (hush-plain) and a workers.dev address (d) stay on the card.
node check-og-card.mjs "$out/hush-plain/docs/og-card.html" "$out/d/docs/og-card.html"
node check-sites-axe.mjs --form "http://127.0.0.1:$site/" "http://127.0.0.1:$srv/site-me/" "http://127.0.0.1:$srv/site-me/about/"

just --working-directory "$repo" --justfile "$repo/justfile" docs
cp -R "$repo/_docs" srv/project-templates
# A decision page opens a nested section in the drawer, which the theme makes visible.
# The tooling page has code blocks and a table wider than a phone; the usage page's
# two-column tables stack on a phone.
node check-docs.mjs --require-csp "http://127.0.0.1:$srv/project-templates/" \
  "http://127.0.0.1:$srv/project-templates/decisions/0006-zensical-builds-the-docs-site/" \
  "http://127.0.0.1:$srv/project-templates/tooling/" \
  "http://127.0.0.1:$srv/project-templates/usage/"
# The API reference page has a table of contents, whose passed entries take the muted colour.
node check-docs.mjs --require-ui "http://127.0.0.1:$srv/mutate-me/" "http://127.0.0.1:$srv/mutate-me/reference/"
node check-chooser-browser.mjs "http://127.0.0.1:$srv/project-templates/"
