# shellcheck shell=bash
# shellcheck disable=SC2154,SC2164 # check-render.sh sets out, repo, copier and set -e
# The renders, and the checks that must see a render before a later one changes it.
# Runs from the repo root, first. Renders a later check depends on stay beside it:
# n in stacks.sh, adr-check and sample-up in update.sh.

# a: every stack, other answers at their defaults, but for an author name with a
# leading space. module_name is not set,
# so its slug-derived default renders.
bg "${copier[@]}" --vcs-ref=HEAD \
  --data 'extras=[codspeed,profiling,cold_install]' --data project_name=render-me --data 'stacks=[python,ts,rust,go,docker]' \
  --data python_kind=research --data ts_kind=app \
  --data 'author_name= Ada Lovelace' \
  . "$out/a"

# b: public=false, so no SECURITY.md and a license that defaults to none, and a name, description and author name with punctuation that `slug`
# strips and `to_json` escapes. A nested web-service beside the root ts package,
# so the name also reaches the FastAPI title as a Python literal. The description's braces,
# `$` and `ï` test the escaping in the justfile and the Dockerfile labels.
# shellcheck disable=SC2016 # a literal $ in the description
bg "${copier[@]}" --vcs-ref=HEAD \
  --data 'project_name=Odd "Name" & Co!' \
  --data 'project_description=A "quoted" {{ one }}, naïve $USD' \
  --data 'author_name=Ada "X" Lovelace' \
  --data public=false --data level=community --data 'stacks=[python,ts,docker]' \
  --data python_kind=web-service --data python_dir=svc \
  . "$out/b"

# c: nested package paths at two depths to catch hardcoded
# up-paths. The rust crate and go module are the binary kind. Render a has the
# libraries. All publish flags on, so the release workflows could collide and
# docker.yml renders its push job. Codecov is on here and in d. The only
# one with the mutation extra, which the ts library (stryker) is the first to show.
bg "${copier[@]}" --vcs-ref=HEAD \
  --data 'extras=[codecov,codspeed,profiling,cold_install,mutation]' --data project_name=mono-me --data 'stacks=[python,ts,rust,go,docker]' \
  --data python_dir=api --data ts_dir=apps/web \
  --data rust_dir=crates/cli --data rust_kind=binary \
  --data go_dir=services/tool --data go_kind=binary \
  --data publish_to_pypi=true --data python_api=true --data publish_to_npm=true \
  --data level=minimal \
  --data publish_to_ghcr=true . "$out/c"

# The asset hook works from a nested Python package and can collect into two directories.
bg "${copier[@]}" --vcs-ref=HEAD \
  --data project_name=extra-assets --data 'stacks=[python]' --data python_kind=library \
  --data python_dir=api --data publish_to_pypi=true \
  --data 'python_release_asset_dirs=[export,metadata/generated]' . "$out/release-assets"

# d: nested data-pipeline with docker. Covers the nested paths in .gitignore, the
# workflow's artifact path and ATTRIBUTION.md. Also the only Apache-2.0 render, the
# only one with Renovate, and the only web-app: Preact, nested, so the e2e job's
# paths are audited with the rest. Its user_data answer is the one that adds terms.md.
# It also has the static site, so both kinds of preview share one retire workflow.
# The only render with the live extra: its tests and weekly workflow run from pipe.
d_args=(
  --data 'extras=[codecov,cold_install,platforms,live]' --data project_name=pipe-me --data 'stacks=[python,ts,docker]'
  --data python_kind=data-pipeline --data python_dir=pipe --data license=Apache-2.0
  --data ts_dir=web --data ts_kind=web-app --data web_framework=preact --data user_data=accounts
  --data dependency_bot=renovate
  --data site=plain
)
bg "${copier[@]}" --vcs-ref=HEAD \
  "${d_args[@]}" . "$out/d"
bg_wait
# Explicit badge answers cannot add public-policy documents to a private project.
for f in GOVERNANCE.md docs/roadmap.md docs/assurance-case.md; do
  test ! -e "$out/b/$f"
done
# A Dockerfile string has no \u escapes and expands $, so neither may reach a LABEL.
# shellcheck disable=SC1003,SC2016 # the line's literal \$ and trailing \
grep -qxF '      org.opencontainers.image.description="A \"quoted\" {{ one }}, naïve \$USD" \' "$out/b/svc/Dockerfile"
# shellcheck disable=SC2016 # literal ${...} in docker compose default value
grep -qF 'OTEL_RESOURCE_ATTRIBUTES: ${OTEL_RESOURCE_ATTRIBUTES:-project=odd-name--co,env=dev}' "$out/b/compose.yaml"

# Nested Python keeps its data exclusions alongside the root licence exclusion.
test "$(grep -cxF '        exclude: ^LICENSES/|^svc/(data|tests/fixtures)/' "$out/b/.pre-commit-config.yaml")" = 3

# The web-app starter files belong to the project: rendering d again over edited
# copies keeps them (_skip_if_exists), while a template-owned file is rewritten.
echo '// project edit' >>"$out/d/web/src/App.tsx"
echo '<!-- project edit -->' >>"$out/d/web/index.html"
echo '// project edit' >>"$out/d/web/vite.config.ts"
echo '<!-- project edit -->' >>"$out/d/web/docs/privacy.md"
echo '<!-- project edit -->' >>"$out/d/web/docs/accessibility-assessment.md"
echo '<!-- project edit -->' >>"$out/d/web/PRODUCT.md"
bg "${copier[@]}" --vcs-ref=HEAD \
  "${d_args[@]}" . "$out/d" >/dev/null
