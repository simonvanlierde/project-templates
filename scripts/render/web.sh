# shellcheck shell=bash
# shellcheck disable=SC2154,SC2164 # check-render.sh sets out, repo, copier and set -e
# The web app (d): starter files, PRODUCT.md and DESIGN.md, deploys and previews.

# web-app (d, Preact, nested): the Vite app and its e2e specs replace the Node
# package, the e2e job reads its container tag from the check job, and the
# unit tests run before a push.
test -f d/web/index.html
test -f d/web/src/main.tsx
test -f d/web/public/_headers
test -f d/web/wrangler.jsonc
test -f d/web/tests/e2e/a11y.spec.ts
test -f d/web/tests/e2e/csp.spec.ts
# `just ts-shots` screenshots the same routes; shots/ stays out of git.
test -f d/web/tests/shots/shots.spec.ts
grep -q '^ts-shots:' d/just/ts.just
grep -qF 'rm -rf web/shots' d/just/ts.just
grep -qF 'SHOTS=1 pnpm -C web exec playwright test --project shots' d/just/ts.just
# The recipe's project and switch exist where it points.
grep -q "name: 'shots'\|name: \"shots\"" d/web/playwright.config.ts
grep -qF 'process.env.SHOTS' d/web/playwright.config.ts
# A test that passes only on a retry fails the CI run.
grep -qxF '  failOnFlakyTests: ci,' d/web/playwright.config.ts
grep -qF 'web/shots/' d/DEVELOPMENT.md
grep -qx '/web/shots/' d/.gitignore
(lacks -q '^ts-shots:' a/just/ts.just)
# interface.md is a stub for every web kind, beside the other docs at the repo root even when
# the app is nested; the CORS headers for /data/* come only with public_data (wk).
for r in d wk r; do test -f "$r/docs/interface.md"; done
# shellcheck disable=SC2016 # literal backticks
for r in d cfp; do grep -qF '[`docs/interface.md`](docs/interface.md) lists' "$r/README.md"; done
# shellcheck disable=SC2016 # literal backticks
grep -qxF '| `/data/TODO.json` | JSON | TODO: link to the schema or column list | TODO: the data'"'"'s licence | TODO: any origin, or none |' d/docs/interface.md
grep -qF '| any origin |' wk/docs/interface.md
test ! -e a/docs/interface.md
# Cloudflare matches _headers rules on the full request path, so an app under a path gets
# its data rule there.
grep -qxF '/data/*' wk/public/_headers
grep -qxF '/tools/path-me/data/*' wp/web/public/_headers
(lacks -q 'Access-Control' d/web/public/_headers)
# Every render that answered public_data=true has a _headers with the CORS block.
for answers in */.copier-answers.yml; do
  if grep -qx 'public_data: true' "$answers"; then
    grep -rqxF --include=_headers '  Access-Control-Allow-Origin: *' "${answers%/*}"
  fi
done
# The legal pages: statement and privacy always, terms for accounts or uploads,
# each a route the axe, CSP, privacy and legal-page specs visit.
for page in accessibility privacy terms; do
  test -f "d/web/docs/$page.md"
  grep -qF "\`\${BASE}$page\`" d/web/tests/e2e/routes.ts
done
test -f d/web/tests/e2e/privacy.spec.ts
test -f d/web/tests/e2e/accessibility-statement.spec.ts
test -f d/web/tests/e2e/legal-pages.spec.ts
grep -q 'Its conformance is \*\*not assessed\*\*' d/web/docs/accessibility.md
grep -qx '    "marked": "[0-9.]*",' d/web/package.json
# A private repo's GitHub links would 404 for visitors, so its legal pages have none.
test -f j/docs/accessibility.md
(lacks -rq 'github.com/example-org/private-web' j/docs)
grep -qF '[tests/e2e](https://github.com/example-org/pipe-me/tree/main/web/tests/e2e)' d/web/docs/accessibility.md
grep -qF "are in \`tests/e2e\`." j/docs/accessibility.md
# The WCAG 2.2 self-assessment sits beside the statement, which links it only once every row
# has a result: one row per level A and AA criterion, 55 in all, none of them assessed yet.
# Other kinds have none.
test "$(grep -cE '^\| [1-4]\.[0-9]+\.[0-9]+ .* \| AA? \| Not assessed \| \|$' d/web/docs/accessibility-assessment.md)" = 55
(lacks -q 'accessibility-assessment.md)' d/web/docs/accessibility.md)
test ! -e m/web/docs/accessibility-assessment.md
# The answers reach the terms: the site, who runs it and the contact, and the privacy
# statement links them.
grep -qxF 'These terms cover pipe-me at [pipe-me.example-org.workers.dev](https://pipe-me.example-org.workers.dev).' d/web/docs/terms.md
grep -qxF 'Ada Lovelace, who runs pipe-me.' d/web/docs/terms.md
grep -qF '[ada@example.com](mailto:ada@example.com)' d/web/docs/terms.md
grep -qxF 'Using pipe-me also means accepting its [terms of use](https://pipe-me.example-org.workers.dev/terms).' d/web/docs/privacy.md
# j keeps work in the browser, with no accounts: its privacy statement says so, and it has
# no terms page, route or footer link.
grep -qxF 'private-web keeps your work on your device. It isn'"'"'t sent to us or to anyone else.' j/docs/privacy.md
grep -qF "private-web saves your work in your browser's local storage" j/docs/privacy.md
grep -qx "private-web sets no cookies, so there's no cookie banner. Local storage holds only what you" j/docs/privacy.md
# A private licensed app names its license without the repo link (above); one with none names none.
grep -qx 'private-web is free software under the MIT licence and comes with no warranty.' j/docs/privacy.md
grep -qx 'svelte-renovate comes with no warranty.' svr/docs/privacy.md
test ! -e j/docs/terms.md
(lacks -q '/terms' j/src/App.tsx j/tests/e2e/routes.ts j/tests/e2e/legal-pages.spec.ts j/docs/privacy.md)
# GitHub shows the pages and the design stubs as they are, so they pass the project's own
# Markdown lint. d has no description, which PRODUCT.md leaves out.
rumdl_version=$(sed -n '/rumdl-pre-commit/{n;s/.*frozen: v//p;}' "$repo/.pre-commit-config.yaml")
uvx "rumdl@$rumdl_version" check --no-cache --config d/.rumdl.toml d/web/docs d/web/PRODUCT.md d/web/DESIGN.md d/AGENTS.md
# The API Extractor report opens with a level-2 heading the tool writes, so the project's
# Markdown lint skips it; c commits one for its npm package.
uvx "rumdl@$rumdl_version" check --no-cache --config c/.rumdl.toml c/apps/web/mono-me.api.md
test ! -e a/docs/privacy.md
# PRODUCT.md and DESIGN.md stubs: a web app gets both, beside its package.json,
# and they speak of the project's own users. Other kinds have neither.
for f in PRODUCT DESIGN; do
  test -f "d/web/$f.md"
  grep -qF 'pipe-me' "d/web/$f.md"
  (lacks -iE 'recruit|portfolio|hiring|showcase' "d/web/$f.md")
  test ! -e "t/$f.md"
  test ! -e "w/$f.md"
  test ! -e "a/$f.md"
