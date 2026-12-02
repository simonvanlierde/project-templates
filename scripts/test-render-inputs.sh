#!/usr/bin/env bash
# Exercise the real render driver without running Copier or any stack checks.
set -euo pipefail

driver=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/check-render.sh
scratch=$(mktemp -d "${TMPDIR:-/tmp}/render-inputs.XXXXXX")
trap 'rm -rf "$scratch"' EXIT
cd "$scratch"
while IFS= read -r git_var; do unset "$git_var"; done < <(git rev-parse --local-env-vars)
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
git init -q
mkdir -p scripts/render template includes .github/workflows results
cp "$driver" scripts/check-render.sh
touch scripts/check-release-fixtures.sh .github/workflows/ci.yml .github/ci-copier-settings.yml copier.yml
cat >scripts/render/cases.sh <<'CASES'
d_args=()
printf '%s\n' "$render_tag" >"$out/tag"
CASES
cat >scripts/render/coverage.sh <<'COVERAGE'
test "$render_tag" = "$(cat "$out/tag")"
echo "coverage ran"
COVERAGE
printf 'original\n' >template/fixture
git -c core.hooksPath=/dev/null add -- scripts template .github copier.yml
git -c core.hooksPath=/dev/null -c user.name=Example -c user.email=example@example.org commit -qm fixture

bash scripts/check-render.sh "$scratch/results" cases >/dev/null
# Area-only runs must not touch the tag in use by a cases run in this worktree.
tag=check-render-$(printf %s "$PWD" | cksum | cut -d' ' -f1)
git tag "$tag"

echo unrelated >notes
bash scripts/check-render.sh "$scratch/results" coverage >run.log 2>&1
grep -qx 'coverage ran' run.log

echo changed >template/fixture
rc=0
bash scripts/check-render.sh "$scratch/results" coverage >run.log 2>&1 || rc=$?
test "$rc" -eq 2
grep -qF 'the template changed since' run.log
if grep -qx 'coverage ran' run.log; then
  echo 'stale renders reached a check' >&2
  exit 1
fi
git show-ref --verify --quiet "refs/tags/$tag"