# The author's own cooldown exemptions render only for a project of his, under each bot. Every other render (github_user=example-org) has none.
for bot in dependabot renovate; do
  bg "${copier[@]}" --vcs-ref=HEAD --data github_user=simonvanlierde --data project_name=own-$bot \
    --data 'stacks=[python]' --data python_kind=data-pipeline --data license=Apache-2.0 \
    --data dependency_bot=$bot --data user_data=accounts . "$out/own-$bot"
done
bg_wait
grep -q 'project edit' "$out/d/web/src/App.tsx"
grep -q 'project edit' "$out/d/web/index.html"
grep -q 'project edit' "$out/d/web/docs/privacy.md"
grep -q 'project edit' "$out/d/web/docs/accessibility-assessment.md"
grep -q 'project edit' "$out/d/web/PRODUCT.md"
(lacks -q 'project edit' "$out/d/web/vite.config.ts")

# h: a go library named like the Example file. The unit test must not share its path
# with example_test.go, which a project_name of `example` would otherwise claim. The
# only community-level render without a published package, and the docs site without an
# API reference. Its description reaches the package comment.
h_args=(--data 'extras=[docs_site,cold_install]' --data project_name=example --data 'stacks=[go]' --data level=community
  --data 'project_description=An example library')
"${copier[@]}" --vcs-ref=HEAD "${h_args[@]}" . "$out/h"
# go.mod belongs to the project once written: `go mod tidy` rewrites it.
echo '// project edit' >>"$out/h/go.mod"
echo 'project edit' >>"$out/h/docs/index.md"
# The badge documents and the release signing keys are filled in by the project.
# Rendered first, then kept.
for f in GOVERNANCE.md docs/roadmap.md docs/assurance-case.md .github/allowed_signers; do
  test -f "$out/h/$f"
  echo 'project edit' >>"$out/h/$f"
done
bg "${copier[@]}" --vcs-ref=HEAD "${h_args[@]}" . "$out/h" >/dev/null

# m: every stack a library, nested, with both extras, and the docs site with an API reference: mutation.yml and property.yml get a
# job for each. a has libraries too but no extras, so it must render neither. Also the
# only BSD-3-Clause render, and the only npm-only publisher.
bg "${copier[@]}" --vcs-ref=HEAD \
  --data 'extras=[cold_install,docs_site,property,mutation,platforms]' --data project_name=mutate-me --data 'stacks=[python,ts,rust,go]' \
  --data python_kind=library --data ts_kind=library --data rust_kind=library --data go_kind=library \
  --data python_dir=py --data ts_dir=web --data rust_dir=crates/lib --data go_dir=svc \
  --data level=standard \
  --data license=BSD-3-Clause --data publish_to_npm=true \
  . "$out/m"
# x: a Python library that publishes without API docs or a python_api answer: no api job.
# x and r have the static site without a package.json. x, d and m run the tests on macOS and Windows.
# x-copy.log keeps its after-copy message for hooks.sh.
copy_x() {
  "${copier[@]}" "$@" 2>"$out/x-copy.log" || {
    cat "$out/x-copy.log" >&2
    return 1
  }
}
bg copy_x --vcs-ref=HEAD --data 'extras=[platforms,property,mutation]' --data project_name=cli-me --data 'stacks=[python]' \
  --data python_kind=library --data publish_to_pypi=true --data site=plain \
  --data level=minimal . "$out/x"
# w: a Python app, the one render no citation file is for.
bg "${copier[@]}" --vcs-ref=HEAD --data project_name=app-me --data 'stacks=[python]' --data python_kind=app --data docs_deploy=true . "$out/w"
bg "${copier[@]}" --vcs-ref=HEAD --data project_name=minimal-extras --data level=minimal . "$out/minimal-extras"
# ds: a command-line-only Python library with the docs site: no API reference.
bg "${copier[@]}" --vcs-ref=HEAD --data 'extras=[docs_site,cold_install]' --data project_name=docs-me --data 'stacks=[python]' \
  --data python_api=false . "$out/ds"
# rp: a Python repo with Zensical docs that keeps its own root package.json for browser
# tests, rendered into the existing repo. ci.sh and site.sh check it. rn: the same with npm.
mkdir -p "$out/rp" "$out/rn"
printf '%s\n' '{"private": true, "devDependencies": {"playwright": "1.64.1"}}' >"$out/rn/package.json"
jq -c --arg v "pnpm@$(pin pnpm_version)" '.packageManager = $v' "$out/rn/package.json" >"$out/rp/package.json"
bg "${copier[@]}" --vcs-ref=HEAD --data 'extras=[docs_site]' --data project_name=root-pkg --data 'stacks=[python]' \
  . "$out/rp"
bg "${copier[@]}" --vcs-ref=HEAD --data 'extras=[docs_site]' --data project_name=root-npm --data 'stacks=[python]' \
  . "$out/rn"
# Build-only docs can feed a repo's own publisher or coexist with a template site on Pages.
bg "${copier[@]}" --vcs-ref=HEAD --data 'extras=[docs_site]' --data project_name=docs-check --data 'stacks=[python]' \
  --data docs_deploy=false . "$out/docs-check"
bg "${copier[@]}" --vcs-ref=HEAD --data 'extras=[docs_site]' --data project_name=site-and-docs --data 'stacks=[rust]' \
  --data docs_deploy=false --data site=plain . "$out/site-and-docs"
