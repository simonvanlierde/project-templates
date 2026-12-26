#!/usr/bin/env bash
# Check release extraction, stable tag selection and the root ignore rules without rendering.
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
while IFS= read -r git_var; do unset "$git_var"; done < <(git rev-parse --local-env-vars)
scratch=$(mktemp -d "${TMPDIR:-/tmp}/template-release.XXXXXX")
trap 'rm -rf "$scratch"' EXIT
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null

git -c core.hooksPath=/dev/null init -q "$scratch/ignore"
cp "$root/.gitignore" "$scratch/ignore/.gitignore"
for path in .env .env.local .env.production.local; do
  git -C "$scratch/ignore" -c core.excludesFile=/dev/null check-ignore --no-index -q "$path"
done

cat >"$scratch/CHANGELOG.md" <<'MD'
## [1.0.0]
- see [docs]

[docs]: https://example.com
- second entry

[1.0.0]: https://example.com/releases/tag/v1.0.0
MD
notes=$(bash "$root/template/.github/scripts/release-notes.sh" 1.0.0 "$scratch/CHANGELOG.md")
grep -qx -- '- second entry' <<<"$notes"
grep -qxF '[docs]: https://example.com' <<<"$notes"
if grep -qF '[1.0.0]:' <<<"$notes"; then exit 1; fi

git -c core.hooksPath=/dev/null init -q --bare "$scratch/tags.git"
blob=$(printf '' | git --git-dir="$scratch/tags.git" hash-object -w --stdin)
for tag in v1.9.0 v2.0.0 v2.0.0-rc1; do
  git --git-dir="$scratch/tags.git" update-ref "refs/tags/$tag" "$blob"
done
workflow="$root/template/.github/workflows/copier-update.yml.jinja"
# The workflow's own tag listing, newest stable first: the update takes the first one that is a week old.
selection=$(sed -n 's/^ *tags=//p' "$workflow")
# shellcheck disable=SC2034 # the workflow selection below reads url through eval
url="$scratch/tags.git"
tags=$(eval "printf '%s\\n' $selection")
test "$tags" = "$(printf 'v2.0.0\nv1.9.0')"
git --git-dir="$scratch/tags.git" update-ref -d refs/tags/v2.0.0
git --git-dir="$scratch/tags.git" update-ref -d refs/tags/v1.9.0
tags=$(eval "printf '%s\\n' $selection")
test -z "$tags"

cat >"$scratch/CHANGELOG.md" <<'MD'
## [1.0.0]
- See [installation].

[installation]: https://example.com/install
[1.0.0]: https://example.com/releases/tag/v1.0.0
MD
notes=$(bash "$root/template/.github/scripts/release-notes.sh" 1.0.0 "$scratch/CHANGELOG.md")
grep -qxF '[installation]: https://example.com/install' <<<"$notes"

# tag-release.sh refuses a heading with no entries before it tags: the release workflow
# builds its notes from that section only after the tag is pushed.
(
  git init -q --bare -b main "$scratch/empty-origin.git"
  git init -q -b main "$scratch/empty"
  cd "$scratch/empty"
  printf '# Changelog\n\n## [1.0.0] - 2026-01-01\n\n## [0.9.0] - 2025-12-01\n\n- first\n' >CHANGELOG.md
  git remote add origin "$scratch/empty-origin.git"
  git add CHANGELOG.md
  git -c user.name='Marie Curie' -c user.email=curie@example.org commit -q -m 'chore: release 1.0.0'
  git push -q origin main
  log=$(bash "$root/template/.github/scripts/tag-release.sh" 1.0.0 2>&1) && exit 1
  test "$log" = 'CHANGELOG.md on origin/main has no 1.0.0 section with entries'
  test -z "$(git tag --list)"
)

# With no CHANGELOG.md on origin/main the refusal says the file is missing, not that its section is empty.
(
  git init -q --bare -b main "$scratch/nolog-origin.git"
  git init -q -b main "$scratch/nolog"
  cd "$scratch/nolog"
  printf 'hello\n' >README.md
  git remote add origin "$scratch/nolog-origin.git"
  git add README.md
  git -c user.name='Marie Curie' -c user.email=curie@example.org commit -q -m 'docs: add readme'
  git push -q origin main
  log=$(bash "$root/template/.github/scripts/tag-release.sh" 1.0.0 2>&1) && exit 1
  grep -qxF "can't read CHANGELOG.md on origin/main" <<<"$log"
  test -z "$(git tag --list)"
)

# Every **Breaking** entry under [Unreleased] needs a bullet under its "Upgrade steps:", since
# Breaking means a project must act. Counted, not matched: one bullet per Breaking entry.
upgrade_steps() {
  awk '/^## /{if (open) exit; open = $0 ~ /^## \[Unreleased\]/; next}
       open && /^Upgrade steps:/{steps = 1; next}
       open && /^### /{steps = 0}
       open && steps && /^- /{n++}
       open && !steps && /^- \*\*Breaking:?\*\*/{b++}
       END{if (b > n) {printf "CHANGELOG.md: %d Breaking entries under [Unreleased], %d upgrade steps\n", b, n; exit 1}}' "$1"
}
upgrade_steps "$root/CHANGELOG.md"
cat >"$scratch/CHANGELOG.md" <<'MD'
## [Unreleased]

Upgrade steps:

- Run `just repo-settings`.

### Changed

- **Breaking:** one.
- **Breaking:** two.

## [1.0.0]

- **Breaking:** an old one.
MD
if upgrade_steps "$scratch/CHANGELOG.md" >/dev/null; then exit 1; fi
