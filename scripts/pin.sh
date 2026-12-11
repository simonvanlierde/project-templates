#!/usr/bin/env bash
# Prints the default of a copier.yml question without its quotes or comment: scripts/pin.sh node_version
# Exits 1 when the question has no default, so no caller goes on with an empty version.
set -euo pipefail
v=$(sed -n "/^$1:/,/^\$/s/^  default: [\"']\{0,1\}\([^\"' ]*\).*/\1/p" "$(dirname "$0")/../copier.yml")
[ -n "$v" ] || {
  echo "pin.sh: copier.yml has no default for $1" >&2
  exit 1
}
echo "$v"