# st: Starlight is the default docs engine for a Rust repo, built from its decision records too:
# decision_records passed with --data must not read as an update.
# sp: a Python library that picks it has no API reference. zt: a TypeScript repo picks Zensical,
# and zs, its twin, keeps the default: Starlight beside a package at the root. st and zt answer
# robots_txt=true, without which a docs site under /<repo>/ gets no robots.txt. zs has the
# Starlight render's description.
bg "${copier[@]}" --vcs-ref=HEAD --data 'extras=[docs_site,cold_install]' --data project_name=star-me --data 'stacks=[rust]' \
  --data decision_records=true --data robots_txt=true . "$out/st"
bg "${copier[@]}" --vcs-ref=HEAD --data 'extras=[docs_site,cold_install]' --data project_name=sp-me --data 'stacks=[python]' \
  --data docs_engine=starlight . "$out/sp"
bg "${copier[@]}" --vcs-ref=HEAD --data 'extras=[docs_site,cold_install]' --data project_name=zt-me --data 'stacks=[ts]' \
  --data docs_engine=zensical --data robots_txt=true . "$out/zt"
bg "${copier[@]}" --vcs-ref=HEAD --data 'extras=[docs_site,cold_install]' --data project_name=zs-me --data 'stacks=[ts]' \
  --data 'project_description=A Starlight site' . "$out/zs"
# cr: a Compose-only repo with Starlight docs and Renovate, so only its docs give it
# advisories.yml. At the community level, its assurance case names that scan.
bg "${copier[@]}" --vcs-ref=HEAD --data 'extras=[docs_site]' --data project_name=cr-me --data 'stacks=[docker]' \
  --data docs_engine=starlight --data dependency_bot=renovate --data level=community . "$out/cr"
# r and t: a Rust and a TypeScript library alone, so each gets the citation files with
# only its own manifest beside them, and t's hooks run through pnpm. Both have the
# static site: r the plain one, t the Astro one beside a package at the root.
r_args=(--data project_name=crate-me --data 'stacks=[rust]' --data site=plain)
bg "${copier[@]}" --vcs-ref=HEAD "${r_args[@]}" . "$out/r"
# publish_to_crates: a binary at the root (cb) and a library in a subdirectory (cl). cb is
# the community-level render with a published package, cl the citable one whose author
# has a single name.
bg "${copier[@]}" --vcs-ref=HEAD --data project_name=crates-bin --data 'stacks=[rust]' --data rust_kind=binary \
  --data project_description='A binary crate' --data license=MIT --data publish_to_crates=true \
  --data level=community . "$out/cb"
bg "${copier[@]}" --vcs-ref=HEAD --data project_name=crates-lib --data 'stacks=[rust]' --data rust_kind=library \
  --data rust_dir=crates/lib --data project_description='A library crate' --data license=MIT --data publish_to_crates=true \
  --data author_name=Lovelace . "$out/cl"
# cn: crates.io beside npm. rust-release.yml makes the GitHub release; ts-release.yml makes none.
bg "${copier[@]}" --vcs-ref=HEAD --data project_name=crates.npm --data 'stacks=[ts,rust]' --data ts_kind=library --data rust_kind=library \
  --data publish_to_npm=true --data project_description='A library on npm and crates.io' --data license=MIT --data publish_to_crates=true . "$out/cn"
bg_wait
for f in GOVERNANCE.md docs/roadmap.md docs/assurance-case.md .github/allowed_signers; do
  grep -q 'project edit' "$out/h/$f"
done
grep -q 'project edit' "$out/h/go.mod"
grep -q 'project edit' "$out/h/docs/index.md"
# The practice level still supplies the initial selection when extras is omitted.
# w publishes nothing, so it keeps the answer and renders no workflow; cb publishes and has both.
grep -qx -- '- cold_install' "$out/w/.copier-answers.yml"
test ! -e "$out/w/.github/workflows/cold-install.yml"
test -f "$out/cb/.github/workflows/cold-install.yml"
grep -qx 'extras: \[\]' "$out/minimal-extras/.copier-answers.yml"
test ! -e "$out/minimal-extras/.github/workflows/cold-install.yml"
# Rendered again over edited starter pages, which stay the project's.
echo '<!-- project edit -->' >>"$out/r/site/index.html"
echo '/* project edit */' >>"$out/r/site/style.css"
echo '// project edit' >>"$out/r/site/main.mjs"
echo '<!-- project edit -->' >>"$out/r/docs/og-card.html"
bg "${copier[@]}" --vcs-ref=HEAD "${r_args[@]}" . "$out/r" >/dev/null
bg "${copier[@]}" --vcs-ref=HEAD \
  --data project_name=lib-me --data 'stacks=[ts]' --data publish_to_npm=true --data site=astro . "$out/t"
# y: the Astro site in a project without the TypeScript stack. Rendered again over edited
# copies: the starter pages stay the project's, package.json is rewritten.
y_args=(--data project_name=site-me --data 'stacks=[python]' --data python_kind=app --data site=astro)
bg "${copier[@]}" --vcs-ref=HEAD "${y_args[@]}" . "$out/y"
bg_wait
for f in src/layouts/Base.astro src/pages/index.astro src/pages/about.md; do
  echo '<!-- project edit -->' >>"$out/y/site/$f"
