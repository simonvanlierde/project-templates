# shellcheck shell=bash
# shellcheck disable=SC2154,SC2164 # check-render.sh sets out, repo, copier and set -e
# The static site, the docs site, GitHub Pages and the sites on a Worker.

# Static site: x (Python), r (Rust) and d (beside a web app) answer site=plain. One build,
# which only the deploy job may publish to Pages, and a preview Worker per open, ready PR,
# deployed from that build through the web app's own script.
pnpm_pin=$(pin pnpm_version)
wrangler_pin=$(pin wrangler_version)
# The builds run in copies, so every other area sees the case renders as cases left them.
# ci.yml's browser step reads the builds here.
sw=$out/site-work
mkdir "$sw"
for r in m h k x y cfp; do cp -a "$r" "$sw/$r"; done
grep -qF "\"packageManager\": \"pnpm@$pnpm_pin\"" d/web/package.json
for r in x r d; do
  for f in site/index.html site/style.css site/main.mjs wrangler.site.jsonc .github/workflows/site.yml .github/workflows/preview-retire.yml; do
    test -f "$r/$f"
  done
  test -x "$r/.github/scripts/deploy-worker.sh"
  test -x "$r/.github/scripts/preview-retire.sh"
  grep -qF '<script type="module" src="main.mjs"></script>' "$r/site/index.html"
  grep -qx '/_site/' "$r/.gitignore"
  grep -qx 'site:' "$r/justfile"
  grep -qF '"directory": "./_site"' "$r/wrangler.site.jsonc"
  grep -qF '"preview_urls": false,' "$r/wrangler.site.jsonc"
  grep -qF '"workers_dev": true' "$r/wrangler.site.jsonc"
  wf=$r/.github/workflows/site.yml
  # Least privilege: contents: read for the workflow, Pages rights on the deploy job alone.
  sed -n '1,/^jobs:/p' "$wf" | has -qx '  contents: read'
  test "$(grep -c 'pages: write' "$wf")" = 1
  test "$(grep -c 'id-token: write' "$wf")" = 1
  deploy_job=$(sed -n '/^  deploy:$/,/^  [a-z]/p' "$wf")
  grep -q '^      pages: write' <<<"$deploy_job"
  grep -q '^      id-token: write' <<<"$deploy_job"
  grep -qx '      name: github-pages' <<<"$deploy_job"
  grep -qxF "    if: github.event_name != 'pull_request' && github.ref == 'refs/heads/main'" <<<"$deploy_job"
  # Every job on a runner has a timeout. notify calls a reusable workflow, which takes none.
  test "$(grep -c '^    timeout-minutes:' "$wf")" = "$(grep -c '^    runs-on:' "$wf")"
  test "$(grep -c '^    runs-on:' "$wf")" -ge 4
  test "$(grep -c 'uses: actions/checkout@' "$wf")" = "$(grep -c 'persist-credentials: false' "$wf")"
  grep -qx '      - run: just site' "$wf"
  grep -qx '          path: _site' "$wf"
  # The preview deploys the build job's artifact: it never runs the build with the token.
  preview_job=$(sed -n '/^  preview:$/,/^  preview-comment:$/p' "$wf")
  (! grep -q 'just site' <<<"$preview_job")
  grep -qx '          name: github-pages' <<<"$preview_job"
  grep -qF "if: github.event_name == 'pull_request' && !github.event.pull_request.draft && github.head_ref != 'chore/copier-update' && !endsWith(github.event.pull_request.user.login, '[bot]') && !endsWith(github.actor, '[bot]')" <<<"$preview_job"
  grep -qxF "        run: '\"\$GITHUB_WORKSPACE/.github/scripts/pr-still-open.sh\"'" <<<"$preview_job"
  # shellcheck disable=SC2016
  grep -qF 'gh api "repos/$REPO/pulls/$PR" --jq '\''.state + " " + (.draft|tostring)'\''' "$r/.github/scripts/pr-still-open.sh"
  # shellcheck disable=SC2016
  grep -qF '[ "$state" != "open false" ]' "$r/.github/scripts/pr-still-open.sh"
  # The PR-state check is its own step, which the deploy step waits on and shares no token with.
  grep -qx '        id: pr' <<<"$preview_job"
  grep -qF "steps.pr.outputs.open == 'true'" <<<"$preview_job"
  upload_step=$(sed -n '/^        id: upload$/,$p' <<<"$preview_job")
  grep -qF 'CLOUDFLARE_API_TOKEN:' <<<"$upload_step"
  (lacks -q GH_TOKEN <<<"$upload_step")
  grep -qx '      pull-requests: read' <<<"$preview_job"
  # The address goes to one pull request comment, keyed apart from a web app's own, from a job
  # of its own, so the write token never shares a runner with the deploy's code.
  test -x "$r/.github/scripts/preview-comment.sh"
  comment_job=$(sed -n '/^  preview-comment:$/,$p' "$wf")
  # shellcheck disable=SC2016
  grep -qF 'preview-comment.sh" "Site preview" "$URL"' <<<"$comment_job"
  grep -qx "    if: needs.preview.outputs.url != ''" <<<"$comment_job"
  grep -qx '      pull-requests: write' <<<"$comment_job"
  (lacks -qE 'CLOUDFLARE|pnpm|deploy-worker' <<<"$comment_job")
  test "$(grep -c 'pull-requests: write' "$wf")" = 1
  # shellcheck disable=SC2016
  grep -qF 'group: preview-site-${{ github.event.pull_request.number }}' <<<"$preview_job"
  grep -qF 'X-Robots-Tag: noindex' <<<"$preview_job"
  grep -qF "dlx wrangler@$wrangler_pin" <<<"$preview_job"
done
# The social card: its source, the head tags that point at the render, and the `just og-card`
# recipe. r's card, edited before its second render, is still edited: it is the project's.
# The web app (d) and the Astro site (y) render theirs to their own public/.
for r in x r d y; do
  grep -qF '<h1>' "$r/docs/og-card.html"
  grep -qx 'og-card:' "$r/justfile"
  # shellcheck disable=SC2016 # the recipe's literal text, not an expansion
  grep -qF 'og.png?v=$(shasum' "$r/justfile"
done
for f in x/site/index.html r/site/index.html d/web/index.html y/site/src/layouts/Base.astro; do
  for t in 'og:image"' 'og:image:width" content="1200"' 'og:image:height" content="630"' 'og:image:alt"' 'twitter:card" content="summary_large_image"'; do
    grep -qF "$t" "$f"
  done
done
grep -qF 'playwright@' r/justfile
# shellcheck disable=SC2016 # a literal "$PWD" in the recipe body
{
  grep -qF '"$PWD/site/og.png"' r/justfile
  grep -qF '"$PWD/site/public/og.png"' y/justfile
  grep -qF '"$PWD/web/public/og.png"' d/justfile
}
grep -qF 'pnpm -C web exec playwright screenshot' d/justfile
# Playwright runs from the lockfile where a package has it: the Starlight docs (st) and a root
# package.json that lists it (rp). Only a render with neither (x) fetches it with dlx.
grep -qF 'pnpm -C docs-site exec playwright screenshot' st/justfile
grep -qx '    pnpm install --frozen-lockfile' rp/justfile
grep -qF 'pnpm exec playwright screenshot' rp/justfile
(lacks -q 'pnpm dlx' st/justfile)
(lacks -q 'pnpm dlx' rp/justfile)
grep -qF 'pnpm dlx playwright@' rn/justfile
grep -qF 'pnpm dlx playwright@' x/justfile
grep -qx '<!-- project edit -->' r/docs/og-card.html
grep -qF 'content="https://example-org.github.io/site-me/og.png"' y/site/src/layouts/Base.astro || grep -qF '"https://example-org.github.io/site-me/og.png"' y/site/src/layouts/Base.astro
# The description is escaped in the card and the alt text.
grep -qF 'Tidies &#34;&lt;b&gt;&#34; tags &amp; more' hush-plain/docs/og-card.html
grep -qF 'og:image:alt" content="my-long-research-pipeline-name: Tidies &#34;&lt;b&gt;&#34; tags &amp; more"' hush-plain/site/index.html
(lacks -rq 'og:image' a/)
# The site build is a required check, and `just check` builds an Astro site.
jq -e '.rules[0].parameters.required_status_checks | any(.context == "site: build")' x/.github/rulesets/main-checks.json >/dev/null
jq -e '.rules[0].parameters.required_status_checks | any(.context == "site: build")' y/.github/rulesets/main-checks.json >/dev/null
(lacks -q '"site: build"' c/.github/rulesets/main-checks.json)
sed -n '/^check:/,/^$/p' y/justfile | has -qx '    @just site'
(sed -n '/^check:/,/^$/p' x/justfile | lacks -q 'just site')

# A second workflow can publish the checked docs. Only the publisher needs Pages rights.
for r in docs-check site-and-docs; do
  wf=$r/.github/workflows/docs.yml
  grep -qx 'docs_deploy: false' "$r/.copier-answers.yml"
  grep -qx '      - run: just docs' "$wf"
  grep -qx '      - run: just docs-page-weight' "$wf"
  (lacks -qE 'deploy-pages|upload-pages-artifact|pages: write|id-token: write|^  deploy:' "$wf")
  jq -e '.rules[0].parameters.required_status_checks | any(.context == "docs: build")' "$r/.github/rulesets/main-checks.json" >/dev/null
done
(lacks -qF 'repos/{owner}/{repo}/pages' docs-check/justfile)
# A stored deployment preference has no effect after removing the docs extra.
(lacks -qF '[documentation](docs)' w/README.md)
grep -qx '      - run: just docs-check' site-and-docs/.github/workflows/docs.yml
grep -qF 'uses: actions/deploy-pages@' site-and-docs/.github/workflows/site.yml
grep -qF 'build_type=workflow' site-and-docs/justfile