done
grep -qx '## Users' d/web/PRODUCT.md
grep -qx '## Overview' d/web/DESIGN.md
test ! -e d/web/src/index.ts
test ! -e d/web/tsconfig.build.json
test ! -e d/web/Dockerfile
grep -qF 'and validate, as' d/pipe/Dockerfile
test ! -e a/index.html
grep -q '"react": \["./node_modules/preact/compat/"\]' d/web/tsconfig.json
grep -q 'react: "preact/compat"' d/web/vite.config.ts
# Biome's React rules run only with react in package.json: Preact turns on the one App.tsx suppresses.
grep -qF '"noDangerouslySetInnerHtml": "error"' d/web/biome.json
(lacks -q 'noDangerouslySetInnerHtml' j/biome.json)
(lacks -q '"react":' d/web/package.json)
grep -q 'script-src .self.;' d/web/public/_headers
(lacks -q "'unsafe-inline'" d/web/public/_headers)
grep -q '"budget": "node scripts/checkBundleBudget.mjs"' d/web/package.json
grep -q 'pnpm -C web run budget' d/just/ts.just
# The bundle growth check: main's sizes reach a pull request through an artifact, the label
# is read live, and the token step runs before any dependency code is installed.
grep -qx '      actions: read' d/.github/workflows/ts.yml
grep -qx '      pull-requests: read' d/.github/workflows/ts.yml
grep -qF -- '-w ts.yml -b main -e push -L 5' d/.github/workflows/ts.yml
# shellcheck disable=SC2016 # the literal $BASE_SHA in the workflow
grep -qF -- '-w ts.yml -c "$BASE_SHA" -e push -L 1' d/.github/workflows/ts.yml
grep -qx '          path: web/.bundle-sizes.json' d/.github/workflows/ts.yml
test "$(grep -n "Fetch main's bundle sizes" d/.github/workflows/ts.yml | cut -d: -f1)" -lt "$(grep -n 'pnpm install --frozen-lockfile' d/.github/workflows/ts.yml | head -1 | cut -d: -f1)"
grep -qx '.bundle-sizes.base.json' d/.gitignore
grep -qF 'gh label create bundle-growth' d/justfile
(lacks -q 'bundle-growth' a/justfile)
bb=$out/web-bundle-budget
mkdir -p "$bb/dist/assets"
head -c 20000 /dev/urandom >"$bb/dist/assets/index.js"
(cd "$bb" && node "$out/d/web/scripts/checkBundleBudget.mjs" >log 2>&1)
grep -qF 'no growth check' "$bb/log"
grep -qF '| all JavaScript |' "$bb/log"
mv "$bb/.bundle-sizes.json" "$bb/.bundle-sizes.base.json"
jq -e '."largest file" > 20000 and ."all JavaScript" > 20000' "$bb/.bundle-sizes.base.json" >/dev/null
head -c 3000 /dev/urandom >"$bb/dist/assets/lazy.js"
rc=0
(cd "$bb" && node "$out/d/web/scripts/checkBundleBudget.mjs" >log 2>&1) || rc=$?
test "$rc" = 1
grep -qF 'Bundle growth: all JavaScript grew by more than 5% and 2000 bytes' "$bb/log"
(cd "$bb" && BUNDLE_GROWTH_OK=1 node "$out/d/web/scripts/checkBundleBudget.mjs" >log 2>&1)
grep -qF '| all JavaScript |' "$bb/log"
for corrupt in 'null' '' '{"largest' '[1]'; do
  printf '%s' "$corrupt" >"$bb/.bundle-sizes.base.json"
  (cd "$bb" && node "$out/d/web/scripts/checkBundleBudget.mjs" >log 2>&1)
