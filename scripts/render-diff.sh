#!/usr/bin/env bash
# Replays every stored answers set at BASE_REF and at HEAD (uncommitted edits included) and
# diffs the two trees. Exit 0: byte-identical renders apart from the answers file's
# _commit and _src_path lines. Exit 1: they differ (diff on stdout). Exit 2: usage or render error.
# Run from the repo root: render-diff.sh BASE_REF OUT [ANSWERS_DIR]
# ANSWERS_DIR is a pristine cases output (scripts/check-render.sh DIR cases); without it, the
# cases area runs first into OUT/cases.
set -euo pipefail
usage() {
  echo "usage: render-diff.sh BASE_REF OUT [ANSWERS_DIR]${1:+: $1}" >&2
  exit 2
}
[ $# -ge 2 ] || usage
base_ref=$1
out=$2
answers_dir=${3:-}
repo=$PWD
base_sha=$(git rev-parse --verify -q "$base_ref^{commit}") || usage "no commit named $base_ref"
[ ! -e "$out/base" ] || {
  echo "render-diff: $out holds an earlier run; pass a new directory" >&2
  exit 2
}
mkdir -p "$out/base" "$out/head" "$out/logs"
if [ -z "$answers_dir" ]; then
  scripts/check-render.sh "$out/cases" cases >"$out/logs/cases.log" 2>&1 || {
    echo "render-diff: cases run failed, see $out/logs/cases.log" >&2
    exit 2
  }
  answers_dir=$out/cases
fi
export COPIER_SETTINGS_PATH=$repo/.github/ci-copier-settings.yml
copier_version=$(sed -n 's/^ *COPIER_VERSION: *//p' .github/workflows/ci.yml)
export repo copier_version out
# One render: SIDE REF CASE ANSWERS_FILE. A full SHA is a ref copier accepts; HEAD adds dirty edits.
render_one() {
  uvx --quiet --exclude-newer "1 week" "copier@$copier_version" copy --defaults --overwrite --quiet \
    --data-file "$4" --vcs-ref="$2" "$repo" "$out/$1/$3" >"$out/logs/$1-$3.log" 2>&1 ||
    {
      echo "render-diff: $1 render of $3 failed, see $out/logs/$1-$3.log" >&2
      return 255
    }
}
export -f render_one
sets=("$answers_dir"/*/.copier-answers.yml)
# A cases output holds 55 sets; fewer means the wrong directory. RENDER_DIFF_MIN lowers it for a self-test.
[ -e "${sets[0]}" ] && [ "${#sets[@]}" -ge "${RENDER_DIFF_MIN:-20}" ] || {
  echo "render-diff: only ${#sets[@]} answers sets in $answers_dir" >&2
  exit 2
}
n=${#sets[@]}
for answers in "${sets[@]}"; do
  case=${answers%/.copier-answers.yml}
  case=${case##*/}
  printf '%s\0%s\0%s\0%s\0' base "$base_sha" "$case" "$answers"
  printf '%s\0%s\0%s\0%s\0' head HEAD "$case" "$answers"
done | xargs -0 -n4 -P "$(nproc)" bash -c 'render_one "$@"' _ || exit 2
echo "render-diff: $n answers sets rendered at $base_sha and HEAD" >&2
# A replay's _commit names the ref, and _src_path turns into the canonical URL when that
# ref is a tag: both differ between two refs by design.
diff -r -I '^_commit: ' -I '^_src_path: ' "$out/base" "$out/head"