# Docs site: m (nested src), k (flat) and h (Go) select docs_site in extras; ds is a library
# without python_api. Built from docs/ with the pinned Zensical, deployed like the site.
zensical_pin=$(pin zensical_version)
mkdocstrings_pin=$(pin mkdocstrings_python_version)
for r in m k h ds; do
  for f in zensical.toml docs-site/pyproject.toml docs/index.md .github/workflows/docs.yml; do test -f "$r/$f"; done
  grep -qx '/_docs/' "$r/.gitignore"
  grep -qx 'site_dir = "_docs"' "$r/zensical.toml"
  grep -qx 'font = false' "$r/zensical.toml"
  grep -qxF 'extra_css = ["assets/docs-tokens.css", "assets/docs.css"]' "$r/zensical.toml"
  grep -qx 'custom_dir = "docs-overrides"' "$r/zensical.toml"
  for asset in .lycheeignore docs/assets/docs.css docs/assets/docs.js docs-overrides/partials/source.html; do
    cmp "$repo/$asset" "$r/$asset"
  done
  # This repo restyles its own tokens; a render gets the template's.
  cmp "$repo/template/docs/{% if docs_site %}assets{% endif %}/docs-tokens.css" "$r/docs/assets/docs-tokens.css"
  grep -qxF '    uv lock --project docs-site' "$r/justfile"
  grep -qxF '    uv run --project docs-site --locked --only-group docs zensical build --strict' "$r/justfile"
  grep -qxF '    uv run --project docs-site --locked --only-group docs zensical serve' "$r/justfile"
  grep -qF "zensical==$zensical_pin" "$r/docs-site/pyproject.toml"
  wf=$r/.github/workflows/docs.yml
  test "$(grep -c 'pages: write' "$wf")" = 1
  grep -qx '          cache-dependency-glob: docs-site/uv.lock' "$wf"
  grep -qx '      - run: just docs' "$wf"
  grep -qx '          path: _docs' "$wf"
  test "$(grep -c 'uses: actions/checkout@' "$wf")" = "$(grep -c 'persist-credentials: false' "$wf")"
  sed -n '/^  deploy:$/,$p' "$wf" | has -qxF "    if: github.event_name != 'pull_request' && github.ref == 'refs/heads/main'"
  grep -q 'build_type=workflow' "$r/justfile"
  # The page-weight budget, with no base path: Zensical links assets relatively.
  test -f "$r/.github/scripts/page-weight.mjs"
  grep -qx '      - run: just docs-page-weight' "$wf"
  grep -qx '    node .github/scripts/page-weight.mjs _docs' "$r/justfile"
  # k adopts a project that keeps its own README.
  # shellcheck disable=SC2016 # literal Markdown
  [ "$r" = k ] || grep -qF '`just docs-page-weight` runs the same check' "$r/DEVELOPMENT.md"
  # DEVELOPMENT.md names the site-wide search budget the script sets.
  search_kb=$(sed -n 's/^const SEARCH_BUDGET_KB = \([0-9]*\);$/\1/p' "$r/.github/scripts/page-weight.mjs")
  [ "$r" = k ] || grep -qF "count once for the whole site, against $search_kb kB." "$r/DEVELOPMENT.md"
done
# Docs engines: Zensical for the Python and Go renders above and the zt one, Starlight for the Rust
# one (the default there), a Python one that asked for it and the web app's twin.
astro_pin=$(pin astro_version)
starlight_pin=$(pin starlight_version)
satteri_pin=$(pin satteri_version)
axe_pin=$(pin axe_playwright_version)
playwright_pin=$(pin playwright_version)
grep -qx 'docs_engine: zensical' zt/.copier-answers.yml
grep -qx 'docs_engine: zensical' m/.copier-answers.yml
grep -qx 'docs_engine: starlight' st/.copier-answers.yml
for r in st sp nw zs; do
  for f in astro.config.mjs package.json pnpm-workspace.yaml csp-hash.mjs markdown.mjs check.mjs axe.mjs src/content.config.mjs src/styles/docs.css public/favicon.svg; do
    test -f "$r/docs-site/$f"
  done
  test -f "$r/docs/assets/docs-tokens.css"
  cmp "$repo/template/docs/{% if docs_site %}assets{% endif %}/docs-tokens.css" "$r/docs/assets/docs-tokens.css"
  grep -qF '"../docs/assets/docs-tokens.css"' "$r/docs-site/astro.config.mjs"
  # No Zensical files, and no mkdocstrings.
  for f in zensical.toml docs-overrides docs-site/pyproject.toml .lycheeignore docs/assets/docs.css docs/assets/docs.js docs/reference.md; do test ! -e "$r/$f"; done
  jq -e --arg a "$astro_pin" --arg s "$starlight_pin" --arg m "$satteri_pin" --arg x "$axe_pin" --arg p "$playwright_pin" \
    '.dependencies.astro == $a and .dependencies["@astrojs/starlight"] == $s and .dependencies["@astrojs/markdown-satteri"] == $m
     and .devDependencies["@axe-core/playwright"] == $x and .devDependencies.playwright == $p' "$r/docs-site/package.json" >/dev/null
  jq -e --arg v "pnpm@$pnpm_pin" '.packageManager == $v' "$r/docs-site/package.json" >/dev/null
  grep -qx 'minimumReleaseAge: 10080' "$r/docs-site/pnpm-workspace.yaml"
  grep -qx '/_docs/' "$r/.gitignore"
  grep -qx '/docs-site/.astro/' "$r/.gitignore"
  grep -qE '^const BASE = "/[a-z0-9.-]+";$' "$r/docs-site/astro.config.mjs"
  grep -qx 'docs-sync:' "$r/justfile"
  grep -qx '    pnpm -C docs-site install --frozen-lockfile' "$r/justfile"
  grep -qx '    pnpm -C docs-site run check' "$r/justfile"
  grep -qx 'docs-check:' "$r/justfile"
  # shellcheck disable=SC2016 # a literal "$PWD" in the recipe body
  grep -qF '"$PWD/docs-site/public/og.png"' "$r/justfile"
  grep -qF "docs-site/astro.config.mjs" "$r/justfile"
  (lacks -q 'zensical' "$r/justfile")
  grep -qx 'const OG = "og.png";' "$r/docs-site/astro.config.mjs"
  # The workflow builds with pnpm, audits the lockfile, runs axe, and deploys the same artifact.
  wf=$r/.github/workflows/docs.yml
  grep -qx '      - run: just docs' "$wf"
  grep -qx '      - run: just docs-check' "$wf"
  # Playwright's Chromium is restored before docs-check and saved on the default branch.
  test "$(grep -c '          path: ~/.cache/ms-playwright' "$wf")" = 2
  grep -qF "key: playwright-docs-\${{ runner.os }}-\${{ hashFiles('docs-site/pnpm-lock.yaml') }}" "$wf"
  grep -qxF "      - if: github.ref == format('refs/heads/{0}', github.event.repository.default_branch) && steps.playwright-cache.outputs.cache-hit != 'true'" "$wf"
  grep -qx '      - run: just docs-page-weight' "$wf"
  # shellcheck disable=SC2016 # literal $( in the recipe
  grep -qF '    node .github/scripts/page-weight.mjs _docs "$(node --input-type=module -e' "$r/justfile"
  # Pagefind loads its index on the first search, so no site-wide search line here.
  (lacks -qF 'count once for the whole site' "$r/DEVELOPMENT.md")
  grep -qx '          package_json_file: docs-site/package.json' "$wf"
  grep -qx '          path: _docs' "$wf"
  (lacks -q 'setup-uv' "$wf")
  test "$(grep -c 'pages: write' "$wf")" = 1
  test "$(grep -c 'uses: actions/checkout@' "$wf")" = "$(grep -c 'persist-credentials: false' "$wf")"
  sed -n '/^  deploy:$/,$p' "$wf" | has -qxF "    if: github.event_name != 'pull_request' && github.ref == 'refs/heads/main'"
  grep -q 'build_type=workflow' "$r/justfile"
done
# The policy starts from default-src 'none'; check.mjs refuses a host or * in the built pages.
grep -qF "default-src 'none'" st/docs-site/csp-hash.mjs
grep -qx 'docs_engine: starlight' zs/.copier-answers.yml
# A root TypeScript package leaves docs-site/ to itself in knip, and its biome passes the
# docs-site files as they render. CI's typescript job runs knip on such a render.
jq -e '.knip.ignoreFiles == [".github/scripts/page-weight.mjs", "docs-site/**"]' zs/package.json >/dev/null
jq -e '.knip.ignoreFiles == [".github/scripts/page-weight.mjs"]' zt/package.json >/dev/null
rm -rf zs-biome
cp -R zs zs-biome
git -C zs-biome init -q
(cd zs-biome && pnpm dlx "@biomejs/biome@$(jq -r '.devDependencies["@biomejs/biome"]' package.json)" check docs-site) >zs-biome.log 2>&1 || {
  cat zs-biome.log >&2
  exit 1
}
rm -rf zs-biome
# Python with Starlight keeps its stack's files and gets no API reference.
(lacks -q 'mkdocstrings' sp/justfile)
test ! -e sp/docs/reference.md
# Updates leave the project's tokens, config and favicon alone.
for f in docs/assets/docs-tokens.css docs-site/astro.config.mjs docs-site/public/favicon.svg; do
  grep -qxF "  - /$f" "$repo/copier.yml"