done
# The page-weight budget: one script for the site and the web app, run by CI and ts-check.
jq -e '.scripts["page-weight"] == "node scripts/page-weight.mjs dist"' d/web/package.json wp/web/package.json >/dev/null
grep -qx '    pnpm -C web run page-weight' d/just/ts.just
grep -qx '      - run: pnpm run page-weight' d/.github/workflows/ts.yml
cmp d/web/scripts/page-weight.mjs d/.github/scripts/page-weight.mjs
# shellcheck disable=SC2016 # literal Markdown
grep -qF '[`web/scripts/page-weight.mjs`]' d/DEVELOPMENT.md
# A build under the app's path keeps that path in dist/, so its root-relative links need no base.
pw=$out/web-page-weight
mkdir -p "$pw/dist/tools/path-me/assets"
printf '<script type="module" crossorigin src="/tools/path-me/assets/index.js"></script>\n' >"$pw/dist/tools/path-me/index.html"
head -c 250000 /dev/urandom >"$pw/dist/tools/path-me/assets/index.js"
rc=0
node wp/web/scripts/page-weight.mjs "$pw/dist" >"$pw/out" 2>&1 || rc=$?
test "$rc" = 1
grep -qE "^over budget: tools/path-me/index.html weighs 2[45][0-9]\.[0-9] kB, its budget is 200 kB$" "$pw/out"
grep -qF 'image: mcr.microsoft.com/playwright:v' d/.github/workflows/ts.yml
grep -qF 'needs.playwright.outputs.version }}-noble' d/.github/workflows/ts.yml
# e2e waits for the version job only, which reads the nested lockfile.
grep -qx '    needs: playwright' d/.github/workflows/ts.yml
grep -qx '          sparse-checkout: web/pnpm-lock.yaml' d/.github/workflows/ts.yml
grep -q 'fonts-dejavu-core' d/.github/workflows/ts.yml
grep -qx '          path: web/playwright-report/' d/.github/workflows/ts.yml
# CI runs e2e on the hosted runner's 4 vCPUs, and skips it on a pull request that changes
# only Markdown at the root or under .github/. docs/ feeds the app's pages, so it still runs.
grep -qxF '  workers: ci ? 4 : undefined,' d/web/playwright.config.ts
grep -qxF "    if: needs.playwright.outputs.docs-only != 'true'" d/.github/workflows/ts.yml
docs_re=$(sed -n "s/.*grep -qvE '\(.*\)' <<<.*/\1/p" d/.github/workflows/ts.yml)
test -n "$docs_re"
for f in README.md CHANGELOG.md AGENTS.md .github/CONTRIBUTING.md .github/ISSUE_TEMPLATE/bug.md; do
  grep -qE "$docs_re" <<<"$f"
done
for f in docs/privacy.md web/docs/terms.md web/README.md web/src/App.tsx .github/workflows/ts.yml justfile; do
  (! grep -qE "$docs_re" <<<"$f")
done
# Test the rendered step with Git, not just the path pattern: a rename has two paths.
mkdir -p "$out/e2e-changes/web/public"
sed -n '/^      - id: changes$/,/^  e2e:$/ { /^          /s/^          //p; }' \
  d/.github/workflows/ts.yml >"$out/e2e-changes/changes.sh"
(
  for var in $(git rev-parse --local-env-vars); do unset "$var"; done
  cd "$out/e2e-changes"
  git init -q
  git config --local core.hooksPath /dev/null
  git config --local commit.gpgsign false
  git config --local user.name Fixture
  git config --local user.email fixture@example.org
  git config --local diff.renames true
  echo 'App notice' >web/public/notice.md
  git add -- web/public/notice.md
  git commit -qm base
  echo 'Project readme' >README.md
  git add -- README.md
  git commit -qm docs
  GITHUB_OUTPUT=docs-output bash -e changes.sh
  grep -qxF 'docs-only=true' docs-output
  git mv web/public/notice.md NOTICE.md
  git commit -qm rename
  GITHUB_OUTPUT=rename-output bash -e changes.sh
  test ! -s rename-output
)
# The deploy jobs restore the check job's pnpm store and never save one.
test "$(grep -c 'key: pnpm-check-' d/.github/workflows/ts.yml)" = 3
test "$(grep -c 'uses: actions/cache/save@' d/.github/workflows/ts.yml)" = 2
# Deploys: web-app renders get one Worker config for production and previews, the
# production and preview jobs and preview-retire.yml, with wrangler at the pinned version
# and nested paths for d. Production headers never carry noindex.
wrangler_pin=$(pin wrangler_version)
test -n "$wrangler_pin"
grep -qF '"name": "pipe-me",' d/web/wrangler.jsonc
grep -qF '"directory": "./dist",' d/web/wrangler.jsonc
grep -qF '"not_found_handling": "single-page-application"' d/web/wrangler.jsonc
grep -qF '"preview_urls": false,' d/web/wrangler.jsonc
grep -qF '"workers_dev": true' d/web/wrangler.jsonc
(lacks -q 'pages_build_output_dir' d/web/wrangler.jsonc s/wrangler.jsonc)
test ! -e d/web/wrangler.preview.jsonc
# No web app names Pages' address anywhere.
(lacks -rq --exclude-dir=.git 'pages\.dev' d j s)
grep -q '^  preview:' d/.github/workflows/ts.yml
grep -q 'name: dist$' d/.github/workflows/ts.yml
test "$(grep -cF '          include-hidden-files: true' d/.github/workflows/ts.yml)" = 2
grep -qF '"observability": { "enabled": false }' d/web/wrangler.jsonc
grep -qF "github.head_ref != 'chore/copier-update'" d/.github/workflows/preview-retire.yml
(lacks -q 'preview-dist' d/.github/workflows/ts.yml)
test "$(grep -c 'path: web/dist$' d/.github/workflows/ts.yml)" = 3
# Production: push to main only, after the checks, in the production environment, one
# deploy at a time, under the config's own name.
prod=$(sed -n '/^  production:$/,/^  [a-z]/p' d/.github/workflows/ts.yml)
grep -qxF "    if: github.event_name == 'push' && github.ref == 'refs/heads/main'" <<<"$prod"
grep -qxF '    needs: [check, e2e]' <<<"$prod"
grep -qxF '      name: production' <<<"$prod"
grep -qxF '      group: production' <<<"$prod"
grep -qxF '      cancel-in-progress: false' <<<"$prod"
grep -qxF "        run: '\"\$GITHUB_WORKSPACE/.github/scripts/deploy-worker.sh\" Production'" <<<"$prod"
(! grep -q -- '--name\|X-Robots-Tag' <<<"$prod")
# A newer push to main must not cancel the run whose deploy is in flight.
grep -qF "cancel-in-progress: \${{ github.event_name == 'pull_request' }}" d/.github/workflows/ts.yml
grep -q '^ *name: preview$' d/.github/workflows/ts.yml
grep -qF "deploy-worker.sh\" Preview \"pipe-me-pr-\$PR\"" d/.github/workflows/ts.yml
# Both jobs deploy through the one script, which only a web app gets and which runs wrangler.
test "$(grep -cE 'deploy-worker\.sh" (Preview|Production)' d/.github/workflows/ts.yml)" = 2
# A nested app's ts.yml also runs when only the script changes, on push and on PRs.
test "$(grep -cF 'paths: ["web/**", ".github/workflows/ts.yml", ".github/scripts/cloudflare-gate.sh", ".github/scripts/deploy-worker.sh", ".github/scripts/pr-still-open.sh", ".github/scripts/preview-comment.sh"]' d/.github/workflows/ts.yml)" = 2
(lacks -q 'wrangler deploy' d/.github/workflows/ts.yml)
# Every Cloudflare secrets gate checks both secrets: a missing account id fails each run.
# Each deploy job runs the gate script right after its checkout, which brings the script.
n=0
for wf in */.github/workflows/{ts,site}.yml; do
  [ -e "$wf" ] || continue
  deploys=$(grep -cE 'deploy-worker\.sh" (Preview|Production)' "$wf" || true)
  test "$(grep -c '/\.github/scripts/cloudflare-gate\.sh" ' "$wf" || true)" = "$deploys"
  # The gate script comes from the checkout, so that step runs first and unconditionally.
  uv run --no-project --with pyyaml python - "$wf" <<'PY'
