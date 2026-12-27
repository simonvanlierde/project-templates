#!/usr/bin/env bash
# Tests review-stamp.sh --check refusals in a scratch repo: a missing REV, a REV that is not
# a commit, and a stamp file an editor changed. Runs under bash 3.2 too.
# Usage: scripts/test-review-stamp.sh PATH/TO/review-stamp.sh
set -euo pipefail

script=$(cd "$(dirname "$1")" && pwd)/$(basename "$1")
# A scratch repo must not inherit a hook's GIT_DIR or index, or the user's git config.
for v in $(git rev-parse --local-env-vars); do unset "$v"; done
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null
export GIT_AUTHOR_NAME=ci GIT_AUTHOR_EMAIL=ci@example.com GIT_COMMITTER_NAME=ci GIT_COMMITTER_EMAIL=ci@example.com
work=$(mktemp -d "${TMPDIR:-/tmp}/review-stamp.XXXXXX")
trap 'rm -rf "$work"' EXIT
cd "$work"
git init -q
git config core.hooksPath /dev/null
mkdir .github
echo a >a.txt
git add a.txt
git commit -q -m init

# Runs the check and requires exit status $1 and stderr $2.
expect() {
  local want=$1 msg=$2 rc=0
  shift 2
  bash "$script" "$@" 2>err.txt || rc=$?
  [ "$rc" -eq "$want" ] && [ "$(cat err.txt)" = "$msg" ] || {
    echo "review-stamp.sh $*: exit $rc, wanted $want; stderr: $(cat err.txt)" >&2
    exit 1
  }
}

expect 2 'usage: review-stamp.sh --check REV' --check
expect 1 'nope is not a commit here' --check nope
expect 1 'no release review recorded: review the release, then run just review-stamp and merge it' --check HEAD
bash "$script" >.github/release-review
git add .github/release-review
git commit -q -m stamp
expect 0 '' --check HEAD
good=$(cat .github/release-review)
# The stamp may name the commit it hashed on a second line, and nothing after it.
both=$good$'\n'$(git rev-parse HEAD~1)
printf '%s\n' "$both" >.github/release-review
git commit -q -am 'name the commit'
expect 0 '' --check HEAD
for bad in "$good"$'\r' "$good  " "$both"$'\r' "$good"$'\n'"main" "$both"$'\n'"$good"; do
  printf '%s\n' "$bad" >.github/release-review
  git commit -q -am 'edit the stamp'
  expect 1 ".github/release-review at HEAD is not a hash line and a commit line (an editor may have added a CR or spaces): run just review-stamp and merge it" --check HEAD
done
# A stamp with no commit line names the tag before REV, not one on REV itself.
printf '%s\n' "$good" >.github/release-review
git commit -q -am 'an older stamp'
git tag v0.1.0
echo b >a.txt
git commit -q -am 'after the stamp'
git tag v0.2.0
expect 1 'the tree changed after the release review, and its stamp names no commit: review the whole release (git diff v0.1.0 HEAD) again, then run just review-stamp and merge it' --check HEAD
# One with a commit line names that commit, and how to get it.
stamped=$(git rev-parse HEAD)
printf '%s\n%s\n' "$(bash "$script")" "$stamped" >.github/release-review
git commit -q -am 'stamp'
expect 0 '' --check HEAD
echo c >a.txt
git commit -q -am 'after the stamp'
expect 1 "the tree changed after the release review: run git fetch origin $stamped, review git diff $stamped HEAD, then run just review-stamp and merge it" --check HEAD
echo "review-stamp.sh tests passed"