done
# The Rust render builds its decision records into pages, and links between pages resolve.
test -f st/docs/decisions/README.md
cp -R st "$out/st-build"
# shellcheck disable=SC2016 # backticks written to the page, not run
printf '# Guide\n\nSee [home](index.md), [decisions](decisions/README.md), [Cargo](../Cargo.toml) and [here](#setup).\n\n## Setup\n\n```sh\njust docs\n```\n\n| a | b |\n| - | - |\n| `x` | y |\n' >"$out/st-build/docs/guide.md"
# A fenced "# comment" is not the page's title, and a link with an escaped space finds its file.
# shellcheck disable=SC2016 # backticks written to the page, not run
printf '```sh\n# not the title\n```\n\n# Fenced title\n\nSee [notes](my%%20notes.md).\n' >"$out/st-build/docs/fenced.md"
printf '# My notes\n\nNotes.\n' >"$out/st-build/docs/my notes.md"
test -f "$out/st-build/Cargo.toml"
(cd "$out/st-build" && git init -q && just docs-sync docs-hashes docs docs-check) >starlight-build.log 2>&1 || {
  tail -40 starlight-build.log >&2
  exit 1
}
grep -qF 'href="/star-me/guide/"' "$out/st-build/_docs/index.html"
# A warning on day one hides the one that matters later.
(lacks -q 'WARN' starlight-build.log)
grep -qF '<title>star-me</title>' "$out/st-build/_docs/index.html"
grep -qF '<a href="/star-me/">overview</a>' "$out/st-build/_docs/404.html"
# A Rust repo with the Starlight docs installs Node packages too: it ignores node_modules/, its
# DEVELOPMENT.md asks for pnpm, and the YAML hooks leave the real lockfile the build wrote alone.
grep -qx 'node_modules/' st/.gitignore
grep -qF '[pnpm](https://pnpm.io)' st/DEVELOPMENT.md
rm -rf st-hooks
cp -R st st-hooks
cp "$out/st-build/docs-site/pnpm-lock.yaml" st-hooks/docs-site/
git -C st-hooks init -q
git -C st-hooks add -A
(cd st-hooks && quiet uvx -q "prek${PREK_VERSION:+@$PREK_VERSION}" run --all-files check-yaml yamlfmt yamllint)
git -C st-hooks diff --quiet docs-site/pnpm-lock.yaml
rm -rf st-hooks
# The page-weight budget passes, with the base read from astro.config.mjs; a page over it fails.
(cd "$out/st-build" && just docs-page-weight) >starlight-weight.log 2>&1 || {
  cat starlight-weight.log >&2
  exit 1
}
grep -q '^guide/index.html ' starlight-weight.log
sed -i.bak 's/^const DEFAULT_BUDGET_KB = 200;$/const DEFAULT_BUDGET_KB = 1;/' "$out/st-build/.github/scripts/page-weight.mjs"
(lacks -q 'DEFAULT_BUDGET_KB = 200;' "$out/st-build/.github/scripts/page-weight.mjs")
if (cd "$out/st-build" && just docs-page-weight) >starlight-heavy.log 2>&1; then
  echo "check-render: docs-page-weight passed a Starlight page over a 1 kB budget" >&2
  exit 1
fi
grep -q '^over budget: index.html ' starlight-heavy.log
mv "$out/st-build/.github/scripts/page-weight.mjs.bak" "$out/st-build/.github/scripts/page-weight.mjs"
grep -qF '<title>Fenced title | star-me</title>' "$out/st-build/_docs/fenced/index.html"
grep -qF 'href="/star-me/my%20notes/"' "$out/st-build/_docs/fenced/index.html"
test -f "$out/st-build/_docs/my notes/index.html"
# Starlight's sitemap lists the canonical, slash-ended addresses that check.mjs compares.
grep -qF '<loc>https://example-org.github.io/star-me/guide/</loc>' "$out/st-build/_docs/sitemap-0.xml"
grep -rqF 'https://github.com/example-org/star-me/blob/main/Cargo.toml' "$out/st-build/_docs/guide/index.html"
grep -qF 'name="robots" content="noindex"' "$out/st-build/_docs/404.html"
grep -qF "default-src 'none'; script-src 'self' 'wasm-unsafe-eval' 'sha256-" "$out/st-build/_docs/index.html"
# The inline scripts are the ones in script-hashes.json: a file without one of them, or with an
# extra one, or no file at all, stops `just docs`.
test "$(jq length "$out/st-build/docs-site/script-hashes.json")" -ge 1
cp "$out/st-build/docs-site/script-hashes.json" "$out/script-hashes.json"
jq '.[1:]' "$out/script-hashes.json" >"$out/st-build/docs-site/script-hashes.json"
if (cd "$out/st-build" && pnpm -C docs-site run check) >starlight-hashes.log 2>&1; then
  echo "a docs site with an inline script missing from script-hashes.json passed its check" >&2
  exit 1
fi
grep -qF 'an inline script is not in script-hashes.json' starlight-hashes.log
jq '. + ["sha256-extra"]' "$out/script-hashes.json" >"$out/st-build/docs-site/script-hashes.json"
if (cd "$out/st-build" && pnpm -C docs-site run check) >starlight-hashes.log 2>&1; then
  echo "a docs site with a stale entry in script-hashes.json passed its check" >&2
  exit 1
fi
grep -qF 'lists a script no page has' starlight-hashes.log
rm "$out/st-build/docs-site/script-hashes.json"
if (cd "$out/st-build" && pnpm -C docs-site run check) >starlight-hashes.log 2>&1; then
  echo "a docs site with no script-hashes.json passed its check" >&2
  exit 1
fi
grep -qF 'script-hashes.json is missing' starlight-hashes.log
cp "$out/script-hashes.json" "$out/st-build/docs-site/script-hashes.json"
# A link to a file that does not exist stops the build.
printf '# Broken\n\n[gone](missing.md)\n' >"$out/st-build/docs/broken.md"
if (cd "$out/st-build" && just docs) >starlight-broken.log 2>&1; then
  echo "a docs page linking a missing file built" >&2
  exit 1
fi
grep -qF 'points to a file that does not exist' starlight-broken.log
rm "$out/st-build/docs/broken.md"
# A raw <script> in the Markdown stops the build: the policy would allow it by its hash.
printf '# Scripted\n\nText <script>alert(1)</script> here.\n' >"$out/st-build/docs/scripted.md"
if (cd "$out/st-build" && just docs) >starlight-script.log 2>&1; then
  echo "a docs page with a <script> built" >&2
  exit 1
fi
grep -qF "a <script> in the Markdown would run under the page's policy" starlight-script.log
rm "$out/st-build/docs/scripted.md"
# k keeps its own README.
for r in m h ds; do grep -qx '### Documentation' "$r/DEVELOPMENT.md"; done
for r in m h; do
  jq -e '.rules[0].parameters.required_status_checks | any(.context == "docs: build")' "$r/.github/rulesets/main-checks.json" >/dev/null
done
# The API reference only for a Python library used through its API.
for r in m k; do
  test -f "$r/docs/reference.md"
  grep -qF "mkdocstrings-python==$mkdocstrings_pin" "$r/docs-site/pyproject.toml"
done
grep -qx '::: mutate_me' m/docs/reference.md
grep -qx 'paths = \["py/src"\]' m/zensical.toml
grep -qx 'paths = \["\."\]' k/zensical.toml
for r in h ds; do
  test ! -e "$r/docs/reference.md"
  (lacks -q 'mkdocstrings' "$r/docs-site/pyproject.toml")
  (lacks -q 'mkdocstrings' "$r/zensical.toml")
done
# The badge page links SECURITY.md outside docs/ by URL, which a strict build accepts.
grep -qF '[SECURITY.md](https://github.com/example-org/example/blob/main/.github/SECURITY.md)' h/docs/assurance-case.md
for r in a c x w; do
  test ! -e "$r/zensical.toml"
  test ! -e "$r/.github/workflows/docs.yml"
  (lacks -q '^docs:' "$r/justfile")
done
(lacks -q '"docs: build"' c/.github/rulesets/main-checks.json)
# A strict build refuses a fresh render until the docs dependencies have a lockfile.
if (cd "$sw/m" && just docs) >zensical-unlocked.log 2>&1; then
  echo "Zensical built without a lockfile" >&2
  exit 1
fi
grep -qF 'uv.lock' zensical-unlocked.log
test ! -e "$sw/m/docs-site/uv.lock"
# A docs migration must keep an existing application workspace's lock and Python range.
(
  workspace=$(mktemp -d)
  trap 'rm -rf "$workspace"' EXIT
  cp -R k "$workspace/project"
  cd "$workspace/project"
  cat >pyproject.toml <<'TOML'
[project]
name = "workspace-app"
version = "0.1.0"
requires-python = ">=3.12"

[tool.uv.workspace]
members = ["*-site"]
exclude = ["docs-site"]
TOML
  uv lock
  cp uv.lock before.lock
  sed '/^exclude = /d' pyproject.toml >pyproject.included.toml
  mv pyproject.toml pyproject.excluded.toml
  mv pyproject.included.toml pyproject.toml
  if just docs-sync >included.log 2>&1; then
    echo "docs-sync accepted an application workspace that includes docs-site" >&2
    exit 1
  fi
  grep -qF 'Exclude docs-site' included.log
  cmp before.lock uv.lock
  test ! -e docs-site/uv.lock
  mv pyproject.excluded.toml pyproject.toml
  just docs-sync
  cmp before.lock uv.lock
  grep -q '^requires-python = "==3.14\.\*"$' docs-site/uv.lock

  mkdir -p fake-bin
  printf '#!/bin/sh\nprintf "%%s\\n" "$@"\n' >fake-bin/gh
  chmod +x fake-bin/gh
  PATH="$PWD/fake-bin:$PATH" just repo-about >with-url.log
  grep -qx -- '--homepage' with-url.log
  grep -qx -- 'https://example-org.github.io/adopt-me/' with-url.log
  sed '/^site_url = /d' zensical.toml >zensical.no-url.toml
  mv zensical.no-url.toml zensical.toml
  PATH="$PWD/fake-bin:$PATH" just repo-about >without-url.log
  (lacks -qx -- '--homepage' without-url.log)
  grep -qx -- 'python' without-url.log
)
# A real strict build: the API reference from the docstrings, and the badge pages. The home
# page gets a code block, whose copy button check-browser.sh clicks.
# shellcheck disable=SC2016 # backticks written to the page, not run
printf '\n## Usage\n\n```sh\njust docs\n```\n' >>"$sw/m/docs/index.md"
(cd "$sw/m" && just docs-sync docs && just docs-page-weight) >zensical-weight.log 2>&1 || {
  cat zensical-weight.log >&2
  exit 1
}
grep -q '^reference/index.html ' zensical-weight.log
grep -q '^search index and worker (site-wide) ' zensical-weight.log
# The search index its theme fetches on load is one site-wide line with its own budget: an
# index of 250 kB that gzip cannot shrink puts that line over, and no page with it.
cp -R "$sw/m/_docs" "$sw/m-heavy-index"
head -c 250000 /dev/urandom >"$sw/m-heavy-index/search.json"
if node "$sw/m/.github/scripts/page-weight.mjs" "$sw/m-heavy-index" >zensical-heavy-index.log 2>&1; then
  echo "check-render: docs-page-weight left out a Zensical search index over the budget" >&2
  exit 1
