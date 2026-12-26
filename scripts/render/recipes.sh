# shellcheck shell=bash
# shellcheck disable=SC2154,SC2164 # check-render.sh sets out, repo, copier and set -e
# The image stub, the tests per kind, the check recipes and the workflow run lines.

# The stub of an image that is not a service runs once: no server to stop or probe.
grep -qF 'Build revision' a/src/render_me/__main__.py
(lacks -q http.server a/src/render_me/__main__.py)

# Each kind gets its own tests and no other kind's. Dropping a filename condition
# renders nothing, which no parse or CI row notices.
test -f b/svc/tests/test_app.py
test ! -e a/tests/test_app.py
test -f c/api/tests/test_add.py
test ! -e b/svc/tests/test_add.py
test -f d/pipe/tests/test_pipeline.py
test -f d/pipe/tests/test_published.py
grep -qx 'output_format = "parquet"' d/pipe/sources.toml
grep -qF '"sourceledger[parquet]>=0.7.0",' d/pipe/pyproject.toml
# sourceledger 0.7 records the code revision on each built resource.
grep -qF 'build_revision=build_revision(),' d/pipe/src/*/pipeline.py
grep -q '^def test_build_records_the_code_revision' d/pipe/tests/test_pipeline.py
grep -qF 'data/processed/example.parquet' d/pipe/tests/test_pipeline.py
# sourceledger 0.5 exits 3 when a stage cannot run, and read_output yields rows once.
grep -qF 'pipeline.main(["build"]) == 3' d/pipe/tests/test_pipeline.py
grep -qF 'rows = list(pipeline.sourceledger.read_output(OUT))' d/pipe/tests/test_pipeline.py
grep -qF 'f"example-co2.{OUTPUT_FORMAT}"' d/pipe/tests/test_published.py
# The author's own sourceledger releases resolve without the week's wait in his projects only, since
# the template's floor may be younger than a week there; elsewhere the floor is a week old.
(lacks -q 'exclude-newer-package' d/pipe/pyproject.toml)
for r in own-dependabot own-renovate; do grep -qx 'exclude-newer-package = { sourceledger = false }' $r/pyproject.toml; done
(lacks -q 'exclude-newer-package' a/pyproject.toml)
test ! -e a/tests/test_pipeline.py
test ! -e a/tests/test_published.py
test -f d/web/src/App.test.tsx
test ! -e d/web/src/index.test.ts
test -f a/src/index.test.ts
test ! -e a/src/App.test.tsx
test -f c/apps/web/src/index.test.ts
test -f c/services/tool/main_test.go
test ! -e c/services/tool/add_test.go
test ! -e a/main_test.go
test -f i/main_test.go
# The mutation extra renders stryker for the ts library only (a is an app).
test -f c/apps/web/stryker.config.json
test ! -e a/stryker.config.json
# The rust tests are inline.
grep -qx '#\[cfg(test)\]' a/src/lib.rs
grep -qx '#\[cfg(test)\]' c/crates/cli/src/main.rs

# A stack's check recipe runs everything CI runs: dropping one command still exits 0.
recipe_has() {
  sed -n "/^$2:/,/^\$/p" "$1" | has -qxF -- "$3" || {
    echo "$1: recipe $2 lost: $3" >&2
    exit 1
  }
}
# --locked: CI's uv sync --locked fails on a stale uv.lock, so py-check must not rewrite it.
for cmd in 'uv run --locked ruff check' 'uv run --locked ruff format --check' 'uv run --locked ty check' \
  'uv run --locked pytest' 'uv audit --locked --preview-features audit-command'; do
  recipe_has a/just/python.just py-check "    $cmd"
done
for cmd in check typecheck test build; do recipe_has a/just/ts.just ts-check "    pnpm run $cmd"; done
recipe_has a/just/ts.just ts-check '    pnpm audit --prod --audit-level=moderate'
# An npm library lints its packed package on each pull request, not only at release.
recipe_has t/just/ts.just ts-check '    pnpm exec publint'
grep -qx '      - run: pnpm exec publint' t/.github/workflows/ts.yml
(lacks -q publint a/just/ts.just a/.github/workflows/ts.yml)
# With codecov, CI runs the tests with coverage, so check does too: thresholds set in
# the vitest config then fail locally, not only in CI.
recipe_has c/just/ts.just ts-check '    pnpm -C apps/web run coverage'
for cmd in 'cargo fmt --check' 'cargo clippy --all-targets --all-features -- -D warnings' \
  'cargo nextest run --all-features' 'cargo deny check'; do
  recipe_has a/just/rust.just rs-check "    $cmd"
done
# nextest skips doctests, so a library runs them apart, in the recipe and in CI.
recipe_has a/just/rust.just rs-check '    cargo test --doc --all-features'
grep -qx '      - run: cargo test --doc --all-features' a/.github/workflows/rust.yml
for cmd in 'golangci-lint fmt --diff' 'golangci-lint run' 'go test -race ./...' \
  "go run golang.org/x/vuln/cmd/govulncheck@$(pin govulncheck_version) ./..."; do
  recipe_has a/just/go.just go-check "    $cmd"
done
# The root check calls every stack; rs and go are above.
# Nested (c): every cargo and go command reaches the crate and module.
for cmd in 'cargo fmt --manifest-path crates/cli/Cargo.toml --check' \
  'cargo clippy --manifest-path crates/cli/Cargo.toml --all-targets --all-features -- -D warnings' \
  'cargo nextest run --manifest-path crates/cli/Cargo.toml --all-features' \
  'cargo deny --manifest-path crates/cli/Cargo.toml check'; do
  recipe_has c/just/rust.just rs-check "    $cmd"
done
for cmd in 'golangci-lint fmt --diff' 'golangci-lint run' 'go test -race ./...' \
  'go tool govulncheck ./...'; do
  recipe_has c/just/go.just go-check "    $cmd"
done
# dependency-licenses: each stack lists the licenses of the dependencies that ship and
# fails on one the license answer cannot take. a is MIT, so the GPL family stays out of
# the allow-list; agl is AGPL, so it goes in. The pins come from copier.yml, so a version
# bump needs no edit here.
osv_pin=$(pin osv_scanner_version)
lc='run --locked --isolated --no-default-groups --all-extras --all-packages python scripts/check_licenses.py'
recipe_has a/just/python.just py-check "    uv $lc"
recipe_has c/just/python.just py-check "    uv --directory api $lc"
# The metadata path: fake installed packages, read without the host's site-packages (-S).
# The project and its workspace members are skipped by name; a local-path dependency is not.
meta=$(mktemp -d)
fake() {
  mkdir -p "$meta/site/$1-1.0.dist-info"
  printf 'Metadata-Version: 2.4\nName: %s\nVersion: 1.0\n%b' "$1" "$2" >"$meta/site/$1-1.0.dist-info/METADATA"
}
fake render-me 'License-Expression: GPL-3.0-only\n'
fake member 'License-Expression: GPL-3.0-only\n'
fake spdx 'License-Expression: MIT OR Apache-2.0\n'
fake classified 'Classifier: License :: OSI Approved :: MIT License\n'
fake texted 'License: BSD 3-Clause License\n'
fake vendored 'License-Expression: GPL-3.0-only\n'
printf '{"url": "file:///src/vendored", "dir_info": {}}' >"$meta/site/vendored-1.0.dist-info/direct_url.json"
fake custom 'License: Free for non-commercial use\n'
# A long License field continues on indented lines.
fake prose 'License: MIT with restrictions\n'
fake titled 'License: MIT License\n        Permission is hereby granted...\n'
fake hidden 'License: MIT\n        Except vendored/, which is GPL-3.0-only\n'
printf '[project]\nname = "render-me"\n' >"$meta/pyproject.toml"
printf 'version = 1\n[manifest]\nmembers = ["member", "render-me"]\n' >"$meta/uv.lock"
# The script has uv sync each other platform into a throwaway environment. This stub
# installs one package per platform there, and a member, which is skipped as it is here.
cat >"$meta/uv" <<'EOF'
#!/usr/bin/env bash
set -eu
while [ "$1" != --python ]; do shift; done
platform=$4
site=$("$2" -S -c 'import sys, sysconfig
print(sysconfig.get_path("purelib", "venv", vars={"base": sys.argv[1], "platbase": sys.argv[1]}))' "$UV_PROJECT_ENVIRONMENT")
if [ -n "${MIXED_WINDOWS:-}" ]; then
  [ "$platform" = windows ] || exit 0
  set -- mixed-wheel
  license=$MIXED_WINDOWS
else
  set -- "only-$platform" member
  license=MIT
  [ "$platform" = windows ] && license=GPL-3.0-only
fi
for name; do
  mkdir -p "$site/$name-1.0.dist-info"
  printf 'Metadata-Version: 2.4\nName: %s\nVersion: 1.0\nLicense-Expression: %s\n' "$name" "$license" \
    >"$site/$name-1.0.dist-info/METADATA"
done
EOF
chmod +x "$meta/uv"
other=macos
[ "$(uname)" = Darwin ] && other=linux
rc=0
(cd "$meta" && UV="$meta/uv" PYTHONPATH=site python3 -S "$out/a/scripts/check_licenses.py") >"$meta/out" 2>&1 || rc=$?
printf '%s\n' 'ok  classified==1.0: MIT' 'NOT ALLOWED  custom==1.0: Free for non-commercial use' \
  'NOT ALLOWED  hidden==1.0: MIT ...' "ok  only-$other==1.0: MIT" 'NOT ALLOWED  only-windows==1.0: GPL-3.0-only' \
  'NOT ALLOWED  prose==1.0: MIT with restrictions' \
  'ok  spdx==1.0: MIT OR Apache-2.0' 'ok  texted==1.0: BSD-3-Clause' 'ok  titled==1.0: MIT' \
  'NOT ALLOWED  vendored==1.0: GPL-3.0-only' >"$meta/want"
grep -E '^(ok|NOT ALLOWED) ' "$meta/out" | diff "$meta/want" -
test "$rc" = 1
grep -qF 'record it under KNOWN' "$meta/out"
# A KNOWN entry covers only the version it names: a new release is read from its metadata again.
sed 's/^KNOWN: dict\[str, str\] = {}$/KNOWN = {"custom==1.0": "MIT", "hidden==0.9": "MIT", "mixed-wheel==1.0": "MIT"}/' \
  "$out/a/scripts/check_licenses.py" >"$meta/known.py"
(cd "$meta" && UV="$meta/uv" PYTHONPATH=site python3 -S known.py) >"$meta/out" 2>&1 || true
grep -qxF 'ok  custom==1.0: MIT' "$meta/out"
grep -qxF 'NOT ALLOWED  hidden==1.0: MIT ...' "$meta/out"
# A platform uv cannot install fails the check: it never passes unchecked.
rc=0
(cd "$meta" && UV=false PYTHONPATH=site python3 -S "$out/a/scripts/check_licenses.py") >"$meta/out" 2>&1 || rc=$?
test "$rc" = 1
grep -qF CalledProcessError "$meta/out"
# An expression nested too deep to parse is refused, not a crash.
deep="$(printf '%5000s' '' | tr ' ' '(')MIT$(printf '%5000s' '' | tr ' ' ')')"
rc=0
python3 -S "$out/a/scripts/check_licenses.py" "$deep" >"$meta/out" 2>&1 || rc=$?
test "$rc" = 1
grep -q '^NOT ALLOWED ' "$meta/out"
(lacks -F Traceback "$meta/out")

# The same package version can have a different license on each wheel.
rm -r "$meta/site"
for native in GPL-3.0-only MIT; do
  windows=MIT
  [ "$native" = MIT ] && windows=GPL-3.0-only
  fake mixed-wheel "License-Expression: $native\n"
  rc=0
  (cd "$meta" && UV="$meta/uv" MIXED_WINDOWS="$windows" PYTHONPATH=site \
    python3 -S "$out/a/scripts/check_licenses.py") >"$meta/out" 2>&1 || rc=$?
  test "$rc" = 1
  grep -qxF 'ok  mixed-wheel==1.0: MIT' "$meta/out"
  grep -qxF 'NOT ALLOWED  mixed-wheel==1.0: GPL-3.0-only' "$meta/out"
done
# A KNOWN entry that agrees with each wheel's metadata needs only one diagnostic. Entries that
# decide nothing, for a package not installed or one whose metadata passes, get a warning.
(cd "$meta" && UV="$meta/uv" MIXED_WINDOWS=MIT PYTHONPATH=site python3 -S known.py) >"$meta/out" 2>"$meta/err"
test "$(cat "$meta/out")" = 'ok  mixed-wheel==1.0: MIT'
unused='warning: KNOWN entry %s decides nothing: the package is not installed, its metadata passes without it, or its key is not the normalized name==version\n'
# shellcheck disable=SC2059 # the format string is the expected warning
printf "$unused" custom==1.0 hidden==0.9 mixed-wheel==1.0 | diff - "$meta/err"
# The package's own License-Expression wins over KNOWN: a wheel that declares another license
# is refused with both named, so a recorded entry cannot hide a change of license.
rc=0
(cd "$meta" && UV="$meta/uv" MIXED_WINDOWS=GPL-3.0-only PYTHONPATH=site python3 -S known.py) >"$meta/out" 2>&1 || rc=$?
test "$rc" = 1
grep -qxF 'ok  mixed-wheel==1.0: MIT' "$meta/out"
grep -qxF 'NOT ALLOWED  mixed-wheel==1.0: metadata says GPL-3.0-only but KNOWN says MIT' "$meta/out"
# An allowed License-Expression passes whatever KNOWN says, however it is written. KNOWN decides
# for a refused one only when its LicenseRef- ids alone refuse it; it fills in where there is none.
rm -r "$meta/site"
fake ref-known 'License-Expression: LicenseRef-Proprietary\n'
fake ref-alone 'License-Expression: LicenseRef-Proprietary\n'
fake ref-gpl 'License-Expression: LicenseRef-Proprietary\n'
fake ref-and-gpl 'License-Expression: GPL-3.0-only AND LicenseRef-X\n'
fake ref-and-mit 'License-Expression: MIT AND LicenseRef-X\n'
fake ref-or-gpl 'License-Expression: GPL-3.0-only OR LicenseRef-X\n'
fake ref-with 'License-Expression: LicenseRef-X WITH Classpath-exception-2.0\n'
# SPDX ids match without regard to case; a DocumentRef- prefix names another document's ref.
fake ref-lower 'License-Expression: licenseref-x\n'
fake ref-upper 'License-Expression: LICENSEREF-X\n'
fake ref-doc 'License-Expression: DocumentRef-a:LicenseRef-b\n'
# A ref needs an idstring after the dash.
fake ref-empty 'License-Expression: LicenseRef-\n'
# An idstring is ASCII letters, digits, `.` and `-`: no `_`, no Kelvin sign (U+212A).
fake ref-bad 'License-Expression: LicenseRef-a_b\n'
fake ref-kelvin 'License-Expression: LicenseRef-\0342\0204\0252\n'
# A row names the package as a KNOWN key must: the normalized name==version.
fake Foo_Bar 'License: Custom\n'
fake reordered 'License-Expression: MIT OR Apache-2.0\n'
fake allowed-gpl-known 'License-Expression: MIT\n'
fake lower 'License-Expression: mit\n'
fake spaced 'License-Expression: MIT \n'
fake classified-gpl 'Classifier: License :: OSI Approved :: GNU General Public License v3 (GPLv3)\n'
fake texted-gpl 'License: GPL-3.0-only\n'
fake empty 'License-Expression: \n'
known='"ref-known==1.0": "MIT", "ref-gpl==1.0": "GPL-3.0-only", "reordered==1.0": "Apache-2.0 OR MIT"'
known+=', "lower==1.0": "MIT", "spaced==1.0": "MIT", "classified-gpl==1.0": "MIT", "texted-gpl==1.0": "MIT"'
known+=', "empty==1.0": "MIT", "mixed-wheel==1.0": "MIT", "ref-and-gpl==1.0": "MIT", "ref-and-mit==1.0": "MIT"'
known+=', "ref-or-gpl==1.0": "MIT", "ref-with==1.0": "MIT", "ref-lower==1.0": "MIT", "ref-upper==1.0": "MIT"'
known+=', "ref-doc==1.0": "MIT", "ref-empty==1.0": "MIT", "allowed-gpl-known==1.0": "GPL-3.0-only"'
known+=', "ref-bad==1.0": "MIT", "ref-kelvin==1.0": "MIT", "foo-bar==1.0": "MIT"'
sed "s/^KNOWN: dict\[str, str\] = {}\$/KNOWN = {$known}/" "$out/a/scripts/check_licenses.py" >"$meta/known.py"
rc=0
(cd "$meta" && UV="$meta/uv" MIXED_WINDOWS=GPL-3.0-only PYTHONPATH=site python3 -S known.py) >"$meta/out" 2>&1 || rc=$?
test "$rc" = 1
# Where KNOWN decides over a metadata expression, the row shows both.
printf '%s\n' 'ok  allowed-gpl-known==1.0: MIT' \
  'ok  classified-gpl==1.0: MIT' 'ok  empty==1.0: MIT' 'ok  foo-bar==1.0: MIT' 'ok  lower==1.0: mit' \
  'NOT ALLOWED  mixed-wheel==1.0: metadata says GPL-3.0-only but KNOWN says MIT' \
  'NOT ALLOWED  ref-alone==1.0: LicenseRef-Proprietary' \
  'NOT ALLOWED  ref-and-gpl==1.0: metadata says GPL-3.0-only AND LicenseRef-X but KNOWN says MIT' \
  'ok  ref-and-mit==1.0: MIT (KNOWN over: MIT AND LicenseRef-X)' \
  'NOT ALLOWED  ref-bad==1.0: metadata says LicenseRef-a_b but KNOWN says MIT' \
  'ok  ref-doc==1.0: MIT (KNOWN over: DocumentRef-a:LicenseRef-b)' \
  'NOT ALLOWED  ref-empty==1.0: metadata says LicenseRef- but KNOWN says MIT' \
  'NOT ALLOWED  ref-gpl==1.0: GPL-3.0-only (KNOWN over: LicenseRef-Proprietary)' \
  "$(printf 'NOT ALLOWED  ref-kelvin==1.0: metadata says LicenseRef-\342\204\252 but KNOWN says MIT')" \
  'ok  ref-known==1.0: MIT (KNOWN over: LicenseRef-Proprietary)' \
  'ok  ref-lower==1.0: MIT (KNOWN over: licenseref-x)' \
  'ok  ref-or-gpl==1.0: MIT (KNOWN over: GPL-3.0-only OR LicenseRef-X)' \
  'ok  ref-upper==1.0: MIT (KNOWN over: LICENSEREF-X)' \
  'ok  ref-with==1.0: MIT (KNOWN over: LicenseRef-X WITH Classpath-exception-2.0)' \
  'ok  reordered==1.0: MIT OR Apache-2.0' 'ok  spaced==1.0: MIT ' \
  'ok  texted-gpl==1.0: MIT' >"$meta/want"
grep -E '^(ok|NOT ALLOWED) ' "$meta/out" | diff "$meta/want" -
# shellcheck disable=SC2059
printf "$unused" allowed-gpl-known==1.0 lower==1.0 reordered==1.0 spaced==1.0 | diff - <(grep '^warning: ' "$meta/out")
# Metadata prints with control characters escaped: a folded header cannot start a line that
# CI reads as a workflow command, and no terminal escape gets through.
rm -r "$meta/site"
fake folded 'License-Expression: MIT WITH\n ::warning::x\n'
fake esc 'License-Expression: MIT WITH \033[2Kx\n'
(cd "$meta" && UV="$meta/uv" MIXED_WINDOWS=MIT PYTHONPATH=site python3 -S "$out/a/scripts/check_licenses.py") >"$meta/out"
test "$(grep -c '' "$meta/out")" = 3
grep -qxF 'ok  esc==1.0: MIT WITH \x1b[2Kx' "$meta/out"
grep -F 'ok  folded==1.0: ' "$meta/out" | has -qF 'WITH\n'
(lacks -q '^ *::' "$meta/out")
(lacks -qF "$(printf '\033')" "$meta/out")
rm -rf "$meta"
test -f c/api/scripts/check_licenses.py
recipe_has a/just/ts.just ts-check '    pnpm run licenses'
grep -qF '"licenses": "pnpm licenses list --prod --json | node scripts/checkLicenses.mjs"' a/package.json
lacks -F 'GPL' a/scripts/checkLicenses.mjs a/deny.toml
# The repo's own CI runs a copy of the MIT render's script; only its header and file name differ.
diff <(sed 1,2d a/scripts/checkLicenses.mjs | grep -v allow-list) \
  <(sed 1,2d "$repo/scripts/check-licenses.mjs" | grep -v allow-list)
# The TypeScript and Python checkers parse one SPDX grammar against one allow-list, so every
# case runs through both. TypeScript reads `pnpm licenses list --json` output.
licenses_pass() {
  printf '{"%s":[{"name":"p","versions":["1.0.0"]}]}' "$2" | node "$1/scripts/checkLicenses.mjs" >/dev/null 2>&1
}
py_licenses_pass() {
  python3 "$1/scripts/check_licenses.py" "$2" >/dev/null 2>&1
}
# verdict RENDER allow|refuse EXPRESSION...
verdict() {
  local r=$1 want=$2 l check got
  shift 2
  for l in "$@"; do
    for check in licenses_pass py_licenses_pass; do
      if "$check" "$r" "$l"; then got=allow; else got=refuse; fi
      [ "$got" = "$want" ] || {
        echo "$check: the $r render should $want '$l'" >&2
        exit 1
      }
    done
  done
}
# glob, minimatch and lru-cache are BlueOak-1.0.0, argparse is PSF-2.0 or Python-2.0, pillow MIT-CMU.
verdict a allow MIT mit Zlib Unicode-3.0 MIT-CMU BlueOak-1.0.0 PSF-2.0 Python-2.0 BSL-1.0 MIT-0 \
  Unlicense CDLA-Permissive-2.0 '(MIT OR Apache-2.0)' 'MIT OR GPL-3.0-only' '((MIT))' \
  '(MIT AND BSD-3-Clause) OR Proprietary' 'MIT OR GPL-3.0-only AND ISC' \
  'Apache-2.0 WITH LLVM-exception' 'MIT AND (Apache-2.0 OR GPL-3.0-only)' 'MIT OR GPL-3.0-only AND CC-BY-4.0'
verdict a refuse LGPL-2.1-only LGPL-2.1-or-later LGPL-3.0-or-later GPL-3.0-only 'MIT AND GPL-3.0-only' \
  'GPL-3.0-only AND (MIT OR Apache-2.0)' '(MIT OR GPL-3.0-only) AND GPL-3.0-only' \
  '(MIT OR GPL-3.0-only) AND CC-BY-4.0' 'GPL-2.0-or-later WITH Classpath-exception-2.0' \
  'GPL-3.0-only AND MIT OR GPL-3.0-only' UNKNOWN Unknown LicenseRef-Proprietary 'Public Domain' \
  'MIT OR' 'MIT ISC' '(MIT' 'MIT)' 'MIT WITH' 'MIT WITH OR' 'MIT WITH )' ''
verdict agl allow LGPL-2.1-or-later GPL-3.0-only AGPL-3.0-only 'GPL-3.0-only AND (MIT OR Apache-2.0)'
verdict agl refuse LGPL-2.1-only GPL-2.0-only
# A GPL project takes the GPL but not the AGPL, whose network clause its license lacks.
verdict gpl allow GPL-3.0-only LGPL-2.1-or-later
verdict gpl refuse AGPL-3.0-only LGPL-2.1-only
# The Python checker reads operators case-sensitively, as SPDX spells them; the License
# metadata field can hold prose.
for l in 'MIT with restrictions' 'MIT or GPL-3.0-only'; do
  if py_licenses_pass a "$l"; then
    echo "check_licenses.py lets '$l' into an MIT project" >&2
    exit 1
  fi
done
recipe_has a/just/rust.just rs-check '    cargo deny list'
# webpki-roots (via reqwest) is CDLA-Permissive-2.0, target-lexicon Apache-2.0 WITH
# LLVM-exception; cargo-deny wants a WITH expression listed whole.
for l in CDLA-Permissive-2.0 BSL-1.0 'Apache-2.0 WITH LLVM-exception'; do
  grep -qxF "  \"$l\"," a/deny.toml
done
for l in AGPL-3.0-or-later GPL-3.0-or-later GPL-3.0-only LGPL-3.0-or-later; do
  grep -qxF "  \"$l\"," agl/deny.toml
done
gl="go run github.com/google/osv-scanner/v2/cmd/osv-scanner@$osv_pin scan source"
permissive=0BSD,Apache-2.0,BlueOak-1.0.0,BSD-2-Clause,BSD-3-Clause,BSL-1.0,CC0-1.0,CDLA-Permissive-2.0,ISC,MIT,MIT-0,MIT-CMU,MPL-2.0,PSF-2.0,Python-2.0,Unicode-3.0,Unlicense,Zlib
recipe_has a/just/go.just go-check "    $gl --licenses=$permissive -L go.mod"
recipe_has agl/just/go.just go-check "    $gl --licenses=$permissive,GPL-2.0-or-later,GPL-3.0-only,GPL-3.0-or-later,LGPL-2.1-or-later,LGPL-3.0-only,LGPL-3.0-or-later,AGPL-3.0-only,AGPL-3.0-or-later -L go.mod"
# A project without a license has nothing to be compatible with: no check.
lacks -F check_licenses b/just/python.just
test ! -e b/svc/scripts
test ! -e b/scripts/checkLicenses.mjs
lacks -F osv-scanner i/just/go.just
recipe_has a/justfile check '    @just py-check'
recipe_has a/justfile check '    @just ts-check'
# Whitespace control around the fmt recipe's last line must not glue the next comment onto it.
for r in a h t; do
  test "$(grep -B1 -x '# The checks workflow skips the hooks in its SKIP list, which the stack workflows run' "$r/justfile" | head -1)" = ''
  grep -qx '# Run local stack checks. GitHub Actions also runs jobs that are not part of this recipe.' "$r/justfile"
  grep -qx '# Run commit-stage hooks over the whole repo. Some hooks rewrite files.' "$r/justfile"
done

# AGENTS.md names the check and test recipes, so each must be one the justfile has.
# h is go alone and d a nested web app, beside every stack in a and c.
# shellcheck disable=SC2016 # the backticks are literal Markdown
for r in a c d h; do
  check=$(sed -n 's/^Run `just \([a-z-]*\)` before.*/\1/p' "$r/AGENTS.md")
  test -n "$check"
  recipes=" $(cd "$r" && just --summary) "
  [[ $recipes == *" $check "* ]]
  for t in $(grep -o '`just [a-z]*-test`' "$r/AGENTS.md" | tr -d '`' | cut -d' ' -f2); do
    [[ $recipes == *" $t "* ]]
  done
