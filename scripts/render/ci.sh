# shellcheck shell=bash
# shellcheck disable=SC2154,SC2164 # check-render.sh sets out, repo, copier and set -e
# CI workflows and badges: cold-install, pins, Scorecard, howfairis, advisories,
# citations, Codecov, CodSpeed, profiling, mutation and property testing.

# cold-install.yml runs the ```sh blocks under the README's `## Usage`, with each registry
# install line of the package rewritten to install from the checkout. Run its step with
# `bash -ex` swapped for `cat`, and without the chown, to see the script it would run.
cold() {
  awk '/^        run: \|-$/ {on = 1; next} on && NF && !/^          / {exit} on' \
    "$1/.github/workflows/cold-install.yml" |
    sed 's/^          //; /^chown /d; s/^bash -ex /cat /' | (cd "$1" && RUNNER_TEMP=$out bash)
}
# A render's workflow beside a README made of the lines on stdin.
usage_fixture() {
  mkdir -p "$out/usage-$1/.github/workflows"
  cp "$1/.github/workflows/cold-install.yml" "$out/usage-$1/.github/workflows/"
  {
    printf '%s\n' '# x' '## Usage' '```sh'
    cat
    printf '%s\n' '```' '```python' 'print("not run")' '```' '## License' '```sh' 'echo from-license' '```'
  } >"$out/usage-$1/README.md"
}
# c publishes to PyPI and npm: the install lines point at the checkout, the other lines stay.
printf '%s\n' 'uv add mono-me' '  pnpm add mono-me' 'mono-me --version' 'pip install other-package' | usage_fixture c
cold "$out/usage-c" >"$out/c-usage.sh"
# shellcheck disable=SC2016 # literal $src and $tgz: run.sh expands them
{
  grep -qxF 'uv pip install "$src/api"' "$out/c-usage.sh"
  grep -qxF '  pnpm add "$tgz"' "$out/c-usage.sh"
  grep -qxF 'mono-me --version' "$out/c-usage.sh"
  grep -qxF 'pip install other-package' "$out/c-usage.sh"
  grep -qxF 'uv --directory "$src/api" venv "$RUNNER_TEMP/venv"' "$out/c-usage.sh"
  grep -qF 'cd "$src/apps/web" && pnpm install --frozen-lockfile && pnpm run build && pnpm pack' "$out/c-usage.sh"
  (lacks -q -e 'print("not run")' -e from-license -e 'cargo' "$out/c-usage.sh")
}
# m publishes to npm only: no uv, no cargo.
printf '%s\n' 'pnpm add mutate-me' | usage_fixture m
cold "$out/usage-m" >"$out/m-usage.sh"
# shellcheck disable=SC2016 # literal $tgz
grep -qxF 'pnpm add "$tgz"' "$out/m-usage.sh"
(lacks -q -e 'uv ' -e cargo "$out/m-usage.sh")
# crates: a binary installs with --path, a library is added to a scratch crate.
printf '%s\n' 'cargo binstall crates-bin' | usage_fixture cb
cold "$out/usage-cb" >"$out/cb-usage.sh"
# shellcheck disable=SC2016 # literal $src
grep -qxF 'cargo install --locked --path "$src/."' "$out/cb-usage.sh"
(lacks -q 'cargo init' "$out/cb-usage.sh")
printf '%s\n' 'cargo add crates-lib' | usage_fixture cl
cold "$out/usage-cl" >"$out/cl-usage.sh"
# shellcheck disable=SC2016 # literal $src
grep -qxF 'cargo add --path "$src/crates/lib"' "$out/cl-usage.sh"
grep -q '^cargo init --lib .* --name readme-consumer ' "$out/cl-usage.sh"
printf '%s\n' 'pnpm add crates.npm' 'pnpm add crates-npm' 'pnpm add crates.npm another-package' | usage_fixture cn
cold "$out/usage-cn" >"$out/cn-usage.sh"
# shellcheck disable=SC2016 # literal $tgz
grep -qxF 'pnpm add "$tgz"' "$out/cn-usage.sh"
grep -qxF 'pnpm add crates-npm' "$out/cn-usage.sh"
grep -qxF 'pnpm add crates.npm another-package' "$out/cn-usage.sh"
# A standard published render's README ships a starter sh install fence under ## Usage, so
# cold-install runs it out of the box, even for the minimal publishable render c.
cold m >"$out/m-default.sh"
# shellcheck disable=SC2016 # literal $tgz
grep -qxF 'pnpm add "$tgz"' "$out/m-default.sh"
cold c >"$out/c-default.sh"
# shellcheck disable=SC2016 # literal $src
grep -qxF 'uv pip install "$src/api"' "$out/c-default.sh"
printf '# Project without a usage fence\n' >"$out/usage-c/README.md"
cold "$out/usage-c" >"$out/c-notice.log"
grep -qF '::notice::README.md has no sh block under ## Usage' "$out/c-notice.log"
# Only a project that publishes gets the workflow, with its default extras or an explicit cold_install:
# the web app and pipeline d, the Python app w and the unpublished a render none.
for r in d a w; do test ! -e "$r/.github/workflows/cold-install.yml"; done
for r in c m cb cl cn; do test -f "$r/.github/workflows/cold-install.yml"; done
# A project that publishes to npm and crates.io installs both.
grep -qF 'cargo init' cn/.github/workflows/cold-install.yml
grep -qF 'pnpm pack' cn/.github/workflows/cold-install.yml
(lacks -q 'uv .*venv' cn/.github/workflows/cold-install.yml)
# cold_install defaults on from the standard level (a), off at minimal (x) and in a private repo (b).
# The workflow itself renders only for a project that publishes (h and a do not).
grep -qx 'extras:' a/.copier-answers.yml
grep -qx -- '- cold_install' a/.copier-answers.yml
grep -qx -- '- cold_install' h/.copier-answers.yml
(lacks -qx -- '- cold_install' x/.copier-answers.yml)
(lacks -qx -- '- cold_install' b/.copier-answers.yml)
grep -qx '  schedule:' c/.github/workflows/cold-install.yml
# A change to the interpreter pin can break the first install. A lockfile change doesn't
# trigger a pull request run; the weekly run covers dependency drift.
grep -qxF '    paths: [README.md, .github/workflows/cold-install.yml, "**/.python-version"]' c/.github/workflows/cold-install.yml
# py-matrix is a library recipe over the versions python.yml tests.
# shellcheck disable=SC2016 # the recipe's literal "$v"
grep -qF 'for v in 3.13 3.14; do uv --directory api run --isolated --locked --python "$v" pytest' c/just/python.just
grep -qF 'python: ["3.13", "3.14"]' c/.github/workflows/python.yml
# The default floor follows SPEC 0, which dropped 3.12 in 2026-Q4.
grep -qx 'requires-python = ">=3.13"' x/pyproject.toml
grep -qF 'just py-matrix ' c/DEVELOPMENT.md
(lacks -q 'py-matrix' a/just/python.just d/just/python.just)
(lacks -q 'py-matrix' c/.github/workflows/python.yml)
# DEVELOPMENT.md installs the prek that checks.yml runs, and justfile explains the SKIP gap.
prek_ci=$(sed -n 's/^ *PREK_VERSION: *//p' c/.github/workflows/checks.yml)
grep -qF "uv tool install prek==$prek_ci " a/DEVELOPMENT.md
# The other two literal prek pins, so a Renovate bump that misses one fails here.
grep -qx "  PREK_VERSION: $prek_ci" c/.github/workflows/advisories.yml
grep -qxF "    \"@j178/prek\": \"^$prek_ci\"," a/package.json
grep -qF 'checks workflow skips' c/justfile
grep -q 'Private :: Do Not Upload' a/pyproject.toml
(lacks -q 'Development Status' a/pyproject.toml)
(lacks -q 'keywords =' a/pyproject.toml)
(lacks -q 'Changelog =' a/pyproject.toml)
grep -q '"private": true' a/package.json
# The one-week release age, in both resolvers.
grep -qx 'exclude-newer = "1 week"' a/pyproject.toml
grep -qx 'minimumReleaseAge: 10080' a/pnpm-workspace.yaml
test -f c/apps/web/pnpm-workspace.yaml
# module_name fell back to the slug-derived default.
test -f a/src/render_me/__main__.py
# .vscode recommendations per stack.
grep -q charliermarsh.ruff a/.vscode/extensions.json
grep -q biomejs.biome a/.vscode/settings.json
# TOML formats with tombi, which reads the shipped .tombi.toml; taplo would not.
grep -q tombi-toml.tombi a/.vscode/settings.json
grep -q 'Contributor Covenant, version 3.0' a/.github/CODE_OF_CONDUCT.md
grep -q 'send an email to <ada@example.com>' a/.github/CODE_OF_CONDUCT.md
grep -q 'by email to <ada@example.com>' a/.github/SECURITY.md
# A global git ignore that lists AGENTS.md doesn't keep a render from tracking it.
grep -qx '!AGENTS.md' a/.gitignore
# Each stack's text where that stack is rendered.
grep -qx '# Python' a/.gitignore
# A TypeScript-only package still ignores its build output, which biome would lint.
grep -qx 'dist/' t/.gitignore
grep -qx "import? 'just/python.just'" a/justfile
grep -qF 'uv lock' a/.github/workflows/copier-update.yml
grep -q 'SKIP: ruff-check,ruff-format,ty,biome,tsc,cargo-fmt,golangci-lint-fmt,betterleaks,zizmor$' a/.github/workflows/checks.yml
grep -q 'NumPy' a/_typos.toml
# Scorecard: its workflow and badge exist only with public (a), never without (b).
grep -qx '      id-token: write # to publish the results' a/.github/workflows/scorecard.yml
grep -q 'scorecard.dev/viewer/?uri=github.com/' a/README.md
# Both skip while the repo is still private, where they can't read it and would fail.
grep -qx "    if: needs.visibility.outputs.private == 'false'" a/.github/workflows/scorecard.yml
test "$(grep -c "if: steps.repo.outputs.private == 'false'" a/.github/workflows/fair.yml)" -eq 2
# Run both rendered visibility probes with a failed API call and with either valid result.
uv run --no-project --with pyyaml python - <<'PYTEST'
import os
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory

import yaml

with TemporaryDirectory() as tmp:
    out = Path(tmp, "output")
    for name in ("fair", "scorecard"):
        workflow = yaml.safe_load(Path(f"a/.github/workflows/{name}.yml").read_text())
        (probe,) = (
            step["run"]
            for job in workflow["jobs"].values()
            for step in job.get("steps", [])
            if step.get("id") == "repo"
        )
        env = {"PATH": os.defpath, "REPO": "example-org/render-me", "GITHUB_OUTPUT": str(out)}
        for fake, status, expected in (
            ("return 7", 7, ""),
            ("echo false", 0, "private=false\n"),
            ("echo true", 0, "private=true\n"),
        ):
            out.write_text("")
            run = subprocess.run(["bash", "-e", "-c", f"gh() {{ {fake}; }}\n{probe}"], env=env)
            assert run.returncode == status and out.read_text() == expected, (name, fake)
PYTEST
test ! -e b/.github/workflows/scorecard.yml
(lacks -q -i scorecard b/README.md)
# A badge render's README says how to get the software and leaves a TODO for what it does
# and its basic use (OpenSSF interact, description_good, documentation_basics; Baseline
# DO-01.01). Published projects also get Usage at the minimal level (c).
grep -qx '## Usage' m/README.md
grep -qF '<!-- TODO: say what this software does and the problem it solves, then show its basic use, with the install and the first command in ```sh fences.' m/README.md
# shellcheck disable=SC2016 # literal backticks
grep -qF 'Get it from the [releases](https://github.com/example-org/mutate-me/releases), from [npm](https://www.npmjs.com/package/mutate-me) (`pnpm add mutate-me`), or clone the repository.' m/README.md
grep -qx '## Usage' h/README.md
grep -qx '## Usage' a/README.md
grep -qx '## Usage' c/README.md
(lacks -qx '## Usage' b/README.md)
# fair-software.eu: the weekly howfairis workflow and its badge need a citable kind (a, research)
# and public. b is private; h, a public Go library, gets both.
grep -qx "          uvx --exclude-newer \"1 week\" --from git+https://github.com/fair-software/howfairis@$howfairis_pin howfairis $(grep -o 'https://github.com/[^/]*/render-me' a/CITATION.cff | head -1) | tee out.txt || true" a/.github/workflows/fair.yml
# shellcheck disable=SC2016 # the $ is literal workflow text
grep -qF 'cat out.txt >> "$GITHUB_STEP_SUMMARY"' a/.github/workflows/fair.yml
grep -qx '      FAIR_MIN: 3' a/.github/workflows/fair.yml
grep -qxF "      APIKEY_GITHUB: x-access-token:\${{ github.token }}" a/.github/workflows/fair.yml
grep -qx 'permissions: {}' a/.github/workflows/fair.yml
(lacks -q continue-on-error a/.github/workflows/fair.yml)
# howfairis order: repository, license, registry, citation, checklist.
# The badge waits for 5 of 5, so no render ships one.
(lacks -q fair-software.eu a/README.md)
test ! -e b/.github/workflows/fair.yml
(lacks -q fair-software.eu b/README.md)
test -f h/.github/workflows/fair.yml
(lacks -q fair-software.eu h/README.md)
# Badges follow their answers: a has codspeed only; c has codecov, codspeed, PyPI and npm;
# d has codecov alone; b has none.
grep -qF 'https://app.codspeed.io/' a/README.md
(lacks -q -e codecov.io -e img.shields.io/pypi -e img.shields.io/npm a/README.md)
grep -qF 'https://codecov.io/gh/' c/README.md
grep -qF 'https://app.codspeed.io/' c/README.md
grep -qF 'img.shields.io/pypi/v/mono-me' c/README.md
grep -qF 'img.shields.io/pypi/pyversions/mono-me' c/README.md
grep -qF 'img.shields.io/npm/v/mono-me' c/README.md
grep -qF 'https://codecov.io/gh/' d/README.md
(lacks -q -e codspeed -e img.shields.io/pypi -e img.shields.io/npm d/README.md)
(lacks -q -e codecov -e codspeed -e img.shields.io/pypi -e img.shields.io/npm b/README.md)
# The weekly audit: one job per stack, on a Monday schedule. python.yml keeps its own
# schedule for the data pipeline (d) and has none elsewhere.
for r in a b c d; do grep -q 'cron: "23 5 \* \* 1"' "$r/.github/workflows/advisories.yml"; done
for j in actions python ts rust go; do grep -q "^  $j:" a/.github/workflows/advisories.yml; done
grep -q 'extra-args: zizmor --all-files' a/.github/workflows/advisories.yml
grep -q 'cargo deny check advisories' a/.github/workflows/advisories.yml
grep -q 'go run golang.org/x/vuln/cmd/govulncheck@' a/.github/workflows/advisories.yml
grep -q 'go tool govulncheck' c/.github/workflows/advisories.yml
# The Go caches change with the Go version and with each tool `go run` compiles at a pin,
# which neither go.mod nor go.sum names: govulncheck in a library, osv-scanner in both.
# Every Go workflow restores under the same key, which only go.yml saves.
# shellcheck disable=SC2016 # literal $ in the step
grep -qxF '            echo "version=$version"' a/.github/workflows/go.yml
go_key="go-\${{ runner.os }}-\${{ steps.go-env.outputs.version }}"
osv_pin=$(pin osv_scanner_version)
for wf in go advisories; do
  grep -qxF "          key: $go_key-govulncheck-$(pin govulncheck_version)-osv-$osv_pin-\${{ hashFiles('go.mod', 'go.sum') }}" a/.github/workflows/$wf.yml
  grep -qxF "          restore-keys: $go_key-govulncheck-$(pin govulncheck_version)-osv-$osv_pin-" a/.github/workflows/$wf.yml