import sys, yaml
for name, job in yaml.safe_load(open(sys.argv[1]))["jobs"].items():
    steps = job.get("steps", [])
    for i, step in enumerate(steps):
        if "cloudflare-gate.sh" in step.get("run", ""):
            before = steps[i - 1]
            assert i > 0 and before.get("uses", "").startswith("actions/checkout@"), name
            assert "if" not in before and before["with"]["persist-credentials"] is False, name
PY
  n=$((n + deploys))
done
test "$n" -ge 4
for f in */.github/scripts/cloudflare-gate.sh */.github/workflows/preview-retire.yml; do
  # shellcheck disable=SC2016 # the literal script text
  grep -qF '[ -n "$ACCOUNT" ] || missing="${missing:+$missing and }CLOUDFLARE_ACCOUNT_ID"' "$f"
done
# The gate skips, never fails: no secrets or a fork PR give run=false and a notice.
gate_cf=$out/d/.github/scripts/cloudflare-gate.sh
test -x "$gate_cf"
cf_gate() { env GITHUB_OUTPUT="$out/cf-gate.out" "$@" "$gate_cf" "Production deploy" 2>&1; }
: >"$out/cf-gate.out"
test "$(cf_gate TOKEN=t ACCOUNT=)" = '::notice::Production deploy skipped: CLOUDFLARE_ACCOUNT_ID not set.'
test "$(cf_gate TOKEN= ACCOUNT=)" = '::notice::Production deploy skipped: CLOUDFLARE_API_TOKEN and CLOUDFLARE_ACCOUNT_ID not set.'
test "$(cf_gate TOKEN=t ACCOUNT=a FORK=true)" = '::notice::Production deploy skipped: fork PR.'
test -z "$(cf_gate TOKEN=t ACCOUNT=a FORK=false)"
test "$(tr '\n' ' ' <"$out/cf-gate.out")" = 'run=false run=false run=false run=true '
test -x d/.github/scripts/deploy-worker.sh
test ! -e m/.github/scripts/deploy-worker.sh
test -x s/.github/scripts/deploy-worker.sh
test ! -e a/.github/scripts/deploy-worker.sh
# deploy-worker.sh against a stub pnpm: the name goes to wrangler only when given, the
# address lands in the output and summary, and a deploy that prints none fails.
deploy_sh=$out/d/.github/scripts/deploy-worker.sh
dstub=$out/fake-deploy
mkdir -p "$dstub/work"
# wrangler 4's deploy output; with workers_dev off it prints no address lines.
cat >"$dstub/pnpm" <<'STUB'
#!/usr/bin/env bash
echo "pnpm $*" >>"$STUB/calls"
cat <<'OUT'

 ⛅️ wrangler 4.154.0
───────────────────
🌀 Building list of assets...
✨ Read 6 files from the assets directory /home/runner/work/pipe-me/pipe-me/web/dist
🌀 Starting asset upload...
✨ Success! Uploaded 2 files (4 already uploaded) (1.12 sec)