done
test "$(grep -c -- '-test`' a/AGENTS.md)" = 4
# shellcheck disable=SC2016
grep -qF 'are in `web/docs/`' d/AGENTS.md
(lacks -q CONTRIBUTING b/AGENTS.md)
# A repo's own recipes in just/local.just appear in just --list:
cat >a/just/local.just <<'JUST'
# Run a custom local task.
local-custom:
    @echo local-custom
JUST
(cd a && just --list | has -q 'local-custom')
rm -f a/just/local.just
# No hook lints a justfile's shebang recipes, so shellcheck their bodies in every render.
# The version argument becomes "$1", and gh's {owner}/{repo} placeholders plain words.
# SC2043: the release-environment loop runs once when the answers pick one registry.
for answers in */.copier-answers.yml; do
  for recipe in release repo-settings; do
    # The body starts after the header: the first unindented line that is no comment or
    # attribute and ends in ":", whatever parameters, defaults or attributes it carries.
    # shellcheck disable=SC2016 # a literal "$1" for the recipe body
    body=$( (cd "${answers%/*}" && just --show "$recipe") |
      sed -e '/^[^ #[].*:$/,$!d' -e '/^[^ #[].*:$/d' -e 's/^    //' -e 's/{{ quote(version) }}/"$1"/' -e 's/{{ version }}/"$1"/' -e 's/{owner}\/{repo}/OWNER\/REPO/g')
    # An empty body passes shellcheck.
    test -n "$body" || {
      echo "${answers%/*}: no body found in just $recipe" >&2
      exit 1
    }
    shellcheck -s bash -e SC2043 - <<<"$body" || {
      echo "${answers%/*}: just $recipe fails shellcheck" >&2
      exit 1
    }
  done