done
echo '// project edit' >>"$out/y/site/astro.config.mjs"
echo 'project edit' >>"$out/y/site/package.json"
bg "${copier[@]}" --vcs-ref=HEAD "${y_args[@]}" . "$out/y" >/dev/null
# hush-plain and hush-astro: a site in a private repo, with a name long enough to wrap on the
# social card and a description that needs escaping in HTML.
for s in plain astro; do
  bg "${copier[@]}" --vcs-ref=HEAD --data project_name=my-long-research-pipeline-name --data 'stacks=[python]' \
    --data 'project_description=Tidies "<b>" tags & more' \
    --data public=false --data site=$s . "$out/hush-$s" >/dev/null
done
# k: adopting the template in an existing flat Python package under the GPL. The repo's
# own README, citation file and package stay; no src/ stub or sample test lands.
mkdir -p "$out/k/adopt_me"
echo '# project readme' >"$out/k/README.md"
echo '# project citation' >"$out/k/CITATION.cff"
echo 'VALUE = 1' >"$out/k/adopt_me/__init__.py"
bg "${copier[@]}" --vcs-ref=HEAD \
  --data 'extras=[codspeed,cold_install,docs_site,mutation]' --data project_name=adopt-me --data customise=true --data python_layout=flat \
  --data 'project_description=Mutates "the" tests & more.' --data license=GPL-3.0-or-later \
  --data publish_to_pypi=true . "$out/k"
bg_wait
grep -qx '# project readme' "$out/k/README.md"
grep -qx '# project citation' "$out/k/CITATION.cff"
grep -qx 'VALUE = 1' "$out/k/adopt_me/__init__.py"
test ! -e "$out/k/src"
# The benchmarks run for a pull request that touches the root package.
grep -qx '      - "adopt_me/\*\*"' "$out/k/.github/workflows/benchmarks.yml"
test ! -e "$out/k/tests/test_add.py"
(lacks -q 'import add' "$out/k/tests/test_benchmarks.py")
# The benchmarks are the project's once written: rendering k again keeps its own.
echo '# project edit' >>"$out/k/tests/test_benchmarks.py"
"${copier[@]}" --vcs-ref=HEAD \
  --data 'extras=[codspeed,cold_install,docs_site,mutation]' --data project_name=adopt-me --data customise=true --data python_layout=flat \
  --data license=GPL-3.0-or-later \
  --data publish_to_pypi=true . "$out/k" >/dev/null 2>&1
grep -qx '# project edit' "$out/k/tests/test_benchmarks.py"
grep -qx 'module-root = ""' "$out/k/pyproject.toml"
grep -qx 'source = \["adopt_me"\]' "$out/k/pyproject.toml"
grep -q 'GNU GENERAL PUBLIC LICENSE' "$out/k/LICENSE"
grep -qx 'license = "GPL-3.0-or-later"' "$out/k/pyproject.toml"
grep -q '"license": "https://spdx.org/licenses/GPL-3.0-or-later"' "$out/k/codemeta.json"
# The REUSE.toml year is stored, so an update does not move it to the current year.
grep -qE "^copyright_year: .?[0-9]{4}" "$out/k/.copier-answers.yml"
grep -q 'Programming Language :: Python :: 3' "$out/k/pyproject.toml"
grep -qx 'keywords = \[\] # citesync compares this list to keywords in CITATION.cff' "$out/k/pyproject.toml"
grep -q 'Changelog = "https://github.com/[^/]*/adopt-me/blob/main/CHANGELOG.md"' "$out/k/pyproject.toml"
(lacks -q 'Private :: Do Not Upload' "$out/k/pyproject.toml")
# A warn-level ty rule must not fail the check, and the hooks must not rewrite data/.
grep -qx 'error-on-warning = false' "$out/k/pyproject.toml"
# Per hook, never top-level: the secret scan and the large-file check still cover them.
test "$(grep -cxF '        exclude: ^LICENSES/|^(data|tests/fixtures)/' "$out/k/.pre-commit-config.yaml")" = 3
test "$(grep -cx ' *exclude: \^(data|tests/fixtures)/' "$out/k/.pre-commit-config.yaml")" = 1
(lacks -qx 'exclude: \^(data|tests/fixtures)/' "$out/k/.pre-commit-config.yaml")
grep -qx 'source_paths = \["adopt_me"\]' "$out/k/pyproject.toml"
grep -q 'check --search \. --format github adopt_me' "$out/k/.github/workflows/python.yml"
# yamlfmt rewrites a trailing `run: |` block to `|-`, so render it that way.
grep -qx '        run: |-' "$out/k/.github/workflows/copier-update.yml"

# copier matches _skip_if_exists like .gitignore lines, so an entry without a leading /
# also skips the same name in any directory, such as data/README.md.
(! sed -n '/^_skip_if_exists:/,/^$/p' copier.yml | grep '^  - ' | grep -v '^  - "\{0,1\}/')

# e: released scaffolds render from a tag. The tag lives in a private clone with no
# other tags, so no other run's tag wins `git describe` and no `git fetch` prunes it.
# e renders committed HEAD only: copier adds uncommitted edits only for --vcs-ref=HEAD.
# Also the only AGPL-3.0-or-later render.
tag_src=$out/.tag-src
git clone -q --local --no-tags --no-checkout "$repo" "$tag_src"
git -C "$tag_src" tag check-render
bg "${copier[@]}" --vcs-ref=check-render \
  --data project_name=tag-me --data 'stacks=[python]' --data license=AGPL-3.0-or-later "$tag_src" "$out/e"