fi
grep -q '^over budget: search index and worker (site-wide) weighs ' zensical-heavy-index.log
(lacks -q '^over budget: reference/index.html ' zensical-heavy-index.log)
rm -rf "$sw/m-heavy-index"
grep -qF 'Add two numbers' "$sw/m/_docs/reference/index.html"
# The home page's title is the site name once; other pages add it after their own.
grep -qF '<title>mutate-me</title>' "$sw/m/_docs/index.html"
grep -qF '<title>API reference - mutate-me</title>' "$sw/m/_docs/reference/index.html"
# Old links land on a 404 page that links back to the home page.
grep -qF '<a href="/mutate-me/">overview</a>' "$sw/m/_docs/404.html"
# Code blocks carry no empty line-anchor links, which axe flags as links without a name.
grep -qF '<code>' "$sw/m/_docs/reference/index.html"
(lacks -q '__codelineno' "$sw/m/_docs/reference/index.html")
(cd "$sw/h" && just docs-sync docs)
test -f "$sw/h/_docs/assurance-case/index.html"
# k's flat package: mkdocstrings finds the module at the root, through paths = ["."].
(cd "$sw/k" && just docs-sync docs)
# A private repo's page has no links into the repo, which its readers cannot open.
(lacks -rq 'github.com/' hush-plain/site hush-astro/site/src)
grep -q 'href="https://github.com/.*/issues"' x/site/index.html
# The plain starter is a tool page: the job under the name, or a TODO without a
# description; an input, a result and one action; a privacy line its CSP keeps true.
grep -qxF '    <p class="job">Tidies &#34;&lt;b&gt;&#34; tags &amp; more</p>' hush-plain/site/index.html
(lacks -q 'TODO: one sentence' hush-plain/site/index.html)
grep -qF 'TODO: one sentence naming the job' x/site/index.html
(lacks -q 'class="job"' x/site/index.html)
for r in x hush-plain; do
  grep -qF '<textarea id="input"' "$r/site/index.html"
  grep -qF '<pre id="result"' "$r/site/index.html"
  grep -qF '<button type="button" id="copy" class="primary">' "$r/site/index.html"
  grep -qF "content=\"default-src 'none'; script-src 'self';" "$r/site/index.html"
  (grep -F 'http-equiv="Content-Security-Policy"' "$r/site/index.html" | lacks -q 'connect-src')
  grep -qF 'what you type or open never leaves this page' "$r/site/index.html"
  node --check "$r/site/main.mjs"
done
grep -q 'Skip to the content' hush-astro/site/src/layouts/Base.astro
# The Astro layout holds the description as an expression, which Astro escapes at build. A
# quoted attribute would end at the description's first quote and fail the build.
grep -qxF '    <meta name="description" content={ "Tidies \"<b>\" tags & more" } />' hush-astro/site/src/layouts/Base.astro
# Site previews are <slug>-site-pr-<n>, apart from a web app's <slug>-pr-<n>.
# shellcheck disable=SC2016
grep -qF 'deploy-worker.sh" Preview "cli-me-site-pr-$PR" --config wrangler.site.jsonc' x/.github/workflows/site.yml
# shellcheck disable=SC2016
grep -qF 'deploy-worker.sh" Preview "pipe-me-site-pr-$PR" --config wrangler.site.jsonc' d/.github/workflows/site.yml
# One retire job per prefix, each in the group of the preview job it retires, so a site
# preview and a web-app preview of one PR never share a group.
grep -qx '          - {slug: cli-me-site, group: preview-site}' x/.github/workflows/preview-retire.yml
test "$(grep -c '^          - {slug: ' x/.github/workflows/preview-retire.yml)" = 1
grep -qx '          - {slug: pipe-me, group: preview}' d/.github/workflows/preview-retire.yml
grep -qx '          - {slug: pipe-me-site, group: preview-site}' d/.github/workflows/preview-retire.yml
grep -qx '          - {slug: app, group: preview}' s/.github/workflows/preview-retire.yml
test "$(grep -c '^          - {slug: ' s/.github/workflows/preview-retire.yml)" = 1
# Without a package.json, the preview job's pnpm comes from the pin; with one, from it.
grep -qxF "          version: \"$pnpm_pin\"" x/.github/workflows/site.yml
grep -qx '          package_json_file: web/package.json' d/.github/workflows/site.yml
# The starter page builds as it is.
(cd "$sw/x" && just site) >site-build.log 2>&1 || {
  cat site-build.log >&2
  exit 1
}
test -f "$sw/x/_site/index.html"
test -f "$sw/x/_site/main.mjs"
# The page-weight budget runs after the build, in CI and by hand, and passes on the starter.
for r in x r d y t; do
  test -f "$r/.github/scripts/page-weight.mjs"
  grep -qx '      - run: just site-page-weight' "$r/.github/workflows/site.yml"
  # shellcheck disable=SC2016 # literal Markdown
  grep -qF '`just site-page-weight` runs the same check' "$r/DEVELOPMENT.md"
done
grep -qx '    node .github/scripts/page-weight.mjs _site' x/justfile
grep -qx '    node .github/scripts/page-weight.mjs site/dist /site-me' y/justfile
sed -n '/^check:/,/^$/p' y/justfile | has -qx '    @just site-page-weight'
for r in a w; do test ! -e "$r/.github/scripts/page-weight.mjs"; done
(cd "$sw/x" && just site-page-weight) >x-page-weight.log 2>&1 || {
  cat x-page-weight.log >&2
  exit 1
}
# The starter's own stylesheet and module count, through their relative links.
x_kb=$(awk '$1 == "index.html" { print $2 }' x-page-weight.log)
awk -v kb="$x_kb" -v min="$(cd "$sw/x/_site" && cat index.html style.css main.mjs | gzip -c | wc -c)" 'BEGIN { exit !(kb * 1000 >= min * 0.9) }'
# Fixtures: a root-relative link under the base path and the module it imports count; a
# dynamic import, a cross-origin script, a commented-out tag, 404.html and a redirect stub do not.
# An import-looking comment warns, and a stray % in a link is a file name, not an error.
pw=$out/page-weight
weigh() { # fixture, expected exit code, base path
  local rc=0
  node x/.github/scripts/page-weight.mjs "$pw/$1" ${3:+"$3"} >"$pw/$1.out" 2>&1 || rc=$?
  [ "$rc" = "$2" ] || {
    echo "check-render: page-weight on $1 exited $rc, not $2" >&2
    cat "$pw/$1.out" >&2
    return 1
  }
}
mkdir -p "$pw/heavy/docs" "$pw/light" "$pw/broken"
printf '<link rel="stylesheet" href="/me/a.css"><script type="module" src="/me/app.js"></script>\n' >"$pw/heavy/docs/index.html"
printf 'body{}\n' >"$pw/heavy/a.css"
printf 'import "./dep.mjs";\n' >"$pw/heavy/app.js"
head -c 250000 /dev/urandom >"$pw/heavy/dep.mjs"
weigh heavy 1 /me
grep -qE '^over budget: docs/index.html weighs 2[45][0-9]\.[0-9] kB, its budget is 200 kB$' "$pw/heavy.out"
weigh heavy 1 /me/
grep -qE '^over budget: docs/index.html weighs 2[45][0-9]\.[0-9] kB, its budget is 200 kB$' "$pw/heavy.out"
grep -qF 'raise DEFAULT_BUDGET_KB or add an OVERRIDES entry' "$pw/heavy.out"
printf '<!-- <script src="gone.js"> --><script src="https://cdn.example.org/big.js"></script><script type="module" src="app.js"></script>\n' >"$pw/light/index.html"
printf 'import("./dep.mjs");\n// import "./widget.js" to add the widget\n' >"$pw/light/app.js"
cp "$pw/heavy/dep.mjs" "$pw/light/dep.mjs"
printf '<script src="dep.mjs"></script><script src="gone.js"></script>\n' >"$pw/light/404.html"
printf '<meta http-equiv="refresh" content="0; url=/"><script src="gone.js"></script>\n' >"$pw/light/old.html"
weigh light 0
(lacks -qE '^(404|old)\.html' "$pw/light.out")
grep -qxF "skipped: app.js seems to import widget.js, which is not in $pw/light/" "$pw/light.out"
printf '<img src="logo.png"><img src="a%%zz.png">\n' >"$pw/broken/index.html"
weigh broken 2
grep -qxF "missing file: index.html links to logo.png, which is not in $pw/broken/ (pass the base path if links carry one)" "$pw/broken.out"
weigh absent 2
grep -qxF "No $pw/absent/ folder: build the site first." "$pw/absent.out"
# The clean tag and dirty stamp reach the artifact and the starter footer.
cp -R x/site revision-site
mkdir revision-fixture
mv revision-site revision-fixture/site
cp x/justfile revision-fixture/
(
  cd revision-fixture
  while IFS= read -r git_var; do unset "$git_var"; done < <(git rev-parse --local-env-vars)
  git init -q
  git add justfile site/index.html
  git -c commit.gpgsign=false commit -qm 'test: add revision fixture'
  git tag 'v1&<test>'
  just site
  grep -qxF 'v1&<test>' _site/version.txt
  grep -qF 'Revision: v1&amp;&lt;test&gt;</p>' _site/index.html
  echo '<!-- work in progress -->' >>site/index.html
  just site
  grep -qxF 'v1&<test>-dirty' _site/version.txt
  grep -qF 'Revision: v1&amp;&lt;test&gt;-dirty</p>' _site/index.html
  # An archive below a different Git root has no tracked justfile there.
  mkdir archive
  cp justfile archive/
  cp -R site archive/
  (cd archive && just site)
  grep -qx 'unknown' archive/_site/version.txt
  grep -qF 'Revision: unknown</p>' archive/_site/index.html
  git add archive/justfile archive/site/index.html
  (cd archive && just site)
  grep -qxF 'v1&<test>-dirty' archive/_site/version.txt
) >site-revision.log 2>&1 || {
  cat site-revision.log >&2
  exit 1
}
# The preview job's assembly step runs on a fake Pages artifact: the build under /<repo>/,
# a redirect to it and the noindex header.
assemble=$out/fake-preview-assemble
rm -rf "$assemble" && mkdir -p "$assemble/pages" "$assemble/art"
echo '<h1>hi</h1>' >"$assemble/art/index.html"
tar -cf "$assemble/pages/artifact.tar" -C "$assemble/art" .
uv run --no-project --with pyyaml python -I -c '
import sys, yaml
steps = yaml.safe_load(open(sys.argv[1]))["jobs"]["preview"]["steps"]
(run,) = [s["run"] for s in steps if "artifact.tar" in s.get("run", "")]
print(run)' x/.github/workflows/site.yml >"$assemble/step.sh"
(cd "$assemble" && RUNNER_TEMP=$assemble bash -e step.sh)
grep -qx '<h1>hi</h1>' "$assemble/_site/cli-me/index.html"
grep -qx '/ /cli-me/ 302' "$assemble/_site/_redirects"
grep -qx '  X-Robots-Tag: noindex' "$assemble/_site/_headers"
# A nested package's knip never sees the page's files.
jq -e '.knip | has("ignoreFiles") | not' d/web/package.json >/dev/null
# The preview serves the build under /<repo>/, as Pages does.
grep -qF "printf '/ /cli-me/ 302\n' > _site/_redirects" x/.github/workflows/site.yml
test ! -e x/site/package.json
# A project without the site gets none of it.
for r in a m w; do
  test ! -e "$r/site"
  test ! -e "$r/wrangler.site.jsonc"
  test ! -e "$r/.github/workflows/site.yml"
  test ! -e "$r/.github/workflows/preview-retire.yml"
  test ! -e "$r/.github/scripts/preview-retire.sh"
  test ! -e "$r/.github/scripts/deploy-worker.sh"
  test ! -e "$r/.github/scripts/preview-comment.sh"
  (lacks -q '_site' "$r/.gitignore")
  (lacks -qx 'site:' "$r/justfile")
