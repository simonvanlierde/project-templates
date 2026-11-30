#!/usr/bin/env bash
# Renders the answer combinations that CI's stack jobs skip, and checks that each
# conditional file landed. Run from the repo root: scripts/check-render.sh "$(mktemp -d)"
#
# Renders HEAD plus uncommitted edits (--vcs-ref=HEAD). COPIER_VERSION pins
# copier; unset, it is the version ci.yml pins.
set -euo pipefail
# A bare test or grep below fails silently under set -e; say which line tripped.
trap 'echo "check-render: failed at ${BASH_SOURCE[0]}:$LINENO" >&2' ERR
# A negated grep passes when the file is missing (grep exits 2). lacks passes only on exit 1, no match.
lacks() {
  local rc=0
  grep -q "$@" || rc=$?
  [ "$rc" -eq 1 ]
}
# A Compose-only render: no Dockerfile anywhere, the compose workflow, no image workflow.
no_image() {
  test -z "$(find "$1" -name 'Dockerfile*' -not -path '*/.git/*')"
  test -f "$1/.github/workflows/compose.yml"
  test ! -e "$1/.github/workflows/docker.yml"
}

# Independent renders run in parallel, one per core: `bg cmd...` starts one, `bg_wait`
# waits for all and fails if any failed. A failing job prints its own message.
# Count assigned CPUs without OpenMP overrides. macOS falls back to online CPUs.
bg_limit=$(
  unset OMP_NUM_THREADS OMP_THREAD_LIMIT
  nproc 2>/dev/null || getconf _NPROCESSORS_ONLN
)
bg_pids=()
bg() {
  # Not wait -n: it also returns for jobs the area files start, such as the site servers.
  while [ "$(jobs -rp | wc -l)" -ge "$bg_limit" ]; do sleep 0.1; done
  "$@" &
  bg_pids+=("$!")
}
bg_wait() {
  local pid failed=0
  for pid in "${bg_pids[@]}"; do wait "$pid" || failed=1; done
  bg_pids=()
  [ "$failed" -eq 0 ] || {
    echo "check-render: a parallel check failed; its message is above" >&2
    exit 1
  }
}

bash scripts/check-release-fixtures.sh

# Windows git cannot write a path over 260 characters. On the runner, the checkout root
# takes about 40 of them and copier's clone of the template, in %TEMP%, about 67:
# keep every tracked path at 190 or under.
long=$(git ls-files | awk 'length($0) > 190')
if [ -n "$long" ]; then
  echo "check-render: paths too long for a Windows checkout:" >&2
  echo "$long" >&2
  exit 1
fi

# Copier ignores a data-file key it has no question for, so a misspelt preset key
# would fail nothing: every key must be a top-level question in copier.yml.
for f in presets/*.yml; do
  while read -r k; do
    # copier.yml's own _settings are top-level keys too, but a preset sets answers only.
    if [[ $k == _* ]] || ! grep -qx "$k:" copier.yml; then
      echo "check-render: $f sets $k, which is not a question" >&2
      exit 1
    fi
  done < <(sed -n 's/^\([A-Za-z_][A-Za-z_0-9]*\):.*/\1/p' "$f")
done

out=${1:?usage: scripts/check-render.sh OUT_DIR}
# A render into a previous run's tree keeps that run's project edits, and the hooks then fail.
if [ -e "$out/a/.copier-answers.yml" ]; then
  echo "check-render: $out holds an earlier run; pass a new directory" >&2
  exit 2
fi
# The identity answers have no defaults. CI's settings file fills them, and
# replaces your own copier settings for this run.
export COPIER_SETTINGS_PATH=$PWD/.github/ci-copier-settings.yml
COPIER_VERSION=${COPIER_VERSION:-$(sed -n 's/^ *COPIER_VERSION: *//p' .github/workflows/ci.yml)}
PREK_VERSION=${PREK_VERSION:-$(sed -n 's/^ *PREK_VERSION: *//p' .github/workflows/ci.yml)}
# shellcheck disable=SC2034 # read in scripts/render/
copier_pin=$(sed -n '/^copier_version:/,/^$/s/^  default: //p' copier.yml)
# shellcheck disable=SC2034 # read in scripts/render/
howfairis_pin=$(sed -n '/^howfairis_version:/,/^$/s/^  default: \([^ ]*\).*/\1/p' copier.yml)
# shellcheck disable=SC2034 # read in scripts/render/
copier=(uvx "copier${COPIER_VERSION:+@$COPIER_VERSION}" copy --defaults --overwrite)

# The checks live in scripts/render/, one file per area, sourced in this order. Each
# file's checks may read state an earlier one left: cases.sh renders first, and later
# files re-render d, render n and edit renders in place, so keep the order.
render=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/render

# A throwaway local tag on HEAD stands in for a release, for render e. Worktrees share
# tags, so each worktree gets its own name and runs in two worktrees don't collide. The
# trap uses -C because the checks cd out of the repo. The -f on `git tag` covers a killed
# run that left the tag behind.
repo=$PWD
render_tag=check-render-$(printf %s "$repo" | cksum | cut -d' ' -f1)
trap 'git -C "$repo" tag -d "$render_tag" >/dev/null 2>&1 || true' EXIT
git tag -f "$render_tag" >/dev/null

for area in cases parse; do
  # shellcheck source=/dev/null # the area files lint on their own
  source "$render/$area.sh"
  echo "check-render: $area done at ${SECONDS}s"
done

# NOTE: a bare `! cmd` never trips set -e; the negated subshells below do.
cd "$out"
for area in release ci stacks web site hooks recipes repo update; do
  # shellcheck source=/dev/null
  source "$render/$area.sh"
  echo "check-render: $area done at ${SECONDS}s"
done

echo "all render checks passed"