Total Upload: 0.34 KiB / gzip: 0.24 KiB
Uploaded pipe-me (3.41 sec)
OUT
[ -n "${NO_URL:-}" ] || printf '%s\n' 'Deployed pipe-me triggers (0.87 sec)' '  https://pipe-me.acct.workers.dev'
echo 'Current Version ID: 6f9a3c2e-1b4d-4e8f-9a7c-2d5e8b1f0c3a'
STUB
chmod +x "$dstub/pnpm"
deploy() {
  : >"$dstub/calls" && : >"$dstub/gho" && : >"$dstub/sum"
  (cd "$dstub/work" && env STUB="$dstub" PATH="$dstub:$PATH" GITHUB_OUTPUT="$dstub/gho" \
    GITHUB_STEP_SUMMARY="$dstub/sum" "$@" "$deploy_sh" Label ${DEPLOY_NAME+"$DEPLOY_NAME"} \
    ${DEPLOY_DOMAIN:+--domain "$DEPLOY_DOMAIN"} >"$dstub/out" 2>&1)
}
deploy
grep -qx 'pnpm exec wrangler deploy' "$dstub/calls"
grep -qx 'url=https://pipe-me.acct.workers.dev' "$dstub/gho"
grep -qx '### Label: https://pipe-me.acct.workers.dev' "$dstub/sum"
DEPLOY_NAME=pipe-me-pr-4 deploy
grep -qx 'pnpm exec wrangler deploy --name pipe-me-pr-4' "$dstub/calls"
# An empty name keeps the config's, so the production deploy passes only its domain.
DEPLOY_NAME='' DEPLOY_DOMAIN=app.example.org deploy
grep -qx 'pnpm exec wrangler deploy --domain app.example.org' "$dstub/calls"
(! deploy NO_URL=1)
grep -qF 'wrangler printed no workers.dev address' "$dstub/out"
# The site's preview runs it with the workflow's wrangler command and the site's config.
site_wrangler=$(sed -n 's/^ *WRANGLER: //p' x/.github/workflows/site.yml | sort -u)
test "$(wc -l <<<"$site_wrangler")" = 1
(cd "$dstub/work" && env STUB="$dstub" PATH="$dstub:$PATH" GITHUB_OUTPUT="$dstub/gho" GITHUB_STEP_SUMMARY="$dstub/sum" \
  WRANGLER="$site_wrangler" "$deploy_sh" Preview cli-me-site-pr-4 --config wrangler.site.jsonc >"$dstub/out" 2>&1)
test "$(tail -n 1 "$dstub/calls")" = "$site_wrangler deploy --name cli-me-site-pr-4 --config wrangler.site.jsonc"
# wrangler is an exact devDependency of a web app only, which both deploy jobs install.
grep -qxF "    \"wrangler\": \"$wrangler_pin\"" d/web/package.json
(lacks -q 'pnpm dlx' d/.github/workflows/ts.yml)
test "$(grep -c 'run: pnpm install --frozen-lockfile' d/.github/workflows/ts.yml)" -ge 4
(lacks -q '"wrangler"' m/web/package.json)
# pnpm refuses the install unless wrangler's esbuild and workerd builds are allowed.
grep -A2 -x 'allowBuilds:' d/web/pnpm-workspace.yaml | has -qx '  workerd: true'
(lacks -q 'allowBuilds' m/web/pnpm-workspace.yaml)
# knip does not read deploy-worker.sh, the only caller of wrangler, so every web app ignores it.
jq -e '.knip.ignoreDependencies | index("wrangler")' d/web/package.json >/dev/null
jq -e '.knip.ignoreDependencies | index("wrangler")' s/package.json >/dev/null
(lacks -q 'versions upload' d/.github/workflows/ts.yml)
grep -qF 'X-Robots-Tag: noindex' d/.github/workflows/ts.yml
(lacks -q '^  X-Robots-Tag' d/web/public/_headers)
# A preview lives only while its pull request is open and ready: drafts get none, the deploy
# re-reads the state, the retire runs on close and on a draft switch, and both share one
# concurrency group so a retire waits for a deploy in flight.
grep -qF "if: github.event_name == 'pull_request' && !github.event.pull_request.draft && github.head_ref != 'chore/copier-update' && !endsWith(github.event.pull_request.user.login, '[bot]') && !endsWith(github.actor, '[bot]')" d/.github/workflows/ts.yml
grep -qxF "        run: '\"\$GITHUB_WORKSPACE/.github/scripts/pr-still-open.sh\"'" d/.github/workflows/ts.yml
# shellcheck disable=SC2016
grep -qF 'gh api "repos/$REPO/pulls/$PR" --jq '\''.state + " " + (.draft|tostring)'\''' d/.github/scripts/pr-still-open.sh
# shellcheck disable=SC2016
grep -qF '[ "$state" != "open false" ]' d/.github/scripts/pr-still-open.sh
grep -qx '        id: pr' d/.github/workflows/ts.yml
grep -qF "steps.pr.outputs.open == 'true'" d/.github/workflows/ts.yml
upload_step=$(sed -n '/^        id: upload$/,/^  preview-comment:$/p' d/.github/workflows/ts.yml)
grep -qF 'CLOUDFLARE_API_TOKEN:' <<<"$upload_step"
(lacks -q GH_TOKEN <<<"$upload_step")
sed -n '/^  preview:$/,/^  preview-comment:$/p' d/.github/workflows/ts.yml | has -qx '      pull-requests: read'
# The comment job posts the address with GH_TOKEN alone, on a runner the deploy's code never
# touched, and is the only job that may write comments.
comment_job=$(sed -n '/^  preview-comment:$/,/^  production:$/p' d/.github/workflows/ts.yml)
# shellcheck disable=SC2016
grep -qF 'preview-comment.sh" "Preview" "$URL"' <<<"$comment_job"
grep -qx "    if: needs.preview.outputs.url != ''" <<<"$comment_job"
grep -qx '      pull-requests: write' <<<"$comment_job"
(lacks -qE 'CLOUDFLARE|pnpm|deploy-worker' <<<"$comment_job")
test "$(grep -c 'pull-requests: write' d/.github/workflows/ts.yml)" = 1
test -x d/.github/scripts/preview-comment.sh
test ! -e m/.github/scripts/preview-comment.sh
test ! -e a/.github/scripts/preview-comment.sh
# preview-comment.sh against a stub gh: the first deploy posts, later ones edit that comment,
# another label's comment stays its own, and a failed call warns without failing the job.
comment_sh=$out/d/.github/scripts/preview-comment.sh
cstub=$out/fake-comment
mkdir -p "$cstub"
cat >"$cstub/gh" <<'STUB'
#!/usr/bin/env bash
echo "$*" >>"$STUB/argv"
case $* in
  *--paginate*) call=list ;;
  *-X\ PATCH*) call=patch ;;
  *) call=post ;;