done
# m turns Pages on for its docs site.
for r in a w; do (lacks -qF 'repos/{owner}/{repo}/pages' "$r/justfile"); done
(lacks -q 'app-site' s/.github/workflows/preview-retire.yml)
# Astro site: y has no TypeScript stack, so the site's node and pnpm come from site.yml and
# site/package.json alone. t has it beside a TypeScript package at the root.
test -n "$astro_pin"
for r in y t; do
  for f in astro.config.mjs package.json pnpm-workspace.yaml src/layouts/Base.astro src/pages/index.astro src/pages/about.md; do
    test -f "$r/site/$f"
  done
  test ! -e "$r/site/index.html"
  test -f "$r/site/scripts/checkLicenses.mjs"
  jq -e '.scripts.licenses == "pnpm licenses list --prod --json | node scripts/checkLicenses.mjs"' "$r/site/package.json" >/dev/null
  grep -qx '    pnpm -C site run licenses' "$r/justfile"
  printf '{"MIT":[{"name":"p","versions":["1.0.0"]}]}' | node "$r/site/scripts/checkLicenses.mjs" >/dev/null
  if printf '{"GPL-3.0-only":[{"name":"p","versions":["1.0.0"]}]}' | node "$r/site/scripts/checkLicenses.mjs" >/dev/null 2>&1; then
    echo "Astro license check allowed GPL-3.0-only in an MIT project" >&2
    exit 1
  fi
  jq -e --arg v "$astro_pin" '.devDependencies.astro == $v' "$r/site/package.json" >/dev/null
  jq -e --arg v "pnpm@$pnpm_pin" '.packageManager == $v' "$r/site/package.json" >/dev/null
  grep -qx 'minimumReleaseAge: 10080' "$r/site/pnpm-workspace.yaml"
  grep -qx '/site/dist/' "$r/.gitignore"
  grep -qx '/site/.astro/' "$r/.gitignore"
  grep -qF '"directory": "./site/dist"' "$r/wrangler.site.jsonc"
  grep -qx '    pnpm -C site install --frozen-lockfile' "$r/justfile"
  grep -qx 'site-sync:' "$r/justfile"
  wf=$r/.github/workflows/site.yml
  grep -qx '          path: site/dist' "$wf"
  # The build job sets up node and pnpm from the site's own package.json.
  sed -n '/^  build:$/,/^  deploy:$/p' "$wf" | has -qx '          package_json_file: site/package.json'
  sed -n '/^  build:$/,/^  deploy:$/p' "$wf" | has -q 'uses: actions/setup-node@'
  # Every push and pull request audits the site's dependencies, in a job of its own (parse.sh).
  sed -n '/^  audit:$/,$p' "$wf" | grep -A1 -x '      - run: pnpm audit --audit-level=moderate' | has -qx '        working-directory: site'
  # Pages serves the site under /<repo>/, and so does its preview.
  grep -qx "  base: \"/$([ "$r" = y ] && echo site-me || echo lib-me)\"," "$r/site/astro.config.mjs"
  # The lockfile it writes is skipped by the YAML hooks at any depth.
  grep -qxF '  - "**/pnpm-lock.yaml"' "$r/.yamlfmt"
  test "$(grep -cxF '        exclude: (^|/)pnpm-lock\.yaml$' "$r/.pre-commit-config.yaml")" -ge 2
done
# The TypeScript package and Astro site use the same checker; unlicensed and plain sites have none.
cmp t/scripts/checkLicenses.mjs t/site/scripts/checkLicenses.mjs
for r in hush-astro hush-plain x; do
  test ! -e "$r/site/scripts/checkLicenses.mjs"
  (lacks -q 'pnpm -C site run licenses' "$r/justfile")
done
jq -e '.scripts | has("licenses") | not' hush-astro/site/package.json >/dev/null
grep -qx '          version: "'"$pnpm_pin"'"' y/.github/workflows/site.yml
(lacks -q 'pnpm audit' x/.github/workflows/site.yml)
# shellcheck disable=SC2016
grep -qF 'tar -xf "$RUNNER_TEMP/pages/artifact.tar" -C site/dist/site-me' y/.github/workflows/site.yml
grep -qF "printf '/ /site-me/ 302\n' > site/dist/_redirects" y/.github/workflows/site.yml
# The site's package.json gets its own Dependabot entry; Renovate finds every package.json.
grep -A1 -x '  - package-ecosystem: npm' y/.github/dependabot.yml | has -qx '    directory: /site'
(lacks -q 'directory: /site' x/.github/dependabot.yml)
(lacks -q 'ignorePaths\|enabledManagers' d/renovate.json5)
# A root package's tools leave the site alone: knip reports none of it, biome skips the
# .astro files it can only half read.
jq -e '.knip.ignoreFiles == [".github/scripts/page-weight.mjs", "site/**"]' t/package.json >/dev/null
jq -e '.files.includes | index("!site/**/*.astro")' t/biome.json >/dev/null
(lacks -q 'astro' x/.github/workflows/site.yml)
# The starter pages are the project's; package.json stays the template's.
for f in r/site/index.html r/site/style.css r/site/main.mjs y/site/astro.config.mjs \
  y/site/src/layouts/Base.astro y/site/src/pages/index.astro y/site/src/pages/about.md; do
  grep -q 'project edit' "$f"