# compose: a deploy repo that only composes upstream images. `stacks=[docker]` without
# python builds no image: no Dockerfile, no image workflow, and `just check` validates
# the Compose file and shell scripts instead.
# Its author has a GitHub noreply address, which gets no mail.
bg "${copier[@]}" --vcs-ref=HEAD \
  --data project_name=compose-me --data 'stacks=[docker]' \
  --data author_email=1+ada@users.noreply.github.com . "$out/compose"
c=$out/compose
# compose-site is the community-level render with no advisory scan.
"${copier[@]}" --vcs-ref=HEAD --data project_name=compose-site --data 'stacks=[docker]' \
  --data site=plain --data level=community . "$out/compose-site" 2>"$out/compose-site.log" || {
  cat "$out/compose-site.log" >&2
  exit 1
}
# The closing message names no lockfiles and no package version: this repo has neither.
grep -qx ' *Then commit\.' "$out/compose-site.log"
(lacks -e 'lockfiles' -e 'package manifest' "$out/compose-site.log")
test -f "$out/compose-site/.github/scripts/preview-retire.sh"
# An Astro site has a lockfile to audit even when no stack does.
bg "${copier[@]}" --vcs-ref=HEAD --data project_name=compose-astro --data 'stacks=[docker]' \
  --data site=astro . "$out/compose-astro" >/dev/null
bg_wait
rm -rf "$tag_src"
# A fresh render passes its own git hooks.
git -C "$c" init -q
git -C "$c" add -A
(cd "$c" && uvx -q "prek${PREK_VERSION:+@$PREK_VERSION}" run --all-files >"$out/compose-hooks.log" 2>&1) ||
  {
    cat "$out/compose-hooks.log" >&2
    exit 1
  }
# CI has no .env: the check reads the example values.
grep -qF 'docker compose --env-file .env.example config -q' "$c/just/docker.just"
# README.md is the project's after the first render, so CONTRIBUTING links no anchor in it.
(lacks -q 'README.md#' "$c/.github/CONTRIBUTING.md")
# Compose files that `include:` pulls in from a subdirectory get updates too.
grep -qxF '    directories: [/, /*]' "$c/.github/dependabot.yml"
# The noreply address is never offered as a contact.
(lacks -q 'noreply' "$c/.github/SECURITY.md" "$c/.github/CODE_OF_CONDUCT.md")
grep -q 'Report abuse' "$c/.github/CODE_OF_CONDUCT.md"
# No other stack's text: ignore sections, recipe prefixes and imports, tool remarks,
# lockfile steps, SKIP entries, and docs the render does not have.
(lacks -qE '^# (Python|Node|Rust)$' "$c/.gitignore")
(lacks -qE 'py-|python\.just|ts\.just' "$c/justfile")
(lacks -qE 'uv (tool|run)|pnpm|Python projects' "$c/.pre-commit-config.yaml" "$c/.yamlfmt" "$c/.yamllint.yml")
(lacks -qE 'uv lock|pnpm|go-sync' "$c/.github/workflows/copier-update.yml")
(lacks -qE 'ruff|biome|cargo|golangci' "$c/.github/workflows/checks.yml")
grep -qx '          SKIP: betterleaks,zizmor' "$c/.github/workflows/checks.yml"
(lacks -q 'NumPy' "$c/_typos.toml")
(lacks -q 'Renovate' "$c/justfile")
(lacks -q 'release the project' "$c/AGENTS.md")
# Compose-only defaults to decision records: AGENTS.md points at a folder with a first record.
grep -qF 'docs/decisions/README.md' "$c/AGENTS.md"
grep -qF '0001-start-from-project-templates.md' "$c/docs/decisions/README.md"
grep -q 'Compose-only: no image of its own' "$c/docs/decisions/0001-start-from-project-templates.md"
(lacks -q 'the dependencies' "$c/.github/CONTRIBUTING.md")
(lacks -qE 'the version you|label: Version$' "$c/.github/SECURITY.md" "$c/.github/CONTRIBUTING.md" "$c/.github/ISSUE_TEMPLATE/bug.yml")
test -f "$out/compose/compose.yaml"
test -f "$out/compose/.env.example"
no_image "$out/compose"
# The Compose-only answers file records no image settings.
(lacks -q '^app_port:' "$c/.copier-answers.yml")
grep -qF 'actions/workflows/compose.yml/badge.svg' "$c/README.md"
# The wording that replaced other stacks' text.
grep -q 'release or commit' "$c/.github/SECURITY.md"
grep -q 'label: Release or commit' "$c/.github/ISSUE_TEMPLATE/bug.yml"
grep -q 'DEVELOPMENT.md says how to install prek' "$c/.pre-commit-config.yaml"
grep -q 'image: .*@sha256:' "$out/compose/compose.yaml"
grep -q '127.0.0.1:' "$out/compose/compose.yaml"
# Every port binds to loopback: a bare "8080:80" reaches the LAN past the host firewall.
(lacks -qE '^ +- +["'\'']?([0-9]+:|0\.0\.0\.0)' "$out/compose/compose.yaml")
grep -q 'healthcheck:' "$out/compose/compose.yaml"
grep -q '@just docker-check' "$out/compose/justfile"
(lacks -q 'hadolint' "$out/compose/.pre-commit-config.yaml")
grep -q "package-ecosystem: docker-compose" "$out/compose/.github/dependabot.yml"
grep -q '"context": "compose"' "$out/compose/.github/rulesets/main-checks.json"
# Files that must stay out of the shell lint: a docs page with a shebang in a code block,
# a zsh script and a fish script. just check runs where Docker is available.
mkdir -p "$out/compose/scripts"
# shellcheck disable=SC2016 # literal $1 in the sample scripts
printf '# Ops\n\n```sh\n#!/bin/bash\nfoo=$1\n```\n' >"$out/compose/docs/ops.md"
# shellcheck disable=SC2016 # literal $1
printf '#!/usr/bin/env zsh\nprint $1\n' >"$out/compose/scripts/z"
# shellcheck disable=SC2016 # literal $argv
printf '#!/usr/bin/env fish\necho $argv\n' >"$out/compose/scripts/f"
printf '#!/usr/bin/env bash\nset -euo pipefail\nif true; then\n  echo ok\nfi\n' >"$out/compose/scripts/ok"
printf '# shellcheck shell=bash\necho no shebang, still a .sh\n' >"$out/compose/scripts/plain.sh"
# CI has just and Docker, so there a missing one fails the run instead of skipping this.
if [ -n "${CI:-}" ] || { command -v just >/dev/null && docker info >/dev/null 2>&1; }; then
  # A required variable, set only in .env.example: the check passes without a .env.
  # shellcheck disable=SC2016 # literal ${...} for Compose
  awk '/^    restart: unless-stopped$/ { print "    environment:"; print "      EXAMPLE_VAR: ${EXAMPLE_VAR:?}" } { print }' \
    "$out/compose/compose.yaml" >"$out/compose.yaml.tmp"
  mv "$out/compose.yaml.tmp" "$out/compose/compose.yaml"
  # shellcheck disable=SC2016 # the same literal
  grep -qF 'EXAMPLE_VAR: ${EXAMPLE_VAR:?}' "$out/compose/compose.yaml"
  # A repo's own local-check runs at the end of just check.
  printf 'local-check:\n    echo local-check-ran\n' >"$out/compose/just/local.just"
  # A vendored script in another style is left alone by the lint and by fmt.
  printf '#!/bin/bash\nif true;then\necho a\nfi\n' >"$out/compose/scripts/vendored.sh"
  echo 'scripts/vendored.sh linguist-vendored' >"$out/compose/.gitattributes"
  git -C "$out/compose" add -A
  (cd "$out/compose" && just check) >"$out/compose-check.log"
  grep -qx 'local-check-ran' "$out/compose-check.log"
  grep -qx 'if true;then' "$out/compose/scripts/vendored.sh"
  # A badly formatted bash script must still fail it.
  printf '#!/bin/bash\nif true;then\necho a\nfi\n' >"$out/compose/scripts/bad"
  git -C "$out/compose" add -A
  ( ! (cd "$out/compose" && just check) >/dev/null 2>&1)
  # `just fmt` rewrites it to the 2-space style, and the check then passes.
  (cd "$out/compose" && just docker-fmt && just check)
  grep -qx 'if true;then' "$out/compose/scripts/vendored.sh"
  # With a site the render ships .github/scripts/preview-retire.sh, whose case arms are
  # not indented: docker-check must pass on the template's own scripts.
  git -C "$out/compose-site" init -q
  git -C "$out/compose-site" add -A
  (cd "$out/compose-site" && just docker-check)
  # A project whose file is compose.yml needs no symlink: Compose finds it itself.
  git -C "$out/compose-site" mv compose.yaml compose.yml
  (cd "$out/compose-site" && just docker-check)