esac
[ "${GH_FAIL:-}" != "$call" ] || exit 1
if [ $call = list ]; then jq -r "${@: -1}" "$STUB/comments"; else echo $call >>"$STUB/calls"; fi
STUB
chmod +x "$cstub/gh"
comment() {
  : >"$cstub/calls"
  : >"$cstub/argv"
  env REPO=o/r PR=7 SHA=0123456789abcdef GH_TOKEN=t STUB="$cstub" PATH="$cstub:$PATH" "$@" \
    "$comment_sh" Preview "${URL:-https://pipe-me-pr-7.acct.workers.dev}" >"$cstub/out" 2>&1
}
echo '[{"id": 5, "user": {"login": "github-actions[bot]"}, "body": "<!-- preview-comment: Site preview -->"}, {"id": 6, "user": {"login": "someone"}, "body": "<!-- preview-comment: Preview -->"}]' >"$cstub/comments"
comment
test "$(cat "$cstub/calls")" = post
grep -qF 'repos/o/r/issues/7/comments -f body=<!-- preview-comment: Preview -->' "$cstub/argv"
grep -qF '**Preview:** https://pipe-me-pr-7.acct.workers.dev' "$cstub/argv"
grep -qF 'Built from 0123456.' "$cstub/argv"
echo '[{"id": 9, "user": {"login": "github-actions[bot]"}, "body": "<!-- preview-comment: Preview --> old"}]' >"$cstub/comments"
comment
test "$(cat "$cstub/calls")" = patch
grep -qF -- '-X PATCH repos/o/r/issues/comments/9 -f body=<!-- preview-comment: Preview -->' "$cstub/argv"
grep -qF '**Preview:** https://pipe-me-pr-7.acct.workers.dev' "$cstub/argv"
# Each failing call warns with its own reason, and the job still passes.
for fail in "list:listing its comments failed" "patch:editing comment 9 failed"; do
  comment GH_FAIL="${fail%%:*}"
  grep -qF "::warning::Could not post the preview address to pull request 7: ${fail#*:}" "$cstub/out"
done
echo '[]' >"$cstub/comments"
comment GH_FAIL=post
grep -qF '::warning::Could not post the preview address to pull request 7: posting the comment failed' "$cstub/out"
# An address outside workers.dev is never posted.
URL='https://evil.example/login?x=.workers.dev' comment
grep -qF 'unexpected address' "$cstub/out"
test ! -s "$cstub/argv"
# shellcheck disable=SC2016
grep -qF 'group: preview-${{ github.event.pull_request.number }}' d/.github/workflows/ts.yml
# shellcheck disable=SC2016
grep -qF 'group: ${{ matrix.group }}-${{ github.event.pull_request.number || github.run_id }}' d/.github/workflows/preview-retire.yml
grep -qF 'types: [closed, converted_to_draft]' d/.github/workflows/preview-retire.yml
grep -qF 'cron: "17 4 * * *"' d/.github/workflows/preview-retire.yml
grep -q 'pull-requests: read' d/.github/workflows/preview-retire.yml
grep -q 'environment: preview$' d/.github/workflows/preview-retire.yml
grep -qxF '        run: .github/scripts/preview-retire.sh' d/.github/workflows/preview-retire.yml
(lacks -q 'pnpm\|working-directory' d/.github/workflows/preview-retire.yml)
test -x d/.github/scripts/preview-retire.sh
# preview-retire.sh against a stub curl and gh. The account holds pipe-me-pr-1 to -3,
# pipe-me-site-pr-1 and pipe-me-preview; each test sets the PR states, the DELETE answer and the address answer.
retire_sh=$out/d/.github/scripts/preview-retire.sh
stub=$out/fake-retire
mkdir -p "$stub"
cat >"$stub/curl" <<'STUB'
#!/usr/bin/env bash
method=GET out=/dev/null prev=''
echo "$*" >>"$STUB/argv"
for a; do
  if [ "$prev" = -H ] && [[ $a = @* ]]; then cat "${a#@}" >>"$STUB/headers"; fi
  case $prev in -X) method=$a ;; -o) out=$a ;; esac
  prev=$a
done
url=$a
case $method:$url in
  DELETE:*) echo "${url##*/}" >>"$STUB/deleted"; echo '{}' >"$out"; printf %s "${DELETE_CODE:-200}" ;;
  *workers/scripts) echo '{"result":[{"id":"pipe-me-pr-1"},{"id":"pipe-me-pr-2"},{"id":"pipe-me-pr-3"},{"id":"pipe-me-site-pr-1"},{"id":"pipe-me-preview"}]}' ;;
  *workers/subdomain) [ -z "${SUB_FAIL:-}" ] || exit 22; echo '{"result":{"subdomain":"acct"}}' ;;
  *.workers.dev) printf %s "${PROBE_CODE:-404}"; [ "${PROBE_CODE:-404}" != 000 ] || exit 28 ;;