done
(lacks -q 'project edit' y/site/package.json)
# It builds: every page, Markdown included, inside the layout.
astro_start=$SECONDS
(cd "$sw/y" && just site-sync && just site) >astro-build.log 2>&1 || {
  cat astro-build.log >&2
  exit 1
}
echo "check-render: the Astro build took $((SECONDS - astro_start)) s" >&2
test -f "$sw/y/site/dist/index.html"
test -f "$sw/y/site/dist/about/index.html"
grep -qxF 'unknown' "$sw/y/site/dist/version.txt"
grep -qF 'Revision: unknown</p>' "$sw/y/site/dist/index.html"
grep -qF 'TODO: the tool or the report goes here' "$sw/y/site/dist/index.html"
grep -qF '<h1>About</h1>' "$sw/y/site/dist/about/index.html"
grep -qF 'href="/site-me/about/"' "$sw/y/site/dist/index.html"
# The Astro build's links carry the Pages base path, which the budget strips.
(cd "$sw/y" && just site-page-weight) >y-page-weight.log 2>&1 || {
  cat y-page-weight.log >&2
  exit 1
}
grep -q '^about/index.html ' y-page-weight.log
test -f "$sw/y/site/pnpm-lock.yaml"
# just site-serve serves each starter at the address its comment names. The port must be
# free first: astro dev leaves the process group, so the cleanup kills what holds the port.
site_serve() { # render, URL, text the page holds, recipe
  local recipe=${4:-site-serve} pid rc=0
  local log=$out/${1##*/}-$recipe.log
  if [ "$recipe" = site-serve ]; then grep -qF "at $2" "$1/justfile"; fi
  (! fuser -s -n tcp 4321) || {
    echo "check-render: port 4321 is in use; stop what serves it" >&2
    return 1
  }
  (cd "$1" && exec setsid just "$recipe") >"$log" 2>&1 {port_lock}>&- &
  pid=$!
  # A dev server's first start installs and compiles, which takes minutes on a loaded host.
  curl -fsS --retry 180 --retry-max-time 180 --retry-connrefused --retry-delay 1 --max-time 10 -o "$log.html" "$2" || {
    rc=$?
    echo "check-render: just $recipe in $1 served nothing at $2 within 180 s" >&2
  }
  [ "$rc" -ne 0 ] || grep -qF "$3" "$log.html" || rc=$?
  kill -- "-$pid" 2>/dev/null || true
  fuser -s -k -n tcp 4321 || true
  wait "$pid" || true
  for _ in $(seq 60); do
    fuser -s -n tcp 4321 || break
    sleep 0.5
  done
  [ "$rc" -eq 0 ] || {
    cat "$log" >&2
    return 1
  }
}
# setsid, flock and `fuser -n` are Linux-only, so macOS runs skip this; CI fails without them.
if ! command -v setsid >/dev/null || ! command -v fuser >/dev/null || ! command -v flock >/dev/null; then
  [ -z "${CI:-}" ] || {
    echo "check-render: the dev-server checks need setsid, fuser and flock" >&2
    exit 1
  }
  echo "check-render: skipped the dev-server checks (needs setsid, fuser and flock)" >&2
else
  # The recipe's port is fixed, so runs in other worktrees and sessions take turns here.
  # Not $TMPDIR, which differs per session. Made writable by all and opened read-only: in a
  # sticky /var/tmp the kernel refuses to open another user's file for writing.
  # Background jobs close the descriptor, or a server left running would keep the lock.
  port_lock_file=/var/tmp/check-render-port-4321.lock
  [ -e "$port_lock_file" ] || (umask 0 && : >"$port_lock_file") 2>/dev/null || true
  exec {port_lock}<"$port_lock_file"
  flock -w 1800 "$port_lock" || {
    echo "check-render: waited 30 minutes for $port_lock_file, which these hold:" >&2
    fuser -v "$port_lock_file" >&2 || true
    exit 1
  }
  site_serve "$sw/y" http://localhost:4321/site-me/ 'href="/site-me/about/"'
  # astro dev prints the address without the Pages base, so the recipe prints it whole.
  grep -qxF 'Open http://localhost:4321/site-me/' "$out/y-site-serve.log"
  # Both Markdown links and the social card must use the mount the preview advertises.
  for mount in /docs /custom/docs/ / docs; do
    sed -i.bak "s|^const BASE = .*|const BASE = \"$mount\";|" st-build/docs-site/astro.config.mjs
    path=${mount#/}
    path=/${path%/}
    preview=http://localhost:4321${path%/}/
    site_serve st-build "${preview}guide/" "href=\"${path%/}/decisions/\">decisions</a>" docs-serve
    grep -qxF "Open $preview" "$out/st-build-docs-serve.log"
    grep -qF "content=\"https://example-org.github.io${path%/}/og.png\"" "$out/st-build-docs-serve.log.html"
    mv st-build/docs-site/astro.config.mjs.bak st-build/docs-site/astro.config.mjs
  done
  site_serve "$sw/x" http://localhost:4321/ '<script type="module" src="main.mjs"></script>'
  # A busy port is an error, not a silent move to 4322.
  # Astro listens on ::1 and the plain recipe on 127.0.0.1, so hold both.
  python3 -c 'import socket, time
for family, host in ((socket.AF_INET, "127.0.0.1"), (socket.AF_INET6, "::1")):
    s = socket.socket(family)
    s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)  # TIME_WAIT from the curls above
    s.bind((host, 4321))
    s.listen()
    globals()[host] = s
print("holding", flush=True)
time.sleep(600)' >"$out/port-holder.log" 2>&1 {port_lock}>&- &
  holder=$!
  # The holder must own the port, or a server left from above passes the check for it.
  for _ in $(seq 50); do
    grep -q holding "$out/port-holder.log" && break
    kill -0 "$holder" 2>/dev/null || break
    sleep 0.2
  done
  grep -q holding "$out/port-holder.log" || {
    cat "$out/port-holder.log" >&2
    fuser -v -n tcp 4321 >&2 || true
    kill "$holder" 2>/dev/null || true
    exit 1
  }
  for r in x y; do
    # setsid and kill the group: timeout alone stops just and orphans the dev server.
    (cd "$sw/$r" && exec setsid timeout 180 just site-serve) >"$out/$r-site-busy.log" 2>&1 {port_lock}>&- &
    busy=$!
    rc=0
    wait "$busy" || rc=$?
    # 124 is timeout ending a server that started anyway, on another port.
    if [ "$rc" -eq 0 ] || [ "$rc" -eq 124 ]; then
      kill "$holder"
      # astro dev runs on as a background server; stop the one that moved ports.
      fuser -s -k -n tcp 4322 || true
      cat "$out/$r-site-busy.log" >&2
      echo "just site-serve in $r did not fail with port 4321 taken" >&2
      exit 1
    fi
    kill -- "-$busy" 2>/dev/null || true
  done
  kill "$holder"
  wait "$holder" 2>/dev/null || true
  exec {port_lock}>&-
fi
# The Pages deploy job's gate: it deploys only when Pages deploys from Actions, skips with a
# notice while Pages is off (404), and fails on any other error. Run against a stub gh.
# Every Pages deploy job runs it from a sparse checkout of .github/scripts.
n=0
for wf in */.github/workflows/{docs,site}.yml; do
  deploys=$(grep -c 'uses: actions/deploy-pages@' "$wf" || true)
  test "$(grep -cxF "        run: '\"\$GITHUB_WORKSPACE/.github/scripts/pages-gate.sh\"'" "$wf" || true)" = "$deploys"
  [ "$deploys" = 0 ] || sed -n '/^  deploy:$/,/^  [a-z]/p' "$wf" | has -qx '          sparse-checkout: .github/scripts'
  n=$((n + deploys))
done
test "$n" -ge 4
gate_sh=$out/fake-pages-gate
mkdir -p "$gate_sh"
cp x/.github/scripts/pages-gate.sh "$gate_sh/gate.sh"
cat >"$gate_sh/gh" <<'STUB'
#!/usr/bin/env bash
[ "$*" = 'api repos/o/r/pages --jq .build_type' ] || { echo "gh: unexpected call: $*" >&2; exit 2; }
case $PAGES in
  workflow | legacy) echo "$PAGES" ;;
  404) echo 'gh: Not Found (HTTP 404)' >&2 && exit 1 ;;
  *) echo 'gh: Server Error (HTTP 500)' >&2 && exit 1 ;;
esac
STUB
chmod +x "$gate_sh/gh"
pages_gate() {
  : >"$gate_sh/gho"
  (cd "$gate_sh" && env PAGES="$1" REPO=o/r PATH="$gate_sh:$PATH" GITHUB_OUTPUT="$gate_sh/gho" bash -e gate.sh >"$gate_sh/out" 2>&1)
}
pages_gate workflow
grep -qx 'run=true' "$gate_sh/gho"
pages_gate 404
grep -qx 'run=false' "$gate_sh/gho"
grep -qF '::notice::GitHub Pages is off' "$gate_sh/out"
pages_gate legacy
grep -qx 'run=false' "$gate_sh/gho"
# Any other error fails the job with gh's message, and sets no output.
(! pages_gate 500)
grep -qF 'HTTP 500' "$gate_sh/out"
test ! -s "$gate_sh/gho"
grep -qxF "      - if: steps.gate.outputs.run == 'true'" <<<"$(sed -n '/^  deploy:$/,/^  [a-z]/p' x/.github/workflows/site.yml)"
# dlx resolves wrangler without a lockfile, so it waits the same week as an install.
grep -qxF "          WRANGLER: pnpm --config.minimum-release-age=10080 dlx wrangler@$wrangler_pin" x/.github/workflows/site.yml
# The site's DEVELOPMENT.md section, with its own previews heading unless the web app's is there.
for r in x y d; do grep -qx '### Site' "$r/DEVELOPMENT.md"; done
grep -qx '### Pull request previews' x/DEVELOPMENT.md
test "$(grep -cx '### Pull request previews' d/DEVELOPMENT.md)" = 1
grep -qF 'cli-me-site-pr-<number>' x/DEVELOPMENT.md
sed -n '/^## Set up$/,/^## Check$/p' y/DEVELOPMENT.md | has -qx 'just site-sync'
sed -n '/^## Set up$/,/^## Check$/p' sp/DEVELOPMENT.md | has -qx 'just docs-sync docs-hashes'
sed -n '/^## Set up$/,/^## Check$/p' m/DEVELOPMENT.md | has -qx 'just docs-sync'
grep -q 'You need .*\[pnpm\]' y/DEVELOPMENT.md
(lacks -q '\[pnpm\]' x/DEVELOPMENT.md)
(lacks -qx '### Site' a/DEVELOPMENT.md)
# The root README is for users: deploy secrets and the page-weight budget are maintainer detail.
for r in d wk x y cfp; do
  (lacks -q -e CLOUDFLARE_API_TOKEN -e page-weight -e '^## Site' -e '^## Deploy' -e '^## Development' "$r/README.md")
  grep -qx '## Maintainer tasks' "$r/DEVELOPMENT.md"
  grep -qF CLOUDFLARE_API_TOKEN "$r/DEVELOPMENT.md"
  grep -qF page-weight "$r/DEVELOPMENT.md"