done

# The generated workflows are linted, never run: a typo in a run line fails only
# in the new project.
grep -qx '      - run: uv run pytest' a/.github/workflows/python.yml
grep -qx '      - run: uv run ty check' a/.github/workflows/python.yml
grep -qx '      - run: uv audit --locked --preview-features audit-command' a/.github/workflows/python.yml
grep -qx '      - run: cargo nextest run --all-features' a/.github/workflows/rust.yml
grep -qx '      - run: cargo deny check' a/.github/workflows/rust.yml
grep -qx '      - run: go test -race ./...' a/.github/workflows/go.yml
grep -qx "      - run: go run golang.org/x/vuln/cmd/govulncheck@$(pin govulncheck_version) ./..." a/.github/workflows/go.yml
grep -qx '      - run: go tool govulncheck ./...' c/.github/workflows/go.yml
grep -qx '      - run: pnpm audit --prod --audit-level=moderate' a/.github/workflows/ts.yml
grep -qxF "      - run: uv $lc" a/.github/workflows/python.yml
grep -qx '      - run: pnpm run licenses' a/.github/workflows/ts.yml
grep -qx '      - run: cargo deny list' a/.github/workflows/rust.yml
grep -qxF "      - run: $gl --licenses=$permissive -L go.mod" a/.github/workflows/go.yml
# Trusted publishing and attestations need the job-level write scopes; the
# workflow-level grant stays read-only.
grep -q '^      id-token: write ' c/.github/workflows/python-release.yml
grep -qx '      attestations: write' c/.github/workflows/python-release.yml
grep -q '^      artifact-metadata: write' c/.github/workflows/python-release.yml
grep -q '^      id-token: write ' c/.github/workflows/ts-release.yml
# The publish step: npm, from a tarball built earlier.
grep -qx '            npm publish --access public ./\*.tgz' c/.github/workflows/ts-release.yml
# shellcheck disable=SC2016 # a literal $pkg for the runner's shell
grep -qF 'npm view "$pkg" dist.integrity' c/.github/workflows/ts-release.yml
(lacks -q '^  id-token' c/.github/workflows/python-release.yml c/.github/workflows/ts-release.yml)
# The GitHub release waits for the npm publish (t, npm only) and the plain release.yml is not
# rendered beside it; with PyPI too, python-release.yml makes the release (c).
test ! -e t/.github/workflows/release.yml
uv run --no-project --with pyyaml python - t/.github/workflows/ts-release.yml c/.github/workflows/ts-release.yml <<'PYTEST'
import sys, yaml
only, both = (yaml.safe_load(open(p))["jobs"] for p in sys.argv[1:])
assert only["release"]["needs"] == ["build", "publish"], only["release"]
assert only["release"]["steps"][-1]["env"]["NOTES_SHA256"] == "${{ needs.build.outputs.notes }}", only["release"]
# The notes are hashed before pnpm install runs any dependency code.
runs = [s.get("run", "") for s in only["build"]["steps"]]
assert next(i for i, r in enumerate(runs) if "release-notes.sh" in r) < runs.index("pnpm install --frozen-lockfile"), runs
assert only["release"]["permissions"] == {"contents": "write"}, only["release"]
assert "release" not in both, both.keys()
assert not any("checkout" in s.get("uses", "") for s in only["release"]["steps"]), "the write token runs no project code"
PYTEST