esac
STUB
# gh answers from $STUB/pr-<n>, and fails when there is no such file.
cat >"$stub/gh" <<'STUB'
#!/usr/bin/env bash
f=$STUB/pr-${2##*/}
[ -f "$f" ] && jq -r "$4" "$f"
STUB
chmod +x "$stub/curl" "$stub/gh"
retire() {
  : >"$stub/deleted"
  env SLUG=pipe-me REPO=o/r CLOUDFLARE_API_TOKEN=cf-stub-token CLOUDFLARE_ACCOUNT_ID=a PROBE_WAITS='0 0' \
    STUB="$stub" PATH="$stub:$PATH" "$@" "$retire_sh" pipe-me-preview >"$stub/out" 2>&1
}
echo '{"state": "open", "draft": true}' >"$stub/pr-1"
echo '{"state": "open", "draft": false}' >"$stub/pr-2"
# The sweep deletes the draft's Worker and keeps the ready one's. It cannot read PR 3, so it
# keeps that Worker too and fails.
(! retire)
test "$(LC_ALL=C sort "$stub/deleted")" = "$(printf 'pipe-me-pr-1?force=true\npipe-me-preview?force=true')"
grep -q 'Could not read PR 3' "$stub/out"
# Every Cloudflare call sends the token from a header file, never on curl's command line.
grep -qx 'Authorization: Bearer cf-stub-token' "$stub/headers"
(lacks -q 'cf-stub-token' "$stub/argv")
# The site's prefix takes only its own Worker.
retire SLUG=pipe-me-site
grep -qx 'pipe-me-site-pr-1?force=true' "$stub/deleted"
(lacks -q '^pipe-me-pr-' "$stub/deleted")
# Once PR 3 reads as closed, the sweep deletes it and passes.
echo '{"state": "closed", "draft": false}' >"$stub/pr-3"
retire
test "$(grep -c 'pr-3' "$stub/deleted")" = 1
(lacks -q 'pr-2' "$stub/deleted")
# A Worker that does not exist answers 404, which is not an error.
retire PRS=7 DELETE_CODE=404
grep -qx 'pipe-me-pr-7?force=true' "$stub/deleted"
# Without the subdomain, every delete still runs, unverified, and the run fails.
(! retire PRS='1 2' SUB_FAIL=1)
test "$(wc -l <"$stub/deleted")" = 2
grep -q 'no takedown below is verified' "$stub/out"
# Only a 404 counts as gone: a timeout or a 502 on every try fails, naming the code.
(! retire PRS=1 PROBE_CODE=000)
grep -qF 'answers HTTP 000 after the delete' "$stub/out"
(! retire PRS=1 PROBE_CODE=502)
grep -qF 'answers HTTP 502 after the delete' "$stub/out"

# A nested web app with a docs site: its legal pages stay in web/docs/, the docs site's
# own sources in docs/ hold no copy, and docs.yml is there beside ts.yml.
test -f nw/.github/workflows/docs.yml
test -f nw/.github/workflows/ts.yml
test -f nw/web/docs/privacy.md
test ! -e nw/docs/privacy.md
test -f nw/docs/index.md

# sv: Svelte replaces the React starter with App.svelte, main.ts and App.test.ts, and
# svelte-check replaces tsc, which cannot read a .svelte import.
test -f sv/src/App.svelte
test -f sv/src/App.test.ts
test -f sv/src/main.ts
for f in App.tsx App.test.tsx main.tsx; do test ! -e "sv/src/$f"; done
grep -qF 'src="/src/main.ts"' sv/index.html
grep -qF 'mount(App, { target: root });' sv/src/main.ts
grep -qF 'from "@testing-library/svelte";' sv/src/App.test.ts
# The markup survives Jinja: its {#if} would otherwise open a comment.
grep -qxF '  {#if page}' sv/src/App.svelte
grep -qxF '  {/if}' sv/src/App.svelte
grep -qxF 'const description = "A small {demo}";' sv/src/App.svelte
grep -qxF '    <p>{description}</p>' sv/src/App.svelte
grep -qF '"/terms": { title: "Terms of use", html: terms },' sv/src/App.svelte
# The runtime is a dependency, so the licence check covers what the bundle ships.
jq -e '.dependencies | keys == ["svelte"]' sv/package.json >/dev/null
jq -e '.devDependencies | has("@sveltejs/vite-plugin-svelte") and has("@testing-library/svelte") and has("svelte-check")' sv/package.json >/dev/null
jq -e '.devDependencies | has("@vitejs/plugin-react") or has("@testing-library/react") or has("@types/react") | not' sv/package.json >/dev/null
# svelte-check 4.7 refuses TypeScript 7 without a second install and --tsgo.
jq -e '.devDependencies.typescript | startswith("^6.")' sv/package.json >/dev/null
jq -e '.devDependencies.typescript | startswith("^7.")' s/package.json >/dev/null
jq -e '.scripts.typecheck == "svelte-check --fail-on-warnings"' sv/package.json >/dev/null
grep -qF 'plugins: [svelte(), svelteTesting(), markdown(), versionFile(), topLevelCopies()],' sv/vite.config.ts
(lacks -q '"jsx"' sv/tsconfig.json)
grep -qF '"jsx": "react-jsx",' s/tsconfig.json
# Biome reads only the <script> blocks, so the rules that miss the markup's names are off there.
jq -e '.overrides[0].includes == ["**/*.svelte"] and .overrides[0].linter.rules.correctness.noUnusedVariables == "off"' sv/biome.json >/dev/null
(lacks -q '"overrides"' s/biome.json)
grep -qxF '      - id: svelte-check' sv/.pre-commit-config.yaml
grep -qF 'html, svelte]' sv/.pre-commit-config.yaml
(lacks -q '      - id: tsc' sv/.pre-commit-config.yaml)
grep -qxF '      - id: tsc' s/.pre-commit-config.yaml
(lacks -q 'svelte' s/.pre-commit-config.yaml)

# wp: site_url with a path. The build goes to dist/<path>/, the request's full path, under
# that base; index.html and _headers get copies at the top of dist/, where Cloudflare reads
# them. Production routes the path on the host's zone in place of --domain.
grep -qxF '  base: "/tools/path-me/",' wp/web/vite.config.ts
grep -qxF '  build: { outDir: "dist/tools/path-me" },' wp/web/vite.config.ts
grep -qF 'fileName: "version.txt"' wp/web/vite.config.ts
grep -qF 'Revision: {import.meta.env.VITE_BUILD_REVISION}' wp/web/src/App.tsx
grep -qF 'Revision: {import.meta.env.VITE_BUILD_REVISION}' sv/src/App.svelte
# The revision line, outside the footer's nav, keeps clear of the screen's edge.
sed -n '/^footer p {$/,/^}$/p' d/web/src/app.css | has -qxF '  padding: 0 1rem 1rem;'
# shellcheck disable=SC2016 # literal template text
grep -qF 'copyFileSync(`dist/tools/path-me/${name}`, `dist/${name}`);' wp/web/vite.config.ts
grep -qxF '  plugins: [markdown(), versionFile(), topLevelCopies()],' wp/web/vite.config.ts
# The Svelte (sv) and React (j) apps under a path get the same copies.
grep -qxF '  base: "/svelte-me/",' sv/vite.config.ts
grep -qxF '  plugins: [react(), markdown(), versionFile(), topLevelCopies()],' j/vite.config.ts
(lacks -q -e 'base:' -e topLevelCopies -e node:fs d/web/vite.config.ts s/vite.config.ts svr/vite.config.ts)
jq -e '.scripts.budget == "node scripts/checkBundleBudget.mjs dist/tools/path-me/assets"' wp/web/package.json >/dev/null
jq -e '.scripts.budget == "node scripts/checkBundleBudget.mjs"' d/web/package.json >/dev/null
# The specs and the app read the base, so their routes and links follow it.
grep -qxF 'export const BASE = "/tools/path-me/";' wp/web/tests/e2e/base.ts
grep -qxF 'export const BASE = "/";' s/tests/e2e/base.ts
grep -qF 'const BASE = import.meta.env.BASE_URL;' wp/web/src/App.tsx sv/src/App.svelte
grep -qF 'href={BASE + path.slice(1)}' wp/web/src/App.tsx sv/src/App.svelte
# shellcheck disable=SC2016 # literal template text
grep -qF 'page.request.get(`${BASE}_headers`)' wp/web/tests/e2e/csp.spec.ts
grep -qxF "        run: '\"\$GITHUB_WORKSPACE/.github/scripts/deploy-worker.sh\" Production \"\" --route example.org/tools/path-me --route \"example.org/tools/path-me/*\"'" wp/.github/workflows/ts.yml
(lacks -q -- '--domain' wp/.github/workflows/ts.yml)
(lacks -q -- '--route' wk/.github/workflows/ts.yml d/.github/workflows/ts.yml)
grep -qF 'https://:worker.:subdomain.workers.dev/*' wp/.github/workflows/ts.yml
grep -qF '"workers_dev": true' wp/web/wrangler.jsonc
# shellcheck disable=SC2016 # literal template text
grep -qF 'Zone > Workers Routes: Edit for the zone that holds `example.org`' wp/DEVELOPMENT.md
# shellcheck disable=SC2016 # literal template text
grep -qF 'The production job routes `example.org/tools/path-me`' wp/DEVELOPMENT.md

# checks.yml has no Node install, so it skips the type-check hook the ts workflow runs:
# svelte-check for Svelte, tsc otherwise.
grep -q 'SKIP: biome,svelte-check,betterleaks,zizmor$' sv/.github/workflows/checks.yml
grep -q 'SKIP: biome,tsc,betterleaks,zizmor$' s/.github/workflows/checks.yml
# svelte-check refuses TypeScript 7 alone, so neither bot offers it to a Svelte app.
grep -qxF "    { matchManagers: ['npm'], matchPackageNames: ['typescript'], allowedVersions: '<7' }," svr/renovate.json5
(lacks -q "allowedVersions: '<7'" d/renovate.json5)
uv run --no-project --with pyyaml python - sv/.github/dependabot.yml s/.github/dependabot.yml <<'PYTEST'
import sys, yaml
def ignores(path):
    return [u.get('ignore') for u in yaml.safe_load(open(path))['updates'] if u['package-ecosystem'] == 'npm']
assert ignores(sys.argv[1]) == [[{'dependency-name': 'typescript', 'versions': ['>=7']}]], ignores(sys.argv[1])
assert ignores(sys.argv[2]) == [None], ignores(sys.argv[2])
PYTEST
# Both copies Cloudflare reads at the top of dist/; ci.yml checks that a build makes them.
grep -qF 'for (const name of ["index.html", "_headers"]) {' wp/web/vite.config.ts
# DEVELOPMENT.md and the wrangler config name the zone that holds the host, and the DNS record.
# shellcheck disable=SC2016 # literal Markdown backticks
grep -qF 'proxied (orange-cloud) DNS record for `example.org`' wp/DEVELOPMENT.md
grep -qF 'with --route on the zone that holds example.org.' wp/web/wrangler.jsonc
# shellcheck disable=SC2016 # literal Markdown backticks
grep -qF '`svelte-check` for types.' sv/.github/CONTRIBUTING.md
# shellcheck disable=SC2016 # literal Markdown backticks
grep -qF '`tsc` for types.' s/.github/CONTRIBUTING.md