done
# The copier-update PR names the Astro lockfile refresh too.
# shellcheck disable=SC2016
grep -qF '\`just site-sync\`' y/.github/workflows/copier-update.yml
(lacks -q 'site-sync' x/.github/workflows/copier-update.yml)
grep -q '^  # shortcut: the sweep matches Workers by name alone' x/.github/scripts/preview-retire.sh
# A web app at the repo root builds in place.
test -f s/wrangler.jsonc
grep -q '^  production:' s/.github/workflows/ts.yml
sed -n '/^  production:$/,/^  [a-z]/p' s/.github/workflows/ts.yml | grep -xF '    needs: [check, e2e]' >/dev/null
test -f s/.github/workflows/preview-retire.yml
grep -qx '          path: dist' s/.github/workflows/ts.yml
(lacks -q 'working-directory' s/.github/workflows/preview-retire.yml)
# Hosting and the Worker script. d, s, x and y keep the defaults: no script, no custom
# domain, the site on Pages. wk is a web app with both; cfp a plain site on a Worker with
# both; cfa an Astro site on a Worker at its workers.dev address.
for f in wk/wrangler.jsonc cfp/wrangler.site.jsonc; do
  grep -qF '"binding": "ASSETS",' "$f"
  grep -qF '"run_worker_first": ["/api/*"]' "$f"
done
grep -qF '"main": "./worker/index.ts",' wk/wrangler.jsonc
grep -qF '"main": "./site/worker/index.mjs",' cfp/wrangler.site.jsonc
for f in d/web/wrangler.jsonc s/wrangler.jsonc x/wrangler.site.jsonc cfa/wrangler.site.jsonc; do
  (lacks -qE '"main"|"binding"|run_worker_first' "$f")
done
for f in index.ts index.test.ts tsconfig.json; do test -f "wk/worker/$f"; done
test ! -e s/worker
test ! -e d/web/worker
grep -qF '"typecheck": "tsc && tsc -p worker"' wk/package.json
jq -e '.devDependencies["@cloudflare/workers-types"]' wk/package.json >/dev/null
grep -qF '"typecheck": "tsc"' s/package.json
(lacks -q 'workers-types' s/package.json d/web/package.json)
# The site's script: `just site` runs its tests with node, which the build job sets up,
# and leaves it out of the files it builds.
test -f cfp/site/worker/index.mjs
# A plain site on a Worker ships _headers, which a meta tag cannot replace for
# frame-ancestors; Pages and Astro get none. Its policy is the page's plus frame-ancestors.
test -f cfp/site/_headers
grep -qF 'X-Content-Type-Options: nosniff' cfp/site/_headers
grep -qF 'Strict-Transport-Security:' cfp/site/_headers
meta_csp=$(sed -n 's/.*http-equiv="Content-Security-Policy" content="\([^"]*\)".*/\1/p' cfp/site/index.html)
grep -qxF "  Content-Security-Policy: $meta_csp; frame-ancestors 'none'" cfp/site/_headers
for r in x cfa; do test ! -e "$r/site/_headers"; done
# pnpm/action-setup fails when given a version beside a package.json that names one, so
# the deploy jobs of a site on a Worker read it from the TypeScript package's package.json
# (cfa) and take the pin without one (cfp).
for j in deploy preview; do
  sed -n "/^  $j:\$/,/^  [a-z-]*:\$/p" cfa/.github/workflows/site.yml | has -qx '          package_json_file: package.json'
  sed -n "/^  $j:\$/,/^  [a-z-]*:\$/p" cfp/.github/workflows/site.yml | has -qx "          version: \"$pnpm_pin\""
done
# public_data adds the CORS headers for /data/* at the site root.
grep -qxF '/data/*' cfp/site/_headers
grep -qxF '  Access-Control-Allow-Origin: *' cfp/site/_headers
grep -qxF '  Access-Control-Expose-Headers: Content-Range, ETag' cfp/site/_headers
test -f cfp/site/worker/index.test.mjs
test ! -e x/site/worker
test ! -e cfa/site/worker
grep -qx '    node --test site/worker/index.test.mjs' cfp/justfile
(lacks -q 'node --test' x/justfile cfa/justfile)
(cd "$sw/cfp" && just site >/dev/null 2>&1)
test -f "$sw/cfp/_site/index.html"
test ! -e "$sw/cfp/_site/worker"
sed -n '/^  build:$/,/^  deploy:$/p' cfp/.github/workflows/site.yml | has -q 'uses: actions/setup-node@'
(sed -n '/^  build:$/,/^  deploy:$/p' x/.github/workflows/site.yml | lacks -q 'uses: actions/setup-node@')
# A custom domain goes to production alone, as --domain: previews deploy the same config.
grep -qxF "        run: '\"\$GITHUB_WORKSPACE/.github/scripts/deploy-worker.sh\" Production \"\" --domain app.example.org'" wk/.github/workflows/ts.yml
(lacks -q 'Preview.*--domain' wk/.github/workflows/ts.yml cfp/.github/workflows/site.yml)
(lacks -q -- '--domain' d/.github/workflows/ts.yml s/.github/workflows/ts.yml cfa/.github/workflows/site.yml x/.github/workflows/site.yml)
# shellcheck disable=SC2016 # the backticks are Markdown
grep -qF 'Only `production`'"'"'s token also needs Zone > Workers Routes: Edit for the zone that holds `app.example.org`' wk/DEVELOPMENT.md
# shellcheck disable=SC2016 # the backticks are Markdown
grep -qF 'only `production`'"'"'s token also gets Zone > Workers Routes: Edit for the zone of `demo.example.org`' cfp/DEVELOPMENT.md
(lacks -q 'Workers Routes' d/DEVELOPMENT.md s/DEVELOPMENT.md cfa/DEVELOPMENT.md x/DEVELOPMENT.md)
# The site on a Worker: production deploys the build job's artifact with the site's
# config, in the production environment, and neither job touches Pages or serves under /<repo>/.
for r in cfp cfa; do
  wf=$r/.github/workflows/site.yml
  deploy_job=$(sed -n '/^  deploy:$/,/^  [a-z]/p' "$wf")
  grep -qx '      name: production' <<<"$deploy_job"
  grep -qx '      group: site-production' <<<"$deploy_job"
  grep -qxF "    if: github.event_name != 'pull_request' && github.ref == 'refs/heads/main'" <<<"$deploy_job"
  grep -qxF "          WRANGLER: pnpm --config.minimum-release-age=10080 dlx wrangler@$wrangler_pin" <<<"$deploy_job"
  (lacks -qE 'pages: write|id-token|deploy-pages|_redirects' "$wf")
  (lacks -qF 'repos/{owner}/{repo}/pages' "$r/justfile")
  # Every job on a runner has a timeout. notify calls a reusable workflow, which takes none.
  test "$(grep -c '^    timeout-minutes:' "$wf")" = "$(grep -c '^    runs-on:' "$wf")"
  test "$(grep -c '^    runs-on:' "$wf")" -ge 4
  test "$(grep -c 'uses: actions/checkout@' "$wf")" = "$(grep -c 'persist-credentials: false' "$wf")"
done
grep -qxF "        run: '\"\$GITHUB_WORKSPACE/.github/scripts/deploy-worker.sh\" Production \"\" --config wrangler.site.jsonc --domain demo.example.org'" cfp/.github/workflows/site.yml
grep -qxF "        run: '\"\$GITHUB_WORKSPACE/.github/scripts/deploy-worker.sh\" Production \"\" --config wrangler.site.jsonc'" cfa/.github/workflows/site.yml
grep -qF "printf '\\n/*\\n  X-Robots-Tag: noindex\\n' >> _site/_headers" cfp/.github/workflows/site.yml
# cfd: the site deploys to its Worker, and repo-settings turns Pages on for docs.yml alone.
grep -qx '      name: production' <<<"$(sed -n '/^  deploy:$/,/^  [a-z]/p' cfd/.github/workflows/site.yml)"
(lacks -q 'pages: write' cfd/.github/workflows/site.yml)
test "$(grep -c 'pages: write' cfd/.github/workflows/docs.yml)" = 1
test "$(grep -cF 'POST repos/{owner}/{repo}/pages' cfd/justfile)" = 1
grep -qF "so docs.yml's deploy job skips." cfd/justfile
(lacks -qF -e "site.yml's deploy job" -e "For the site's previews" cfd/justfile)
grep -qx '    main_only_env production' cfd/justfile
# The Pages site keeps its deploy and its /<repo>/ previews.
grep -qx '      name: github-pages' <<<"$(sed -n '/^  deploy:$/,/^  [a-z]/p' x/.github/workflows/site.yml)"
# Astro on a Worker: `site` is the Worker's address, with no Pages base.
grep -qx '  site: "https://cfa-me-site.example-org.workers.dev",' cfa/site/astro.config.mjs
(lacks -q 'base:' cfa/site/astro.config.mjs)
# shellcheck disable=SC2016 # the backticks are Markdown
grep -q 'deploys that build to the Cloudflare Worker `cf-me-site`' cfp/DEVELOPMENT.md
grep -q 'deploys that build to GitHub Pages' x/DEVELOPMENT.md
# site_url: asked of a site on a Worker, defaulting to the site Worker's address; a Pages
# site has none.
grep -qx 'site_url: https://cfa-me-site.example-org.workers.dev' cfa/.copier-answers.yml
(lacks -q 'site_url' x/.copier-answers.yml y/.copier-answers.yml)
# Other kinds get none of it.
test ! -e a/wrangler.jsonc
(lacks -q 'production' a/.github/workflows/ts.yml)
test ! -e a/.github/workflows/preview-retire.yml
(lacks -q 'preview' a/.github/workflows/ts.yml)
grep -q 'stages: \[pre-push\]' d/.pre-commit-config.yaml
grep -qx 'default_install_hook_types: \[pre-commit, commit-msg, pre-push\]' d/.pre-commit-config.yaml
# Commit messages and PR titles: one committed.toml, read by the commit-msg hook and