else
  echo "check-render: skipped the Compose .env checks (needs just and a running Docker)" >&2
fi
# down removes the containers of an overlay dropped from COMPOSE_FILE; docker-check keeps Compose's own file lookup.
grep -qxF '    docker compose down --remove-orphans' "$out/compose/just/docker.just"
(lacks -qE 'compose .*-f ' "$out/compose/just/docker.just")
# docker-check passes -i 2 itself; .editorconfig gives editors the same indent for *.sh.
grep -zqF $'[*.sh]\nindent_size = 2\n' "$out/compose/.editorconfig"
# compose.yaml and .env.example are the project's after the first render.
echo '# project edit' >>"$out/compose/.env.example"
echo '# project edit' >>"$out/compose/compose.yaml"
"${copier[@]}" --vcs-ref=HEAD --data project_name=compose-me --data 'stacks=[docker]' \
  --data author_email=1+ada@users.noreply.github.com . "$out/compose" >/dev/null 2>&1
grep -q 'project edit' "$out/compose/.env.example"
grep -q 'project edit' "$out/compose/compose.yaml"

# compose2: Renovate reads the Compose file.
"${copier[@]}" --vcs-ref=HEAD --data 'extras=[cold_install]' --data project_name=compose-two --data 'stacks=[docker]' \
  --data dependency_bot=renovate --data public=false . "$out/compose2"
grep -qF "'docker-compose': { enabled: true }" "$out/compose2/renovate.json5"

# pw: a web app with a Python package on PyPI. python-release.yml takes over from
# release.yml, so it refuses a tag that differs from web/package.json.
"${copier[@]}" --vcs-ref=HEAD --data project_name=pypi-web --data 'stacks=[python,ts]' \
  --data python_kind=library --data publish_to_pypi=true --data ts_kind=web-app --data ts_dir=web \
  --data user_data=nothing . "$out/pw" >/dev/null 2>&1
test ! -e "$out/pw/.github/workflows/release.yml"
grep -qF 'name: refuse a tag that differs from package.json' "$out/pw/.github/workflows/python-release.yml"
# shellcheck disable=SC2016 # the workflow's literal $app
grep -qF 'web/package.json is at $app, not' "$out/pw/.github/workflows/python-release.yml"

