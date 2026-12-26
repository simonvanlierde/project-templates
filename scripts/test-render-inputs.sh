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
cp "$driver" "${driver%/check-render.sh}/pin.sh" scripts/
touch scripts/check-release-fixtures.sh .github/workflows/ci.yml .github/ci-copier-settings.yml
# The driver reads these pins, and pin.sh fails on a missing one.
printf '%s:\n  default: 1.0.0\n\n' copier_version howfairis_version >copier.yml
cat >scripts/render/cases.sh <<'CASES'
git -C "$repo" tag -l 'check-render*' >"$out/tags"
CASES
cat >scripts/render/coverage.sh <<'COVERAGE'
echo "coverage ran"
COVERAGE
printf 'original\n' >template/fixture
git -c core.hooksPath=/dev/null add -- scripts template .github copier.yml
git -c core.hooksPath=/dev/null -c user.name=Example -c user.email=example@example.org commit -qm fixture

bash scripts/check-render.sh "$scratch/results" cases >/dev/null
# The driver puts no tag in the repo, where a pruning `git fetch` could delete it mid-run.
test ! -s results/tags
test -z "$(git tag -l 'check-render*')"

echo unrelated >notes
bash scripts/check-render.sh "$scratch/results" coverage >run.log 2>&1
grep -qx 'coverage ran' run.log
# A later run removes what an earlier one left beside the cases output, and keeps that output.
touch results/leftover
bash scripts/check-render.sh "$scratch/results" coverage >/dev/null
test ! -e results/leftover
test -e results/tags

echo changed >template/fixture
rc=0
bash scripts/check-render.sh "$scratch/results" coverage >run.log 2>&1 || rc=$?
test "$rc" -eq 2
grep -qF 'the template changed since' run.log
if grep -qx 'coverage ran' run.log; then
  echo 'stale renders reached a check' >&2
  exit 1
fi

# Every area runs in CI: the render-checks groups and the cases and refusals jobs name each once.
ci=${driver%/scripts/check-render.sh}/.github/workflows/ci.yml
ci_areas=$({
  sed -n 's/^ *areas: //p' "$ci"
  sed -n 's|^ *run: scripts/check-render.sh "[^"]*" \([a-z]*\)$|\1|p' "$ci"
} | tr ' ' '\n' | sort)
all_areas=$(sed -n 's/^all_areas=(\(.*\))$/\1/p' "$driver" | tr ' ' '\n' | sort)
[ "$ci_areas" = "$all_areas" ] || {
  echo "ci.yml runs other areas than all_areas in check-render.sh (< ci.yml, > all_areas):" >&2
  diff <(echo "$ci_areas") <(echo "$all_areas") >&2
  exit 1
}