done
grep -qxF "          key: $go_key-osv-$osv_pin-\${{ hashFiles('services/tool/go.mod', 'services/tool/go.sum') }}" c/.github/workflows/go.yml
grep -qxF "          restore-keys: $go_key-osv-$osv_pin-" c/.github/workflows/go.yml
grep -q 'uv audit --locked' a/.github/workflows/advisories.yml
grep -q 'pnpm audit --prod' a/.github/workflows/advisories.yml
# The Starlight docs' lockfile is audited weekly too, as docs.yml says.
for r in st zs; do
  sed -n '/^  docs:$/,/^  [a-z]/p' "$r/.github/workflows/advisories.yml" | has -qx '        working-directory: docs-site'
  grep -qF "'docs']" "$r/.github/workflows/advisories.yml"
done
(lacks -q '^  docs:' zt/.github/workflows/advisories.yml)
(lacks -q -e '^  rust:' -e '^  go:' b/.github/workflows/advisories.yml)
grep -q 'working-directory: svc' b/.github/workflows/advisories.yml
grep -q 'working-directory: crates/cli' c/.github/workflows/advisories.yml
grep -q 'working-directory: services/tool' c/.github/workflows/advisories.yml
grep -q 'working-directory: apps/web' c/.github/workflows/advisories.yml
grep -q 'cron: "0 6 \* \* 1"' d/.github/workflows/python.yml
(lacks -q 'cron:' a/.github/workflows/python.yml)
test -f h/.github/workflows/advisories.yml
(lacks -q -e '^  python:' -e '^  ts:' h/.github/workflows/advisories.yml)
# An Astro site's own lockfile gets audited too, beside a stack (y) or alone (compose-astro).
for r in y compose-astro; do
  wf=$r/.github/workflows/advisories.yml
  sed -n '/^  site:$/,/^  notify:$/p' "$wf" | has -qx '        working-directory: site'
  sed -n '/^  site:$/,/^  notify:$/p' "$wf" | has -qx '      - run: pnpm audit --audit-level=moderate'
  grep -qx '    needs: \[.*'"'"'site'"'"'\]' "$wf"