# rsren: Rust with Renovate. Cargo has no release-age cutoff, so its relock gets its own
# branch that waits for review, and the uv and pnpm relocks still merge themselves. Also
# the Rust render without a license, and CodSpeed for Rust alone.
"${copier[@]}" --vcs-ref=HEAD --data project_name=rs-renovate --data 'stacks=[rust]' \
  --data dependency_bot=renovate --data license=none --data 'extras=[codspeed]' . "$out/rsren" >/dev/null 2>&1
uv run --no-project --with json5 python - "$out/rsren/renovate.json5" "$out/d/renovate.json5" <<'PY'
import json5, sys
rust, other = (json5.load(open(p)) for p in sys.argv[1:])
assert rust["lockFileMaintenance"]["automerge"] is True
cargo = [r for r in rust["packageRules"] if r.get("matchUpdateTypes") == ["lockFileMaintenance"]]
assert cargo == [{"matchManagers": ["cargo"], "matchUpdateTypes": ["lockFileMaintenance"],
                  "groupName": "cargo lock file maintenance", "automerge": False}], cargo
assert not [r for r in other["packageRules"] if "lockFileMaintenance" in r.get("matchUpdateTypes", [])]
PY
bg_wait

# docker without python, or docker_image=false, is a Compose-only repo too. With no
# image the flat layout is allowed.
bg "${copier[@]}" --vcs-ref=HEAD --data project_name=ts-compose --data 'stacks=[ts,docker]' \
  --data ts_kind=app . "$out/ts-compose"
bg "${copier[@]}" --vcs-ref=HEAD --data project_name=py-no-img --data 'stacks=[python,docker]' \
  --data docker_image=false --data python_layout=flat . "$out/py-no-img"
bg_wait
no_image "$out/ts-compose"
no_image "$out/py-no-img"
# The image side of each Compose-only conditional: a and c build images, d uses Renovate.
for r in a c; do
  (lacks -q 'docker-compose' "$out/$r/.github/dependabot.yml")
  test ! -e "$out/$r/.env.example"
  test ! -e "$out/$r/.github/workflows/compose.yml"
  grep -qF 'actions/workflows/docker.yml/badge.svg' "$out/$r/README.md"
done
[ "$(find "$out/c" -name 'Dockerfile*' -not -path '*/.git/*' | wc -l)" -eq 1 ]
grep -qF "'docker-compose': { enabled: false }" "$out/d/renovate.json5"
grep -q 'the dependencies' "$out/a/.github/CONTRIBUTING.md"
# CONTRIBUTING describes the two lines pull_request_template.md asks for.
grep -q 'Tested:' "$out/a/.github/CONTRIBUTING.md"
grep -q 'Not checked:' "$out/a/.github/CONTRIBUTING.md"
# The citesync hook's Python dependencies are exact pins.
grep -q 'additional_dependencies: \[packaging==' "$out/a/.pre-commit-config.yaml"

test -f "$out/py-no-img/pyproject.toml"
grep -q '^  example:' "$out/py-no-img/compose.yaml"
(lacks -q '^  app:' "$out/py-no-img/compose.yaml")

# Without the settings file, --defaults must stop at the blank identity answers.
if COPIER_SETTINGS_PATH=$out/no-settings.yml "${copier[@]}" --vcs-ref=HEAD \
  --data project_name=anon-me . "$out/f" >"$out/f.log" 2>&1; then
  echo "rendered without an author: copier.yml has a personal default again" >&2
  exit 1
fi
grep -q 'Give the GitHub user or org' "$out/f.log"

# A binary never uses the Go package name, so a digit-leading project name is fine.
# Its gitignored build output drops the module path's /v2.
bg "${copier[@]}" --vcs-ref=HEAD --data project_name=1tool --data 'stacks=[go]' \
  --data go_kind=binary --data go_module=github.com/example-org/1tool/v2 \
  --data license=none --data level=community . "$out/i"
# agl: every stack under the AGPL, the only render whose license checks take the GPL family.
bg "${copier[@]}" --vcs-ref=HEAD --data project_name=agl-me --data 'stacks=[python,ts,rust,go]' \
  --data license=AGPL-3.0-or-later . "$out/agl" >/dev/null
# gpl: a TypeScript stack under the GPL, whose check refuses the AGPL (agl accepts it).
bg "${copier[@]}" --vcs-ref=HEAD --data project_name=gpl-me --data 'stacks=[python,ts]' \
  --data license=GPL-3.0-or-later . "$out/gpl" >/dev/null
# j: a private web app, so its legal pages must not link a repo visitors can't open, not
# even the license it names. React under a path of a custom domain.
bg "${copier[@]}" --vcs-ref=HEAD --data project_name=private-web --data 'stacks=[ts]' \
  --data ts_kind=web-app --data user_data=browser --data public=false --data license=MIT \
  --data site_url=https://example.org/private-web/ . "$out/j"
# s: a name ending in `.`, which the slug drops: `app-.example-org.workers.dev` is no hostname.
bg "${copier[@]}" --vcs-ref=HEAD --data project_name=app. --data 'stacks=[ts]' \
  --data ts_kind=web-app --data user_data=browser . "$out/s"
# wk: a web app at the root with the Worker script and a custom domain, and public data.
bg "${copier[@]}" --vcs-ref=HEAD --data project_name=edge-me --data 'stacks=[ts]' \
  --data ts_kind=web-app --data user_data=nothing --data worker=true \
  --data site_url=https://app.example.org/ --data public_data=true . "$out/wk"
