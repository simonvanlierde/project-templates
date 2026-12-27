#!/usr/bin/env bash
# Print a hash of every file at REV but .github/release-review, which holds this hash and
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

[ "$#" -eq 2 ] || {
  echo "usage: review-stamp.sh --check REV" >&2
  exit 2
}
rev=$2
git rev-parse --quiet --verify "$rev^{commit}" >/dev/null || {
  echo "$rev is not a commit here" >&2
  exit 1
}
reviewed=$(git show "$rev:.github/release-review" 2>/dev/null) || {
  echo "no release review recorded: review the release, then run just review-stamp and merge it" >&2
  exit 1
}
# The hash, then the commit it hashed, as just review-stamp writes them. Object ids are SHA-1
# or SHA-256. An older stamp has no commit line.
id='[0-9a-f]{40}([0-9a-f]{24})?'
[[ $reviewed =~ ^$id($'\n'$id)?$ ]] || {
  echo ".github/release-review at $rev is not a hash line and a commit line (an editor may have added a CR or spaces): run just review-stamp and merge it" >&2
  exit 1
}
current=$(stamp "$rev") || {
  echo "can't hash $rev for the release review check" >&2
  exit 1
}
[[ $(sed -n 1p <<<"$reviewed") == "$current" ]] && exit 0

stamped=$(sed -n 2p <<<"$reviewed")
if [ -z "$stamped" ]; then
  # From the parent, since a release workflow checks a commit that already has the new tag.
  prev=$(git describe --tags --abbrev=0 --match 'v*' "$rev^" 2>/dev/null) || prev=
  echo "the tree changed after the release review, and its stamp names no commit: review the whole release${prev:+ (git diff $prev $rev)} again, then run just review-stamp and merge it" >&2
  exit 1
fi
# A squash merge leaves that commit off main, so a fresh clone has to fetch it by id.
echo "the tree changed after the release review: run git fetch origin $stamped, review git diff $stamped $rev, then run just review-stamp and merge it" >&2
exit 1