done
test ! -e compose-site/.github/workflows/advisories.yml
# A root package.json the project added (rp) gets the npm ecosystem and a weekly audit at the
# root; without one (ds), or with one that npm installs (rn), there is neither.
wf=rp/.github/workflows/advisories.yml
root_job=$(sed -n '/^  root:$/,/^  notify:$/p' "$wf")
grep -qx '      - run: pnpm audit --audit-level=moderate' <<<"$root_job"
(lacks -q -e working-directory -e package_json_file <<<"$root_job")
grep -qx '    needs: \[.*'"'"'root'"'"'\]' "$wf"
grep -A1 -x '  - package-ecosystem: npm' rp/.github/dependabot.yml | has -qx '    directory: /'
grep -qx 'node_modules/' rp/.gitignore
for r in ds rn; do
  (lacks -q '^  root:' "$r/.github/workflows/advisories.yml")
  (lacks -q 'package-ecosystem: npm' "$r/.github/dependabot.yml")
done
(lacks -q '^  site:' a/.github/workflows/advisories.yml)
grep -qx '## \[Unreleased\]' a/CHANGELOG.md
# Decision records default on for a web service (b), a data pipeline or web app (d) and a
# Silver badge (h); off for research (a), a monorepo of libraries (c) and an unlicensed tool (i).
for r in b d h; do
  test -f "$r/docs/decisions/0001-start-from-project-templates.md"
done
for r in a c i; do
  test ! -e "$r/docs/decisions"
  (lacks -q 'docs/decisions' "$r/AGENTS.md")
done
(lacks -rq vale a/.pre-commit-config.yaml a/.gitignore)
# Every render runs the hooks in CI.
test -f a/.github/workflows/checks.yml
test -f b/.github/workflows/checks.yml
# Citation files for each licensed library kind and Python's research and data-pipeline
# kinds, at the root even when nested, and never a .zenodo.json. w, an app, gets none, and
# neither does b, a library with no license, since a Zenodo record needs one.
for r in a c d h m r t; do
  for f in CITATION.cff codemeta.json; do
    test -f "$r/$f"
  done
  test ! -e "$r/.zenodo.json"
  grep -q 'id: citesync$' "$r/.pre-commit-config.yaml"
  grep -q 'id: citesync-write$' "$r/.pre-commit-config.yaml"
  grep -q '^citation:' "$r/justfile"
done
for r in b w; do
  for f in CITATION.cff .zenodo.json codemeta.json citesync.toml; do
    test ! -e "$r/$f"
  done
  (lacks -q citesync "$r/.pre-commit-config.yaml")
  (lacks -q '^citation' "$r/justfile")
done
grep -q check-citation-file-format c/.pre-commit-config.yaml
(lacks -q check-citation-file-format w/.pre-commit-config.yaml)
grep -qx '    pnpm exec prek run citesync --all-files' t/justfile
# citesync reads root manifests unless told otherwise, so a nested one gets listed.
grep -qx 'manifests = \["py/pyproject.toml", "crates/lib/Cargo.toml", "web/package.json"\]' m/citesync.toml
grep -qx 'manifests = \["api/pyproject.toml", "crates/cli/Cargo.toml", "apps/web/package.json"\]' c/citesync.toml
for r in a r t; do
  test ! -e "$r/citesync.toml"
done
grep -qx '  "programmingLanguage": "Rust"' r/codemeta.json
grep -qx '  "programmingLanguage": "TypeScript"' t/codemeta.json
grep -qx '  "programmingLanguage": \["Python", "TypeScript", "Rust", "Go"\]' a/codemeta.json
# The library (c) is tested from python_min up and declares that floor; other
# kinds pin python_version and run once.
min=$(sed -n 's/^python_min: *//p' c/.copier-answers.yml | tr -d "\"'")
grep -qx "requires-python = \">=$min\"" c/api/pyproject.toml
grep -q 'Development Status :: 3 - Alpha' c/api/pyproject.toml
grep -q 'Programming Language :: Python :: 3' c/api/pyproject.toml
grep -q "Programming Language :: Python :: $min" c/api/pyproject.toml
grep -q 'Typing :: Typed' c/api/pyproject.toml
grep -qx 'keywords = \[\] # citesync compares this list to keywords in CITATION.cff' c/api/pyproject.toml
grep -q 'Changelog = "https://github.com/[^/]*/mono-me/blob/main/CHANGELOG.md"' c/api/pyproject.toml
(lacks -q 'Private :: Do Not Upload' c/api/pyproject.toml)
grep -q "python: \[\"$min\"" c/.github/workflows/python.yml
(lacks -q 'matrix' a/.github/workflows/python.yml)
# Codecov (c only): one upload per stack, from the nested paths, with a flag each,
# and the Python one from a single matrix job.
test -f c/codecov.yml
test ! -e a/codecov.yml
# The patch check is the gate at 90%; total coverage is information only.
grep -qx '        target: 90%' c/codecov.yml
grep -A2 'project:' c/codecov.yml | has -qx '        informational: true'
grep -qx '      - run: uv run pytest --cov --cov-report=xml' c/.github/workflows/python.yml
grep -qx '          files: api/coverage.xml' c/.github/workflows/python.yml
grep -qx "        if: matrix.python == '$(sed -n 's/^python_version: *//p' c/.copier-answers.yml | tr -d "\"'")'" c/.github/workflows/python.yml
grep -qx '          flags: python' c/.github/workflows/python.yml
grep -qx '          files: apps/web/coverage/lcov.info' c/.github/workflows/ts.yml
grep -qx '          flags: ts' c/.github/workflows/ts.yml
# CodSpeed: a has the root python and rust library, c the nested python library and rust
# binary. Each stack gets a job, a starter benchmark and its dependency; OIDC sign-in is
# on the job, not the workflow. b and d, without the option, get none of it.
for r in a c; do
  test -f "$r/.github/workflows/benchmarks.yml"
  grep -qx '      id-token: write # OpenID Connect sign-in to CodSpeed' "$r/.github/workflows/benchmarks.yml"
  grep -q 'CodSpeedHQ/action@' "$r/.github/workflows/benchmarks.yml"
