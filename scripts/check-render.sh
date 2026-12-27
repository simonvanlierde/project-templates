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
# Runs a command with its output held back, and prints that to stderr only if it fails:
# prek writes a failing hook's output to stdout.
quiet() {
  local log rc=0
  log=$(mktemp)
  "$@" >"$log" 2>&1 || rc=$?
  [ "$rc" -eq 0 ] || cat "$log" >&2
  rm -f "$log"
  return "$rc"
}
# The repo root, for the areas that cd away from it.
repo=$PWD
# The default of a version question in copier.yml.
pin() { "$repo/scripts/pin.sh" "$1"; }
# `cmd | grep -q` fails under pipefail when grep exits on its first match while cmd is still
# writing (SIGPIPE, exit 141). has reads all of stdin first: `cmd | has -qx line`.
has() {
  local s
  s=$(cat)
  grep "$@" <<<"$s"
}
# A Compose-only render: no Dockerfile anywhere, the compose workflow, no image workflow.
no_image() {
  test -z "$(find "$1" -name 'Dockerfile*' -not -path '*/.git/*')"
  test -f "$1/.github/workflows/compose.yml"
  test ! -e "$1/.github/workflows/docker.yml"
}

# A version ci.yml's env pins, for the tools the renders' audits run.
ci_pin() { sed -n "s/^ *$1: *//p" "$repo/.github/workflows/ci.yml"; }
# An audit tool missing here fails under CI and is skipped with a line locally.
missing() {
  if [ -n "${CI:-}" ]; then
    echo "check-render: $1 is not installed" >&2
    exit 1
  fi
  echo "check-render: $1 not installed, its checks skipped"
}
# No linter can parse the .jinja workflows, so the rendered ones are audited. zizmor runs
# offline without GH_TOKEN, as in a project's own hook. jactionlint checks what zizmor
# doesn't: unknown keys, bad `needs`, expression types, and shellcheck over every `run:`.
audit_workflows() {
  local r workflows=() zizmor=(uvx "zizmor@${ZIZMOR_VERSION:-$(ci_pin ZIZMOR_VERSION)}" -q "$@")
  if [ -n "${GH_TOKEN:-}" ]; then
    quiet "${zizmor[@]}"
  else
    ZIZMOR_OFFLINE=true quiet "${zizmor[@]}"
  fi
  if command -v jactionlint >/dev/null; then
    for r in "$@"; do workflows+=("$r"/.github/workflows/*.yml); done
    quiet env -u GH_TOKEN jactionlint "${workflows[@]}"
  else
    missing jactionlint
  fi
}
# The audit area audits the cases renders. A render another area adds beside them is
# audited after that area, once per run; a copy of a cases render, with its answers file
# unchanged, is not.
audited=
audit_added() {
  local answers r added=()
  [ -n "${cases_sums:-}" ] || cases_sums=$(cd "$out" && for r in $cases_entries; do
    [ ! -f "$r/.copier-answers.yml" ] || cksum <"$r/.copier-answers.yml"
  done)
  for answers in "$out"/*/.copier-answers.yml; do
    [ -e "$answers" ] || continue
    r=${answers%/.copier-answers.yml}
    r=${r##*/}
    if [[ $'\n'$cases_entries$'\n'$audited$'\n' == *$'\n'"$r"$'\n'* ]]; then continue; fi
    if [[ $'\n'$cases_sums$'\n' == *$'\n'"$(cksum <"$answers")"$'\n'* ]]; then continue; fi
    added+=("$r")
  done
  [ "${#added[@]}" -gt 0 ] || return 0
  echo "check-render: auditing the workflows of ${added[*]}"
  (cd "$out" && audit_workflows "${added[@]}")
  audited+=$'\n'$(printf '%s\n' "${added[@]}")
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

out=${1:?usage: scripts/check-render.sh OUT_DIR [AREA...]}
shift
# The checks live in scripts/render/, one file per area, run in this order. cases.sh renders
# first; every other area reads only the cases renders, so it runs alone, again on the same
# output, or in any group. Name areas to run only those: CI runs cases, then the rest in
# groups, each on a copy of the cases output. refusals.sh needs no cases run.
all_areas=(cases refusals coverage parse release ci stacks web site hooks recipes repo audit update)
[ "$#" -gt 0 ] || set -- "${all_areas[@]}"
requested=" $* "
for area in "$@"; do
  [[ " ${all_areas[*]} " == *" $area "* ]] || {
    echo "check-render: no area $area; the areas are ${all_areas[*]}" >&2
    exit 2
  }
done
if [[ $requested == *" cases "* ]]; then
  # A render into a previous run's tree keeps that run's project edits, and the hooks then fail.
  if [ -e "$out/a/.copier-answers.yml" ]; then
    echo "check-render: $out holds an earlier run; pass a new directory" >&2
    exit 2
  fi
elif [ "$requested" != " refusals " ] && [ ! -e "$out/.cases-vars" ]; then
  echo "check-render: $out holds no cases run; run the cases area into it first" >&2
  exit 2
fi
mkdir -p "$out"
# The commit identity for every scratch repo the checks make.
export GIT_AUTHOR_NAME=ci GIT_AUTHOR_EMAIL=ci@example.com GIT_COMMITTER_NAME=ci GIT_COMMITTER_EMAIL=ci@example.com
# The identity answers have no defaults. CI's settings file fills them, and
# replaces your own copier settings for this run.
export COPIER_SETTINGS_PATH=$PWD/.github/ci-copier-settings.yml
COPIER_VERSION=${COPIER_VERSION:-$(sed -n 's/^ *COPIER_VERSION: *//p' .github/workflows/ci.yml)}
PREK_VERSION=${PREK_VERSION:-$(sed -n 's/^ *PREK_VERSION: *//p' .github/workflows/ci.yml)}
# shellcheck disable=SC2034 # read in scripts/render/
copier_pin=$(pin copier_version)
# shellcheck disable=SC2034 # read in scripts/render/
howfairis_pin=$(pin howfairis_version)
# shellcheck disable=SC2034 # read in scripts/render/
copier=(uvx --exclude-newer "1 week" "copier${COPIER_VERSION:+@$COPIER_VERSION}" copy --defaults --overwrite)

render=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/render
if grep -nE '(^|[^|])\| *grep -[a-zA-Z]*q' "$render"/*.sh >&2; then
  echo "check-render: pipe into has, not grep -q (see has above)" >&2
  exit 1
fi

# The tree of the files the cases renders come from, uncommitted and untracked
# edits included. A cases run records it; a later area run refuses renders it would not
# make. A tree hash, not file times: CI unpacks the renders beside a fresh checkout.
inputs_tree() {
  local index objects
  index=$(mktemp -d)
  objects=$(git -C "$repo" rev-parse --path-format=absolute --git-common-dir)/objects
  mkdir "$index/objects"
  # New blobs and trees go to the temporary directory, not the shared object store.
  GIT_INDEX_FILE=$index/index GIT_OBJECT_DIRECTORY=$index/objects GIT_ALTERNATE_OBJECT_DIRECTORIES=$objects \
    git -C "$repo" add -A -- template includes copier.yml scripts/render/cases.sh .github/ci-copier-settings.yml
  GIT_INDEX_FILE=$index/index GIT_OBJECT_DIRECTORY=$index/objects GIT_ALTERNATE_OBJECT_DIRECTORIES=$objects \
    git -C "$repo" write-tree
  rm -rf "$index"
}
# A run that starts after cases reads the cases variables that later areas use.
if [[ $requested != *" cases "* ]] && [ -e "$out/.cases-vars" ]; then
  # shellcheck source=/dev/null # the cases run writes it, below
  source "$out/.cases-vars"
  # shellcheck disable=SC2154 # .cases-vars sets cases_tree
  if [ "${cases_tree:-}" != "$(inputs_tree)" ]; then
    echo "check-render: the template changed since $out was rendered; run the cases area into a new directory" >&2
    exit 2
  fi
  # Each run starts from what cases left: an earlier run's scratch files and renders go, so
  # an area runs again on the same output and never reads what another area made.
  # shellcheck disable=SC2154 # .cases-vars sets cases_entries
  for entry in "$out"/* "$out"/.[!.]*; do
    [ -e "$entry" ] || [ -L "$entry" ] || continue
    [[ $'\n'$cases_entries$'\n' == *$'\n'"${entry##*/}"$'\n'* ]] || rm -rf "$entry"
  done
else
  cases_tree=$(inputs_tree)
fi

# NOTE: a bare `! cmd` never trips set -e; the negated subshells in the areas do.
for area in "${all_areas[@]}"; do
  [[ $requested == *" $area "* ]] || continue
  case $area in
  cases | refusals | coverage | parse) cd "$repo" ;;
  *) cd "$out" ;;
  esac
  # shellcheck source=/dev/null # the area files lint on their own
  source "$render/$area.sh"
  if [ "$area" = cases ]; then
    cases_entries=$(ls -A "$out" && echo .cases-vars)
    declare -p cases_tree cases_entries >"$out/.cases-vars"
  fi
  # No area leaves an absolute link in a case render: `git add -A` commits it, and it
  # breaks once its target goes. A .venv is gitignored, and uv links its python absolutely.
  # shellcheck disable=SC2086 # one name per line, none with a space
  links=$(cd "$out" && [ -z "${cases_entries:-}" ] || find $cases_entries -type l -lname '/*' -not -path '*/.venv/*')
  [ -z "$links" ] || {
    echo "check-render: $area left absolute links in the case renders:" >&2
    echo "$links" >&2
    exit 1
  }
  case $area in
  cases | refusals | audit) ;;
  *) audit_added ;;
  esac
  echo "check-render: $area done at ${SECONDS}s"
done

echo "render checks passed: $*"