# Every just recipe the CML golden path names exists in the web-service (b), all-publish (c)
# or Compose-only render, and every copier flag it names exists, with each --data key passed
# to this template a question in copier.yml.
cml=$repo/docs/cml-golden-path.md
recipes=$(for r in b c compose; do just --justfile "$r/justfile" --summary; done | tr ' ' '\n')
flags=$({
  # copier ends in `copy --defaults --overwrite`: drop those to reach `copy` and copier itself.
  "${copier[@]:0:${#copier[@]}-2}" --help
  "${copier[@]:0:${#copier[@]}-3}" update --help
} | grep -oE -- '--[a-z-]+')
# Commands come from fenced code lines and backtick spans only: prose may start a line with "just".
# shellcheck disable=SC2016 # literal backticks
commands=$({
  awk '/^ *```/ { fenced = !fenced; next } fenced' "$cml"
  awk '/^ *```/ { fenced = !fenced; next } !fenced' "$cml" | grep -oE '`[^`]+`' | tr -d '`'
} | sed -E 's/^ *//' | grep -E '^(copier|just) ')
test "$(grep -c '^just ' <<<"$commands")" -ge 3
cml_fail() {
  echo "$cml: $1" >&2
  exit 1
}
while read -r recipe; do
  grep -qx "$recipe" <<<"$recipes" || cml_fail "no render has the recipe just $recipe"
done < <(grep '^just ' <<<"$commands" | cut -d' ' -f2)
# shellcheck disable=SC2016 # literal backticks
while read -r flag; do
  grep -qx -- "$flag" <<<"$flags" || cml_fail "copier has no flag $flag"
done < <({
  grep '^copier ' <<<"$commands"
  grep -oE '`--[a-z-]+' "$cml"
} | grep -oE -- '--[a-z-]+')
while read -r key; do
  grep -q "^$key:" "$repo/copier.yml" || cml_fail "copier.yml asks no question $key"
done < <(grep '^copier .*project-templates' <<<"$commands" | grep -oE -- "--data '?[a-z_]+" | grep -oE '[a-z_]+$')