done
test -f a/tests/test_benchmarks.py
test -f c/api/tests/test_benchmarks.py
test -f a/benches/codspeed.rs
# Pull requests run the benchmarks only when benchmarked code changes: a at the root, c nested in api/.
grep -qxF '      - "benches/**"' a/.github/workflows/benchmarks.yml
grep -qxF '      - "api/**"' c/.github/workflows/benchmarks.yml
# profiling: a and c have it, nested in c, so the manifest path reaches the build; b and d do not.
grep -qx '\[profile.profiling\]' a/Cargo.toml
grep -qx '\[profile.profiling\]' c/crates/cli/Cargo.toml
grep -qF 'cargo build --profile profiling' a/just/rust.just
grep -qF 'cargo build --manifest-path crates/cli/Cargo.toml --profile profiling' c/just/rust.just
grep -qx 'py-profile \*args:' a/just/python.just
grep -qx 'py-profile \*args:' c/just/python.just
(lacks -rq 'py-profile' b/just d/just)
grep -q 'use render_me::add;' a/benches/codspeed.rs
grep -q 'fn stand_in' c/crates/cli/benches/codspeed.rs
grep -q 'pytest-codspeed' a/pyproject.toml
grep -q 'pytest-codspeed' c/api/pyproject.toml
grep -q 'package = "codspeed-divan-compat"' a/Cargo.toml
grep -qx 'name = "codspeed"' c/crates/cli/Cargo.toml
grep -q 'working-directory: crates/cli' c/.github/workflows/benchmarks.yml
grep -q 'working-directory: api' c/.github/workflows/benchmarks.yml
# Every workflow that installs Python packages with uv (uv sync, uvx, or `just docs`) sets
# uv's malware check, as python.yml does. uv checks only on a project sync, not uvx, but the
# setting is cheap and covers a sync added later. The sweep must see these runs to count. The
# Starlight renders' docs.yml runs `just docs` with pnpm, so it has no uv to check.
starlight=(st sp nw zs cr site-and-docs)
for r in "${starlight[@]}"; do (lacks -qE 'uv|zensical' "$r/.github/workflows/docs.yml"); done
mapfile -t synced < <(grep -rl --include='*.yml' -e '- run: uv sync' -e 'uvx ' -e '- run: just docs' ./*/.github/workflows |
  grep -vxF "$(printf './%s/.github/workflows/docs.yml\n' "${starlight[@]}")")
for f in benchmarks property mutation docs fair copier-update pr-title; do
  # Not grep -q: it exits at the first match, and under pipefail printf's SIGPIPE fails the line.
  printf '%s\n' "${synced[@]}" | grep "/$f.yml$" >/dev/null
done
unchecked=$(grep -L 'UV_MALWARE_CHECK: "1"' "${synced[@]}" || true)
test -z "$unchecked" || {
  echo "uv without UV_MALWARE_CHECK: $unchecked" >&2
  exit 1
}
for r in b d; do
  test ! -e "$r/.github/workflows/benchmarks.yml"
  test ! -e "$r/tests/test_benchmarks.py"
  (lacks -rq codspeed "$r" --include=pyproject.toml --include=Cargo.toml)
done
# The data-pipeline workflow has its own pytest line, so d checks its coverage flags.
grep -qx '      - run: uv run pytest --cov --cov-report=xml' d/.github/workflows/python.yml
(lacks -q codecov a/.github/workflows/python.yml a/.github/workflows/ts.yml)
grep -qx '      - run: pnpm run test' a/.github/workflows/ts.yml
# Test features are computed from extras, never stored as a second answer.
# a's Rust and Go libraries get no property-test or mutation dependency.
(lacks -q '^test_extras:' d/.copier-answers.yml)
(lacks -q '^test_extras:' a/.copier-answers.yml)
(lacks -q -e proptest -e gremlins a/Cargo.toml a/go.mod)
# Only project installs use the project's uv cache. A cold README install must fetch
# its dependencies, and griffe and the lockfile audit do not install the project.
uv run --no-project --with pyyaml python - <<'PYTEST'
from pathlib import Path
import yaml

for render, lock in (("a", "uv.lock"), ("b", "svc/uv.lock"), ("c", "api/uv.lock"), ("m", "py/uv.lock"), ("x", "uv.lock")):
    workflows = Path(render, ".github/workflows")
    primary = yaml.safe_load((workflows / "python.yml").read_text())["jobs"]["check"]
    pin = Path(render, lock).with_name(".python-version").read_text().strip()
    for name in ("python", "mutation", "property", "benchmarks", "platforms", "advisories", "cold-install"):
        path = workflows / f"{name}.yml"
        if not path.exists():
            continue
        for job, spec in yaml.safe_load(path.read_text())["jobs"].items():
            for step in spec.get("steps", []):
                if not step.get("uses", "").startswith("astral-sh/setup-uv@"):
                    continue
                inputs = step["with"]
                if name in ("advisories", "cold-install") or job == "api":
                    assert inputs.get("enable-cache") is False, (path, job, inputs)
                else:
                    assert inputs["cache-dependency-glob"] == lock, (path, job, inputs)
                if name in ("mutation", "property", "benchmarks"):
                    assert spec["runs-on"] == primary["runs-on"]
                    assert inputs["save-cache"] is False and inputs["python-version"] == pin, (path, job)
                if name == "python" and job == "check":
                    matrix = spec.get("strategy", {}).get("matrix", {}).get("python")
                    if matrix:
                        assert pin in matrix and inputs["python-version"] == "${{ matrix.python }}"
                    else:
                        assert inputs["python-version"] == pin
PYTEST
# mutation.yml: only with the extra, one full job and one diff job per library stack. The
# full jobs run weekly and by hand, the diff jobs on ready pull requests that touch source.
test -f m/.github/workflows/mutation.yml
test ! -e a/.github/workflows/mutation.yml
uv run --no-project --with pyyaml python - <<'PY'
import os
import subprocess
import yaml
wf = yaml.safe_load(open("m/.github/workflows/mutation.yml"))
full = ("python", "ts", "rust", "go")
diff = tuple(f"{k}-diff" for k in full)
assert set(wf["jobs"]) == {*full, *diff, "notify"}, wf["jobs"].keys()
assert set(wf[True]) == {"pull_request", "schedule", "workflow_dispatch"}, wf[True]
assert wf[True]["pull_request"]["types"] == ["opened", "synchronize", "reopened", "ready_for_review"], wf[True]
# m: python src layout, nested ts, rust and go.
assert set(wf[True]["pull_request"]["paths"]) == {"py/src/**", "py/tests/mutation-baseline.txt", "just/mutation_patterns.py", "just/python.just", "web/src/**", "crates/lib/src/**", "svc/**/*.go"}, wf[True]["pull_request"]["paths"]
assert wf["permissions"] == {"contents": "read"}, wf["permissions"]
assert all("timeout-minutes" in j for k, j in wf["jobs"].items() if k != "notify")
# The host and the working directory determine pnpm's store path. A cache miss
# still runs the frozen install, and only the ts check populates this key.
check = yaml.safe_load(open("m/.github/workflows/ts.yml"))["jobs"]["check"]
store_commands = {
    s["run"]
    for spec in yaml.safe_load(open("d/.github/workflows/ts.yml"))["jobs"].values()
    for s in spec.get("steps", []) if s.get("id") == "pnpm-store"
}
(store_cmd,) = store_commands
assert subprocess.run(["bash", "-ec", "pnpm() { return 7; }\n" + store_cmd], env={"GITHUB_OUTPUT": os.devnull}).returncode == 7
def action_step(job, action):
    return next(s for s in job["steps"] if s.get("uses", "").startswith(action + "@"))
property_jobs = yaml.safe_load(open("m/.github/workflows/property.yml"))["jobs"]
for name, job in (("ts", wf["jobs"]["ts"]), ("ts-diff", wf["jobs"]["ts-diff"]), ("property", property_jobs["ts"])):
    assert job["runs-on"] == check["runs-on"] and "container" not in job and "container" not in check
    assert job["defaults"] == check["defaults"]
    for action in ("actions/setup-node", "pnpm/action-setup", "actions/cache/restore"):
        assert action_step(job, action).get("with") == action_step(check, action).get("with"), (name, action)
    store = next(s for s in job["steps"] if s.get("id") == "pnpm-store")
    assert store == next(s for s in check["steps"] if s.get("id") == "pnpm-store")
    install = next(s for s in job["steps"] if s.get("run") == "pnpm install --frozen-lockfile")
    assert "if" not in install and job["steps"].index(action_step(job, "actions/cache/restore")) < job["steps"].index(install)
    assert not any(s.get("uses", "").startswith("actions/cache/save@") for s in job["steps"])
# Rust's cache defaults to github.job, which differs between the two mutation jobs.
roots = [wf["jobs"][n] for n in ("rust", "rust-diff")]
full_rust, diff_rust = [action_step(j, "Swatinem/rust-cache")["with"] for j in roots]
assert roots[0]["runs-on"] == roots[1]["runs-on"]
assert {k: v for k, v in full_rust.items() if k != "save-if"} == {"shared-key": "mutation", "workspaces": "crates/lib"}
assert {k: v for k, v in diff_rust.items() if k != "save-if"} == {"shared-key": "mutation", "workspaces": "crates/lib"}
assert full_rust["save-if"] == "${{ github.ref == format('refs/heads/{0}', github.event.repository.default_branch) && matrix.shard == '0/4' }}"
assert roots[0]["strategy"]["matrix"]["shard"].count("0/4") == 1
assert diff_rust["save-if"] is False

# The Go clients use the same local paths, toolchain and key as the one Linux writer.
go_check = yaml.safe_load(open("m/.github/workflows/go.yml"))["jobs"]["check"]
go_audit = yaml.safe_load(open("m/.github/workflows/advisories.yml"))["jobs"]["go"]
go_env = next(s for s in go_check["steps"] if s.get("id") == "go-env")
for job in (wf["jobs"]["go"], wf["jobs"]["go-diff"], property_jobs["go"], go_audit):
    assert job["runs-on"] == go_check["runs-on"]
    assert action_step(job, "actions/setup-go")["with"] == action_step(go_check, "actions/setup-go")["with"]
    assert action_step(job, "actions/cache/restore")["with"] == action_step(go_check, "actions/cache/restore")["with"]
    assert next(s for s in job["steps"] if s.get("id") == "go-env") == go_env
for stub, status in (("return 7", 7), ("return 0", 1)):
    assert subprocess.run(["bash", "-ec", "go() { " + stub + "; }\n" + go_env["run"]], env={"GITHUB_OUTPUT": os.devnull}).returncode == status
# A pull request never starts a full run; a draft never starts a diff run.
for k in full:
    assert wf["jobs"][k]["if"] == "github.event_name != 'pull_request'", k
for k in diff:
    assert wf["jobs"][k]["if"] == "github.event_name == 'pull_request' && !github.event.pull_request.draft", k
    # The recipe needs the merge base, and the base ref reaches it through env, not the script.
    assert wf["jobs"][k]["steps"][0]["with"]["fetch-depth"] == 0, k
    assert any("$BASE_REF" in s.get("run", "") and "BASE_REF" in s.get("env", {}) for s in wf["jobs"][k]["steps"]), k
assert "cancel-in-progress" in wf["concurrency"] and "pull_request" in str(wf["concurrency"]["cancel-in-progress"])
assert wf["jobs"]["notify"]["uses"] == "$/.github/workflows/report-failure.yml"
# A failed scheduled run reports itself, and only that job may write issues.
n = wf["jobs"]["notify"]
assert set(n["needs"]) == {"python", "ts", "rust", "go"}, n["needs"]
assert n["if"] == "always() && github.event_name == 'schedule' && (contains(needs.*.result, 'failure') || contains(needs.*.result, 'cancelled'))", n["if"]
assert n["permissions"] == {"issues": "write"}, n["permissions"]
for stack, job in (("py", "python"), ("ts", "ts"), ("rs", "rust"), ("go", "go")):
    full_recipe = f"{stack}-mutation-shard" if stack in {"py", "rs"} else f"{stack}-mutation"
    assert any(s.get("run", "").strip() == f"just {full_recipe}" or f"just {full_recipe} " in s.get("run", "") for s in wf["jobs"][job]["steps"]), stack
    assert any(f"just {stack}-mutation-diff " in s.get("run", "") for s in wf["jobs"][f"{job}-diff"]["steps"]), stack
# The python jobs and the weekly rust job run four shards each; cargo mutants counts from 0.
shards = {"python": ["1/4", "2/4", "3/4", "4/4"], "python-diff": ["1/4", "2/4", "3/4", "4/4"], "rust": ["0/4", "1/4", "2/4", "3/4"]}
for job, want in shards.items():
    assert wf["jobs"][job]["strategy"] == {"fail-fast": False, "matrix": {"shard": want}}, job
    assert any("$SHARD" in s.get("run", "") and s.get("env", {}).get("SHARD") == "${{ matrix.shard }}" for s in wf["jobs"][job]["steps"]), job
assert not any("strategy" in wf["jobs"][k] for k in ("ts", "ts-diff", "rust-diff", "go", "go-diff"))
# cargo mutants --dir writes mutants.out inside rust_dir: the check and the upload follow it.
for job in ("rust", "rust-diff"):
    steps = wf["jobs"][job]["steps"]
    assert any("test ! -s crates/lib/mutants.out/missed.txt" in s.get("run", "") for s in steps), steps
    assert any(s.get("with", {}).get("path") == "crates/lib/mutants.out/" for s in steps), steps
    # Each shard uploads its own artifact; two with one name would clash.
    assert any(s.get("with", {}).get("name") == ("mutants.out-${{ strategy.job-index }}" if job == "rust" else "mutants.out") for s in steps), steps
PY
# The python gate: a baseline file, mutmut's cached results kept (3.9 re-tests a mutant when
# the tests change), byte-order sorting, a failure both ways.
test -f m/py/tests/mutation-baseline.txt
test ! -e a/tests/mutation-baseline.txt
(lacks -q 'rm -rf mutants' m/just/python.just)
grep -qxF '    export LC_ALL=C' m/just/python.just
# shellcheck disable=SC2016 # a literal recipe line
grep -qxF '    [ -z "$new$gone" ]' m/just/python.just
# mutmut's output shows why the gate failed, and the diff recipe reuses the gate. ci.yml's
# python job runs both against a broken baseline and an untested function.
(lacks -q 'mutmut run.*/dev/null' m/just/python.just)
# shellcheck disable=SC2016 # a literal recipe line
grep -qF ' py-mutation $patterns' m/just/python.just
# Patterns reach mutmut as arguments, never pasted into the script: they come from file names.
# shellcheck disable=SC2016 # a literal recipe line
grep -qxF '    uv run mutmut run "$@"' m/just/python.just
(lacks -qF '{{ names }}' m/just/python.just)
# The per-change recipes: python maps the diff to functions with a script, rust and go use
# the tool's own diff mode, ts hands Stryker the changed source files (it has no diff mode).
test -f m/just/mutation_patterns.py
test ! -e a/just/mutation_patterns.py
grep -q '^py-mutation-diff base=' m/just/python.just
grep -q '^py-mutation-shard shard:' m/just/python.just
grep -qF -e '--orphans tests/mutation-baseline.txt' m/just/python.just
grep -q '^rs-mutation-shard shard:' m/just/rust.just
# CI chains recipes (`just rs-mutation rs-property`), so rs-mutation takes no parameter.
grep -q '^rs-mutation:$' m/just/rust.just
grep -q 'cd py$' m/just/python.just
grep -q -e '--in-diff' m/just/rust.just
grep -q -e '--relative=crates/lib' m/just/rust.just
grep -q -e 'unleash --diff' m/just/go.just
# Each diffs against where the branch split off, not main's tip, so a branch behind
# main does not mutate functions only main changed.
for f in python rust go ts; do grep -q 'git merge-base' "m/just/$f.just"; done
grep -q '^ts-mutation-diff base=' m/just/ts.just
grep -q 'cd web$' m/just/ts.just
grep -q '^just py-mutation-diff ' m/DEVELOPMENT.md
grep -q '^just ts-mutation-diff ' m/DEVELOPMENT.md
# mutation_patterns.py names only the changed methods, matches only_mutate and do_not_mutate as
# globs the way mutmut does, and skips a function mutmut makes no mutant for (a decorator).
mutdiff="$out/mutdiff"
# The helper's tests live in this repo, not in projects: they run against x's copy from x's
# environment, which has mutmut. Every test runs: none skips. Copies under ci-work keep the
# renders free of a lockfile or environment. m's locked environment runs the probe below.
test ! -e m/py/tests/test_mutation_patterns.py
test ! -e x/tests/test_mutation_patterns.py
mkdir "$out/ci-work" && cp -R m x "$out/ci-work/"
uv --directory "$out/ci-work/m/py" lock
MUTATION_PATTERNS="$out/ci-work/x/just/mutation_patterns.py" uv --directory "$out/ci-work/x" run pytest -p no:cacheprovider "$repo/scripts/test_mutation_patterns.py" | has -qE '^=+ [0-9]+ passed(, [0-9]+ warnings?)? in '
mutpy=$(uv --directory "$out/ci-work/m/py" run --locked python -c 'import sys; print(sys.executable)')
mkdir -p "$mutdiff/src/pkg" && cp m/just/mutation_patterns.py "$mutdiff/"
(
  cd "$mutdiff"
  printf '[tool.mutmut]\nsource_paths = ["src/pkg"]\nonly_mutate = ["src/pkg/*"]\ndo_not_mutate = ["*/b.py"]\n' >pyproject.toml
  printf 'def f():\n    return 1\n\n\nclass C:\n    def m(self):\n        return 1\n\n    def n(self):\n        return 1\n\n    @staticmethod\n    def s():\n        return 1\n\n\n@cache\ndef g():\n    return 1\n' >src/pkg/a.py
  cp src/pkg/a.py src/pkg/b.py
  git init -q && git add -A && git commit -qm base --no-verify
  sed -i 's/return 1/return 2/' src/pkg/b.py
  sed -i -e '7s/1/2/' -e '14s/1/2/' -e '19s/1/2/' src/pkg/a.py
  test "$("$mutpy" -I mutation_patterns.py --since HEAD 2>stderr.txt)" = "$(printf 'pkg.a.xǁCǁm__mutmut_*\npkg.a.xǁCǁs__mutmut_*')"
  test "$(cat stderr.txt)" = 'no mutants: pkg.a.x_g'
)
# just --list shows only the comment line directly above a recipe: a block of two or more
# lines there would show its last line alone, so the detail sits behind a blank line.
for f in m/justfile m/just/*.just; do
  (lacks -q 'multi-line doc comment' <(awk '/^#/ { n++; next } /^[{a-z]/ && /:/ && n > 1 { print "multi-line doc comment: " FILENAME ": " $0 } { n = 0 }' "$f"))
done
# property.yml names Go's FuzzAdd only when the project has the Go library (m does, x is Python only).
grep -q 'FuzzAdd' m/.github/workflows/property.yml
test -f x/.github/workflows/property.yml
(lacks -q 'FuzzAdd' x/.github/workflows/property.yml)
# go-mutation-diff reads the diff relative to go_dir, or gremlins finds no changed lines there.
grep -qF 'GIT_CONFIG_KEY_0=diff.relative' m/just/go.just
# property.yml: the same shape, running each stack's property or fuzz recipe.
test -f m/.github/workflows/property.yml
test ! -e a/.github/workflows/property.yml
uv run --no-project --with pyyaml python - <<'PY'
import yaml
wf = yaml.safe_load(open("m/.github/workflows/property.yml"))
assert set(wf["jobs"]) == {"python", "ts", "rust", "go", "notify"}, wf["jobs"].keys()
assert set(wf[True]) == {"schedule", "workflow_dispatch"}, wf[True]
assert wf["permissions"] == {"contents": "read"}, wf["permissions"]
n = wf["jobs"].pop("notify")
assert set(n["needs"]) == {"python", "ts", "rust", "go"}, n["needs"]
assert n["if"] == "always() && github.event_name == 'schedule' && (contains(needs.*.result, 'failure') || contains(needs.*.result, 'cancelled'))", n["if"]
assert n["permissions"] == {"issues": "write"}, n["permissions"]
assert all(j["timeout-minutes"] == 60 for j in wf["jobs"].values())
for job, recipe in (("python", "py-property"), ("ts", "ts-property"), ("rust", "rs-property"), ("go", "go-property")):
    assert any(s.get("run") == f"just {recipe}" for s in wf["jobs"][job]["steps"]), job
# go-property runs in go_dir, so the failing inputs land under it.
assert any(s.get("with", {}).get("path") == "svc/testdata/fuzz/" for s in wf["jobs"]["go"]["steps"])
steps = wf["jobs"]["go"]["steps"]
cache = next(s for s in steps if s.get("id") == "fuzz-corpus")
assert cache["uses"].startswith("actions/cache/restore@")
assert cache["with"]["path"] == "${{ steps.go-env.outputs.buildcache }}/fuzz"
assert cache["with"]["key"] == "go-fuzz-${{ runner.os }}-${{ github.run_id }}-${{ github.run_attempt }}"
assert cache["with"]["restore-keys"] == "go-fuzz-${{ runner.os }}-"
save = next(s for s in steps if s.get("uses", "").startswith("actions/cache/save@"))
assert save["with"] == {"path": cache["with"]["path"], "key": "${{ steps.fuzz-corpus.outputs.cache-primary-key }}"}
assert save["if"] == "github.ref == format('refs/heads/{0}', github.event.repository.default_branch)"
assert steps.index(cache) < next(i for i, s in enumerate(steps) if s.get("run") == "just go-property") < steps.index(save)
PY
for stack in py ts rs go; do
  grep -q "^just $stack-property " m/DEVELOPMENT.md
done
test -f m/py/tests/conftest.py
test ! -e k/tests/conftest.py
# Every local reusable workflow a render calls exists in it.
for answers in */.copier-answers.yml; do
  r=${answers%/.copier-answers.yml}
  [ -d "$r/.github/workflows" ] || continue
  while read -r called; do
    test -f "$r/$called" || {
      echo "check-render: $r calls $called, which it lacks" >&2
      exit 1
    }
  done < <(sed -n 's|^ *uses: \$/||p' "$r"/.github/workflows/*.yml)
done
# Rust workflows install the toolchain with rustup, not an action pinned to a moving `v1`
# tag: zizmor's ref-version-mismatch audit fails every time that tag moves.
(lacks -rq --include='*.yml' 'dtolnay/rust-toolchain' ./*/.github/workflows)
grep -qF -- '- run: rustup toolchain install stable --profile minimal --component clippy,rustfmt --no-self-update && rustup default stable' cb/.github/workflows/rust.yml
# shellcheck disable=SC2016 # literal $TARGET: the workflow step expands it
grep -qF -- '--target "$TARGET" --no-self-update' cb/.github/workflows/rust-release.yml
# The live extra (d): a registered marker that the default run deselects, a recipe that runs
# only those tests from the nested package, and a weekly workflow that reports its failures.
grep -qxF 'addopts = ["-ra", "--import-mode=importlib", "-m", "not live"]' d/pipe/pyproject.toml
grep -qF 'markers = ["live: ' d/pipe/pyproject.toml
grep -qF '@pytest.mark.live' d/pipe/tests/test_live.py
grep -qxF '    uv --directory pipe run --locked pytest -m live {{ args }}' d/just/python.just
(lacks -q 'not live' a/pyproject.toml)
(lacks -q '^py-live' a/just/python.just)
test ! -e a/tests/test_live.py
test ! -e a/.github/workflows/live.yml
uv run --no-project --with pyyaml python - <<'PY'
import yaml
wf = yaml.safe_load(open("d/.github/workflows/live.yml"))
assert set(wf[True]) == {"schedule", "workflow_dispatch"}, wf[True]
assert wf["permissions"] == {}, wf["permissions"]
assert set(wf["jobs"]) == {"python", "notify"}, wf["jobs"].keys()
assert wf["jobs"]["python"]["permissions"] == {"contents": "read"}
assert wf["jobs"]["python"]["steps"][-1]["run"] == "just py-live"
n = wf["jobs"]["notify"]
assert n["needs"] == ["python"] and n["uses"] == "$/.github/workflows/report-failure.yml", n
assert n["if"] == "always() && github.event_name == 'schedule' && (contains(needs.*.result, 'failure') || contains(needs.*.result, 'cancelled'))", n["if"]
assert n["permissions"] == {"issues": "write"}, n["permissions"]
PY
