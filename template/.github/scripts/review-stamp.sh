#!/usr/bin/env bash
# Print a hash of every file at REV but .github/release-review, which holds this hash for
# the commit the release review last covered. With --check, exit 1 unless the stamp at REV
# matches REV's hash: tag-release.sh and the release workflow both run that check, so a
# tag pushed by hand is refused too.
#
# A matching stamp proves only that no file changed since someone ran `just review-stamp`.
# It does not prove that anyone reviewed the release: whoever can commit can stamp.
# Usage: review-stamp.sh [REV]
#        review-stamp.sh --check REV
set -euo pipefail

stamp() {
  # quotePath set here, so a path outside ASCII hashes the same whatever the reviewer's git config says
  git -c core.quotePath=true ls-tree -r --full-tree "$1" | awk -F '\t' '$2 != ".github/release-review"' | git hash-object --stdin
}

if [ "${1:-}" != --check ]; then
  stamp "${1:-HEAD}"
  exit 0
fi

rev=${2:?usage: review-stamp.sh --check REV}
reviewed=$(git show "$rev:.github/release-review" 2>/dev/null) || {
  echo "no release review recorded: review the release, then run just review-stamp and merge it" >&2
  exit 1
}
current=$(stamp "$rev") || {
  echo "can't hash $rev for the release review check" >&2
  exit 1
}
[[ $reviewed == "$current" ]] && exit 0

# Name the commit to diff from. A shallow clone, as in a workflow, lacks the history for it.
since=
if [ "$(git rev-parse --is-shallow-repository)" = false ]; then
  since=$(git log -1 --format=%h "$rev" -- .github/release-review)
fi
if [ -z "$since" ]; then
  echo "the tree changed after the release review stamp: review the change, then run just review-stamp and merge it" >&2
  exit 1
fi
# A stamp squash-merged onto a main that moved meanwhile carries the other change in its
# own commit, so a diff from it would show nothing.
if [[ $(git show "$since:.github/release-review") != "$(stamp "$since")" ]]; then
  prev=$(git describe --tags --abbrev=0 --match 'v*' "$rev" 2>/dev/null) || prev=
  echo "the stamp commit $since also holds changes the review did not see: review the whole release${prev:+ (git diff $prev $rev)} again, then run just review-stamp and merge it" >&2
  exit 1
fi
echo "the tree changed after the release review: review git diff $since $rev, then run just review-stamp and merge it" >&2
exit 1