# cfp and cfa: the site on a Worker instead of Pages. cfp is the plain one with the Worker
# script and a custom domain; cfa the Astro one at its default workers.dev address, beside
# a TypeScript package whose package.json pins pnpm for the deploy.
bg "${copier[@]}" --vcs-ref=HEAD --data project_name=cf-me --data 'stacks=[python]' \
  --data site=plain --data site_host=cloudflare --data worker=true \
  --data site_url=https://demo.example.org --data public_data=true . "$out/cfp"
bg "${copier[@]}" --vcs-ref=HEAD --data project_name=cfa-me --data 'stacks=[python,ts]' \
  --data site=astro --data site_host=cloudflare . "$out/cfa"
# dp: a data-pipeline at the root, whose python.yml ends on the revisions job's `run:` block.
bg "${copier[@]}" --vcs-ref=HEAD --data project_name=dp-me --data 'stacks=[python]' \
  --data python_kind=data-pipeline . "$out/dp"
# dpd: a data-pipeline two folders deep, so the data release reaches codemeta.json two levels up.
bg "${copier[@]}" --vcs-ref=HEAD --data project_name=dpd-me --data 'stacks=[python]' \
  --data python_kind=data-pipeline --data python_dir=apps/pipe . "$out/dpd"
# dpn: a data-pipeline with no license renders no codemeta.json, so it gets no data release.
bg "${copier[@]}" --vcs-ref=HEAD --data project_name=dpn-me --data 'stacks=[python]' \
  --data python_kind=data-pipeline --data license=none . "$out/dpn"
# zn: a docs site with no license and an author name with HTML characters; the theme prints the
# footer copyright as raw HTML, so the name is escaped and no " · none" follows it.
bg "${copier[@]}" --vcs-ref=HEAD --data 'extras=[docs_site]' --data project_name=zn-me --data 'stacks=[python]' \
  --data license=none --data 'author_name=Ada <b> & Co' . "$out/zn"
# nw: a nested web app beside the docs site, the allowed twin of the root-web-app refusal,
# with the Worker script.
bg "${copier[@]}" --vcs-ref=HEAD --data 'extras=[docs_site,cold_install]' --data project_name=nw-me --data 'stacks=[ts]' \
  --data ts_kind=web-app --data ts_dir=web --data web_framework=preact --data user_data=nothing \
  --data worker=true . "$out/nw"
# cfd: a site on a Worker leaves GitHub Pages to the docs site.
bg "${copier[@]}" --vcs-ref=HEAD --data 'extras=[docs_site,cold_install]' --data project_name=cfd-me --data 'stacks=[python]' \
  --data site=plain --data site_host=cloudflare . "$out/cfd"

# sv: a Svelte web app at the root, which replaces the React starter files, under a path.
bg "${copier[@]}" --vcs-ref=HEAD --data project_name=svelte-me --data 'stacks=[ts]' \
  --data ts_kind=web-app --data web_framework=svelte --data user_data=accounts \
  --data 'project_description=A small {demo}' --data site_url=https://example.org/svelte-me/ . "$out/sv"
# svr: the Svelte app with Renovate, which holds TypeScript below 7 as Dependabot does in sv.
# The web app without a license, whose privacy page then claims no free-software terms.
bg "${copier[@]}" --vcs-ref=HEAD --data project_name=svelte-renovate --data 'stacks=[ts]' \
  --data ts_kind=web-app --data web_framework=svelte --data user_data=nothing \
  --data dependency_bot=renovate --data license=none . "$out/svr"

# wp: a nested web app under a two-segment path on a custom domain, which production
# routes to the Worker in place of --domain, with public data under that path. A nested
# binary crate beside it publishes to crates.io, so rust-release.yml checks the app's version
# and builds the binaries in the crate's directory.
bg "${copier[@]}" --vcs-ref=HEAD --data project_name=path-me --data 'stacks=[ts,rust]' \
  --data ts_kind=web-app --data ts_dir=web --data web_framework=preact --data user_data=nothing \
  --data rust_kind=binary --data rust_dir=crates/cli --data publish_to_crates=true \
  --data 'project_description=Tools under a path' \
  --data site_url=https://example.org/tools/path-me/ --data public_data=true . "$out/wp"
bg_wait
# A public repo without an open-source license is also outside the badge scope.
for f in GOVERNANCE.md docs/roadmap.md docs/assurance-case.md; do
  test ! -e "$out/i/$f"
done
(lacks -q '## Tests and code style' "$out/i/.github/CONTRIBUTING.md")
grep -qF '"name": "app",' "$out/s/wrangler.jsonc"
grep -qx 'site_url: https://app.example-org.workers.dev' "$out/s/.copier-answers.yml"
# lychee resolves a web app's root-relative links in public/; other kinds have no root_dir.
grep -qx 'root_dir = "public"' "$out/s/lychee.toml"
(lacks -q 'root_dir' "$out/a/lychee.toml")
# The privacy spec's ALLOWED is for what a browser-storage app keeps; ci.yml runs it.
grep -q 'What a first visit may keep in the browser, by name, each with a line' "$out/s/tests/e2e/privacy.spec.ts"
grep -qxF 'copyright = "Ada &lt;b&gt; &amp; Co"' "$out/zn/zensical.toml"
# A site on a Worker ignores wrangler's local secrets and state; a render without wrangler does not list them.
grep -qxF '.dev.vars*' "$out/cfp/.gitignore"
grep -qxF '.wrangler/' "$out/cfp/.gitignore"
lacks -q wrangler "$out/dp/.gitignore"