# Only a production deploy to a custom domain or a route suppresses the duplicate workers.dev origin.
uv run --no-project --with pyyaml python - "$out" <<'PYTEST'
from pathlib import Path
import subprocess, sys, tempfile, yaml
root = Path(sys.argv[1])
checked = set()
for path in root.glob('*/.github/workflows/*.yml'):
    if path.name not in {'ts.yml', 'site.yml'}:
        continue
    jobs = yaml.safe_load(path.read_text())['jobs']
    for job in jobs.values():
        if any(step.get('uses', '').startswith('actions/deploy-pages@') for step in job.get('steps', [])):
            assert not any('workers.dev/*' in step.get('run', '') for step in job.get('steps', [])), path
    for name in ('production', 'deploy'):
        steps = jobs.get(name, {}).get('steps', [])
        runs = '\n'.join(step.get('run', '') for step in steps)
        if 'deploy-worker.sh' not in runs:
            continue
        header_runs = [step['run'] for step in steps if 'https://:worker.:subdomain.workers.dev/*' in step.get('run', '')]
        assert bool(header_runs) == ('--domain ' in runs or '--route ' in runs), path
        for run in header_runs:
            with tempfile.TemporaryDirectory() as tmp:
                headers = Path(tmp, run.split(' >> ', 1)[1].strip())
                headers.parent.mkdir(parents=True)
                existing = "/*\n  Content-Security-Policy: default-src 'self'\n"
                headers.write_text(existing)
                subprocess.run(['bash', '-euc', run], cwd=tmp, check=True)
                assert headers.read_text() == existing + '\nhttps://:worker.:subdomain.workers.dev/*\n  X-Robots-Tag: noindex\n', path
            checked.add(path.name)
assert checked == {'ts.yml', 'site.yml'}, checked
PYTEST
# Docs-site link previews: the override, the card recipe, and a real build. m is a docs site
# alone; the card goes to docs/assets/og.png and its hash into og_image.
for r in m k h ds; do
  cmp "$repo/template/{% if docs_zensical %}docs-overrides{% endif %}/main.html" "$r/docs-overrides/main.html"
  grep -qx 'og_image = "assets/og.png"' "$r/zensical.toml"
  grep -qF '<h1>' "$r/docs/og-card.html"
  grep -qx '<html lang="en">' "$r/docs/og-card.html"
  # shellcheck disable=SC2016 # a literal "$PWD" in the recipe body
  grep -qF '"$PWD/docs/assets/og.png"' "$r/justfile"
  grep -qF 'zensical.toml' "$r/justfile"
  grep -qx 'generator = false' "$r/zensical.toml"
  grep -qx 'edit_uri = "edit/main/docs/"' "$r/zensical.toml"
  grep -qx 'repo = "fontawesome/brands/github"' "$r/zensical.toml"
  test "$(grep -c '^\[\[project.theme.palette\]\]$' "$r/zensical.toml")" = 3
done
# Only a package published to PyPI links there from the footer; k is one, m and h are not.
grep -qx 'link = "https://pypi.org/project/adopt-me/"' k/zensical.toml
grep -qx 'copyright = "Ada Lovelace · GPL-3.0-or-later"' k/zensical.toml
for r in m h ds; do (lacks -q 'pypi.org' "$r/zensical.toml"); done
grep -qF 'mutate-me' m/docs/og-card.html
# The address breaks at its dots, not at a hyphen inside a name.
grep -qF '>example&#8209;org<wbr>.github<wbr>.io/mutate&#8209;me</p>' m/docs/og-card.html
grep -qF '>pipe&#8209;me<wbr>.example&#8209;org<wbr>.workers<wbr>.dev</p>' d/docs/og-card.html
# A long name gets a smaller size, so it wraps to three lines at most.
grep -qxF '    font-size: 112px;' m/docs/og-card.html
grep -qxF '    font-size: 80px;' hush-plain/docs/og-card.html
# A Starlight docs site: the same card and recipe, with the tags in the built head.
for r in st sp nw; do
  grep -qF '<h1>' "$r/docs/og-card.html"
  # shellcheck disable=SC2016 # a literal "$PWD" in the recipe body
  grep -qF '"$PWD/docs-site/public/og.png"' "$r/justfile"
done
for t in 'og:title" content="star-me"' 'og:image" content="https://example-org.github.io/star-me/og.png"' 'og:image:alt" content="star-me"' 'og:image:width" content="1200"' 'twitter:card" content="summary_large_image"'; do
  grep -qF "$t" "$out/st-build/_docs/index.html"
done
# The recipe's stamp turns the card's URL into a cache-busting one.
sed -E -i.bak 's/og\.png(\?v=[0-9a-f]+)?"/og.png?v=deadbeef"/' "$out/st-build/docs-site/astro.config.mjs"
grep -qx 'const OG = "og.png?v=deadbeef";' "$out/st-build/docs-site/astro.config.mjs"
# The build is done, so its packages go: they hold hundreds of megabytes.
rm -rf "$out/st-build/docs-site/node_modules"
(lacks -rq 'og_image' a/)
for t in 'og:title" content="mutate-me"' 'og:image" content="https://example-org.github.io/mutate-me/assets/og.png' 'og:image:alt"' 'twitter:card" content="summary_large_image"'; do
  grep -qF "$t" "$sw/m/_docs/index.html"
done
# With a description set (k), the head carries it and the alt text; without one (m) neither prints None.
(lacks -q 'content="None"' "$sw/m/_docs/index.html")
grep -qF 'name="description" content="Mutates &quot;the&quot; tests &amp; more."' "$sw/k/_docs/index.html"
grep -qF 'og:description" content="Mutates &quot;the&quot; tests &amp; more."' "$sw/k/_docs/index.html"
grep -qF 'og:image:alt" content="adopt-me: Mutates &quot;the&quot; tests &amp; more."' "$sw/k/_docs/index.html"
# A site_url without its trailing slash still gives an absolute image URL and the bare home title.
cp -R "$sw/m" "$sw/m-noslash"
sed -i.bak 's#^site_url = "\(.*\)/"$#site_url = "\1"#' "$sw/m-noslash/zensical.toml"
grep -qx 'site_url = "https://example-org.github.io/mutate-me"' "$sw/m-noslash/zensical.toml"
uv run python - "$sw/m-noslash/docs/index.md" <<'PYTEST'
from pathlib import Path
import sys
page = Path(sys.argv[1])
page.write_text("""---
description: 'Page "<b>" tags & more'
---
""" + page.read_text())
PYTEST
(cd "$sw/m-noslash" && just docs >/dev/null 2>&1)
grep -qF 'og:image" content="https://example-org.github.io/mutate-me/assets/og.png' "$sw/m-noslash/_docs/index.html"
grep -qF 'og:title" content="mutate-me"' "$sw/m-noslash/_docs/index.html"
grep -qF '<title>mutate-me</title>' "$sw/m-noslash/_docs/index.html"

uv run python - "$sw/m-noslash/_docs/index.html" "$sw/k/_docs/index.html" <<'PYTEST'
from html.parser import HTMLParser
from pathlib import Path
import sys

class Descriptions(HTMLParser):
    def __init__(self, path):
        super().__init__(convert_charrefs=True)
        self.values = []
        self.feed(Path(path).read_text())

    def handle_starttag(self, tag, attrs):
        attrs = dict(attrs)
        if tag == 'meta' and attrs.get('name') == 'description':
            assert set(attrs) == {'name', 'content'}, attrs
            self.values.append(attrs['content'])

assert Descriptions(sys.argv[1]).values == ['Page "<b>" tags & more']
assert Descriptions(sys.argv[2]).values == ['Mutates "the" tests & more.']
PYTEST

# robots.txt: search and answer bots in, training crawlers out, at the root of each kind's
# static files. The docs sites name their sitemap; the pages and the web app have none.
# Only a surface at a host's root gets one: the web apps of d and nw, the Worker sites of cfp
# and cfd. Pages sites (d, x, y), docs sites (ds, zs, and nw and cfd beside a root surface) and
# an app under a path (wp) get one only with robots_txt, which st and zt answer.
for f in d/site/robots.txt x/site/robots.txt y/site/public/robots.txt ds/docs/robots.txt \
  zs/docs-site/public/robots.txt nw/docs-site/public/robots.txt cfd/docs/robots.txt wp/web/public/robots.txt; do
  test ! -e "$f"
done
for f in d/web/public/robots.txt nw/web/public/robots.txt cfp/site/robots.txt cfd/site/robots.txt \
  st/docs-site/public/robots.txt zt/docs/robots.txt; do
  grep -qx 'Content-Signal: search=yes, ai-input=yes, ai-train=no' "$f"
  grep -qx 'User-agent: GPTBot' "$f"
  grep -qx 'Disallow: /' "$f"
  grep -qx 'Allow: /' "$f"
done
grep -qx 'Sitemap: https://example-org.github.io/star-me/sitemap-index.xml' st/docs-site/public/robots.txt
grep -qx 'Sitemap: https://example-org.github.io/zt-me/sitemap.xml' zt/docs/robots.txt
for f in d/web/public/robots.txt cfp/site/robots.txt; do
  (lacks -q '^Sitemap:' "$f")
done
test -f zt/docs-site/pyproject.toml
test ! -e zt/docs-site/package.json
test ! -e st/docs/robots.txt
