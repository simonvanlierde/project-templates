# shellcheck shell=bash
# shellcheck disable=SC2154,SC2164 # check-render.sh sets out, repo, copier and set -e
# Release: README links, the changelog, `just release`, citesync bumps and the tag checks.

# kind=research adds two dirs. Publishing off removes both release workflows.
test -f a/data/README.md
test -f a/notebooks/.gitkeep
test ! -e a/.github/workflows/python-release.yml
test ! -e a/.github/workflows/ts-release.yml
# The release body is the CHANGELOG section of the tag. The last version before the
# link references is the edge case: its section must not swallow them.
test -f a/.github/workflows/release.yml
# Release steps are for the maintainer: the README and CONTRIBUTING have none, and
# DEVELOPMENT.md points to the template docs for them.
for r in a c m; do (lacks -q 'Releasing' "$r/README.md"); done
# shellcheck disable=SC2016 # literal backticks in the rendered text
grep -q '`just release X.Y.Z`' c/DEVELOPMENT.md
# shellcheck disable=SC2016 # literal backticks in the rendered text
(lacks -q '`just release X.Y.Z`' c/.github/CONTRIBUTING.md)
# just release refuses a version the manifests do not carry, so the bump comes first.
# shellcheck disable=SC2016 # literal backticks in the rendered text
grep -qF 'Set the version in `api/pyproject.toml`, `crates/cli/Cargo.toml` and `apps/web/package.json`' c/DEVELOPMENT.md
# PyPI and npm render the README as the package page, so its links must not be relative.
# A link may start with http, # or {; anything else is a repo path that is dead there.
for f in c/README.md c/api/README.md k/README.md m/README.md t/README.md; do
  (lacks -E '\]\([^h#]' "$f")
done
grep -qF '](https://github.com/example-org/mono-me/blob/main/README.md)' c/api/README.md
grep -qF '](https://github.com/example-org/mono-me/blob/main/DEVELOPMENT.md)' c/README.md
grep -qF '](.github/workflows/)' c/DEVELOPMENT.md
# Without publishing, the README keeps its relative links.
grep -qF '](LICENSE)' d/README.md
test -x a/.github/scripts/release-notes.sh
test -x a/.github/scripts/tag-release.sh
test -x a/.github/scripts/review-stamp.sh
# Every workflow that runs on a tag, this repo's own included, checks the tag signature,
# and each signature check is directly followed by the review stamp check under
# the same if, neither allowed to continue on error, so a tag pushed without
# tag-release.sh publishes nothing.
uv run --no-project --with pyyaml python - ./*/.github/workflows/*.yml "$repo"/.github/workflows/*.yml <<'PYTEST'
import sys

import yaml

checked = 0
for path in sys.argv[1:]:
    workflow = yaml.safe_load(open(path))
    on = workflow.get(True, workflow.get("on"))  # YAML 1.1 reads a bare on: as true
    on = {on: None} if isinstance(on, str) else dict.fromkeys(on) if isinstance(on, list) else on
    # GitHub skips tags only for a push filtered by branch with no tag filter.
    push = on.get("push", False)
    filters = push.keys() if isinstance(push, dict) else set()
    branch_only = {"branches", "branches-ignore"} & filters and not {"tags", "tags-ignore"} & filters
    on_tag = "release" in on or "workflow_run" in on or (push is not False and not branch_only)
    signed = 0
    for name, job in workflow["jobs"].items():
        steps = job.get("steps", [])
        for i, step in enumerate(steps):
            if 'scripts/verify-tag.sh"' not in step.get("run", ""):
                continue
            signed += 1
            assert "continue-on-error" not in job, (path, name, "job continue-on-error")
            assert "continue-on-error" not in step, (path, name, "verify-tag.sh continue-on-error")
            stamp = [
                later
                for later in steps[i + 1 : i + 2]
                if 'scripts/review-stamp.sh" --check "$GITHUB_SHA"' in later.get("run", "")
                and later.get("if") == step.get("if")
                and "continue-on-error" not in later
            ]
            assert stamp, (path, name, "verify-tag.sh not directly followed by review-stamp.sh --check under the same if")
    assert signed or not on_tag, (path, "runs on a tag but never runs verify-tag.sh")
    checked += signed
assert checked, "no workflow runs verify-tag.sh"
PYTEST
bash "$repo/scripts/test-review-stamp.sh" a/.github/scripts/review-stamp.sh >/dev/null
grep -q 'scripts/tag-release.sh' a/justfile
cat >"$out/sample-changelog.md" <<'MD'
# Changelog

## [Unreleased]

- not shipped

## [1.1.0] - 2026-02-01

### Added

- new thing

## [1.0.0] - 2026-01-01

- first release

[Unreleased]: https://example.com/compare/v1.1.0...HEAD
[1.1.0]: https://example.com/compare/v1.0.0...v1.1.0
[1.0.0]: https://example.com/releases/tag/v1.0.0
MD
notes=a/.github/scripts/release-notes.sh
test "$("$notes" v1.1.0 "$out/sample-changelog.md" | grep -c .)" = 2
"$notes" 1.1.0 "$out/sample-changelog.md" | has -qx -- '- new thing'
test "$("$notes" 1.0.0 "$out/sample-changelog.md")" = $'\n- first release'
(! "$notes" 2.0.0 "$out/sample-changelog.md" 2>/dev/null)
(! "$notes" 1.0 "$out/sample-changelog.md" 2>/dev/null)
# A project that publishes nowhere still refuses a release whose manifests name another
# version, before it reads git or changes a file. a has Python and Rust at 0.1.0.
cp -R a "$out/a-rel"
(
  cd "$out/a-rel"
  (! just release 0.2.0 >release.log 2>&1)
  grep -qxF 'pyproject.toml is not at 0.2.0' release.log
  sed -i 's/^version = "0.1.0"$/version = "0.2.0"/' pyproject.toml
  (! just release 0.2.0 >release.log 2>&1)
  grep -qxF 'Cargo.toml is not at 0.2.0' release.log
)
rm -rf "$out/a-rel"
# just release: the first run cuts the changelog, the second signs and pushes the tag.
# The key is made here and the remote is a local bare repo; the host's git config and
# keys are not read.
rel=$out/rel
mkdir "$rel"
ssh-keygen -q -t ed25519 -N '' -f "$rel/key"
# A citable project's recipe runs the citesync hook through `prek`; CI has only uvx.
# The shim stays on PATH for the rest of the run, at the version CI pins.
mkdir "$rel/bin"
printf '#!/bin/sh\nexec uvx -q prek%s "$@"\n' "${PREK_VERSION:+@$PREK_VERSION}" >"$rel/bin/prek"
chmod +x "$rel/bin/prek"
PATH=$rel/bin:$PATH
git init -q --bare -b main "$rel/origin.git"
cp -R k "$rel/w"
(
  # shellcheck disable=SC2030 # only this subshell reads it
  export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null
  # The identity comes from the repo's git config, signed by the key above.
  unset GIT_AUTHOR_NAME GIT_AUTHOR_EMAIL GIT_COMMITTER_NAME GIT_COMMITTER_EMAIL
  # k keeps a placeholder CITATION.cff that citesync cannot read; c's case below runs it.
  export SKIP=citesync
  cd "$rel/w"
  git init -q -b main
  git remote add origin "$rel/origin.git"
  git config user.name 'Marie Curie'
  git config user.email curie@example.org
  git config gpg.format ssh
  git config user.signingkey "$rel/key.pub"
  # The release check reads the key from .github/allowed_signers on origin/main, with the
  # command that file's comment gives. The file as rendered is kept for a case below.
  cp .github/allowed_signers "$rel/rendered_signers"
  echo "$(git config user.email) namespaces=\"git\" $(cat "$(git config --type=path user.signingkey | sed 's/\.pub$//').pub")" >>.github/allowed_signers
  git add -A
  git commit -q -s -m 'chore: init'
  git push -q origin main
  (! just release 'not a version' >release.log 2>&1)
  grep -qxF 'not a version: not a version' release.log
  # An empty [Unreleased] and a manifest at another version both refuse, changing nothing.
  (! just release 0.1.0 >release.log 2>&1)
  grep -qxF '[Unreleased] has no entries to release' release.log
  (! just release 0.2.0 >release.log 2>&1)
  grep -qxF 'pyproject.toml is not at 0.2.0' release.log
  # A hand-written heading with no date is refused, not cut into a second 0.1.0 section.
  cp CHANGELOG.md "$rel/changelog"
  sed -i 's/^## \[Unreleased\]$/&\n\n- later thing\n\n## [0.1.0]\n\n- first thing/' CHANGELOG.md
  (! just release 0.1.0 >release.log 2>&1)
  grep -qxF 'CHANGELOG.md already has a 0.1.0 heading without a date: move its entries under [Unreleased], delete it, then run this again' release.log
  test "$(grep -c '^## \[0.1.0\]' CHANGELOG.md)" -eq 1
  cp "$rel/changelog" CHANGELOG.md
  rm release.log
  git diff --quiet
  sed -i 's/^## \[Unreleased\]$/&\n\n- first thing/' CHANGELOG.md
  git commit -q -s -am 'docs: add entry'
  just release 0.1.0 >/dev/null
  grep -qx '## \[0.1.0\] - [0-9-]*' CHANGELOG.md
  grep -qx '\[Unreleased\]: https://github.com/example-org/adopt-me/compare/v0.1.0...HEAD' CHANGELOG.md
  (! git rev-parse --verify -q v0.1.0 >/dev/null)
  # Repeating preparation before merge must not duplicate the changelog or commit.
  prepared=$(git rev-parse HEAD)
  just release 0.1.0 >/dev/null
  test "$(git rev-parse HEAD)" = "$prepared"
  test "$(grep -c '^## \[0.1.0\] - ' CHANGELOG.md)" -eq 1
  test "$(grep -c '^\[0.1.0\]:' CHANGELOG.md)" -eq 1
  git push -q origin main
  # The tag step refuses a main with no review stamp, and one that changed after it.
  (! just release 0.1.0 >release.log 2>&1)
  grep -qxF 'no release review recorded: review the release, then run just review-stamp and merge it' release.log
  echo 'notes' >'café notes.txt'
  git add 'café notes.txt'
  git commit -q -s -m 'docs: add notes'
  git push -q origin main
  # The stamp records the commit it hashed, so the refusal names only the changes since.
  stamped=$(git rev-parse HEAD)
  just review-stamp >/dev/null
  test "$(sed -n 2p .github/release-review)" = "$stamped"
  echo '# after the review' >>README.md
  git commit -q -s -am 'docs: change after the review'
  git push -q origin main
  (! just release 0.1.0 >release.log 2>&1)
  grep -qxF "the tree changed after the release review: run git fetch origin $stamped, review git diff $stamped $(git rev-parse HEAD), then run just review-stamp and merge it" release.log
  # The release workflow runs the same check on its shallow checkout of a tag pushed by hand.
  rm -rf "$rel/shallow"
  git clone -q --depth 1 "file://$rel/origin.git" "$rel/shallow"
  (cd "$rel/shallow" && ! .github/scripts/review-stamp.sh --check HEAD) >release.log 2>&1
  grep -qxF "the tree changed after the release review: run git fetch origin $stamped, review git diff $stamped HEAD, then run just review-stamp and merge it" release.log
  # A stamp squash-merged onto a main that moved carries the other change in its own
  # commit, which the diff from the stamped commit shows.
  stamped=$(git rev-parse HEAD)
  printf '%s\n%s\n' "$(.github/scripts/review-stamp.sh)" "$stamped" >.github/release-review
  echo '# merged beside the stamp' >>README.md
  git commit -q -s -am 'chore: record the release review (#2)'
  git push -q origin main
  (! just release 0.1.0 >release.log 2>&1)
  grep -qxF "the tree changed after the release review: run git fetch origin $stamped, review git diff $stamped $(git rev-parse HEAD), then run just review-stamp and merge it" release.log
  # A stamp made before it recorded its commit names no diff to review.
  .github/scripts/review-stamp.sh HEAD~1 >.github/release-review
  git commit -q -s -am 'chore: record the release review'
  git push -q origin main
  (! just release 0.1.0 >release.log 2>&1)
  grep -qxF "the tree changed after the release review, and its stamp names no commit: review the whole release again, then run just review-stamp and merge it" release.log
  just review-stamp >/dev/null
  # A stamp the check refuses is written again, also when its hash still matches.
  printf '%s\nmain\n' "$(sed -n 1p .github/release-review)" >.github/release-review
  git commit -q -s -am 'docs: edit the stamp'
  (! .github/scripts/review-stamp.sh --check HEAD 2>/dev/null)
  just review-stamp >/dev/null
  .github/scripts/review-stamp.sh --check HEAD
  git push -q origin main
  rm -rf "$rel/shallow"
  git clone -q --depth 1 "file://$rel/origin.git" "$rel/shallow"
  (cd "$rel/shallow" && .github/scripts/review-stamp.sh --check HEAD)
  rm -rf "$rel/shallow"
  # A commit that changes only the stamp's own file, or nothing, keeps the stamp valid.
  test "$(.github/scripts/review-stamp.sh)" = "$(.github/scripts/review-stamp.sh HEAD~1)"
  # A path outside ASCII hashes the same whatever core.quotePath says.
  test "$(GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=core.quotePath GIT_CONFIG_VALUE_0=false .github/scripts/review-stamp.sh)" = "$(.github/scripts/review-stamp.sh)"
  # A stamp that already matches commits nothing.
  stamp_head=$(git rev-parse HEAD)
  test "$(just review-stamp 2>/dev/null)" = 'The release review stamp already matches HEAD: nothing to commit'
  test "$(git rev-parse HEAD)" = "$stamp_head"
  just release 0.1.0 >/dev/null
  test "$(git cat-file -t v0.1.0)" = tag
  test "$(git -C "$rel/origin.git" rev-parse 'v0.1.0^{commit}')" = "$(git rev-parse HEAD)"
  .github/scripts/release-notes.sh v0.1.0 CHANGELOG.md >/dev/null
  # The tag step refuses a bad version, a version with no changelog section, and a HEAD
  # that is not origin/main.
  (! .github/scripts/tag-release.sh 1.2 >release.log 2>&1)
  grep -qxF 'not a version: 1.2' release.log
  (! .github/scripts/tag-release.sh 9.9.9 >release.log 2>&1)
  grep -qxF 'CHANGELOG.md on origin/main has no 9.9.9 section with entries' release.log
  # The manifest checks read the working tree, so an uncommitted edit refuses too.
  echo '# local edit' >>README.md
  (! .github/scripts/tag-release.sh 0.1.0 >release.log 2>&1)
  grep -qF 'uncommitted changes to tracked files' release.log
  git checkout -q README.md
  git commit -q -s --allow-empty -m 'chore: local only'
  (! just release 0.1.0 >release.log 2>&1)
  grep -q 'HEAD is not origin/main' release.log
  # verify-tag.sh, which every release workflow runs, refuses a lightweight tag and a tag
  # signed with a key that is not in .github/allowed_signers on origin/main. Adding the
  # key to the tagged commit's own copy of the file counts for nothing. In the run a tag
  # push starts, the tag must still mark the commit being built.
  .github/scripts/verify-tag.sh v0.1.0 origin/main 2>/dev/null
  # --fetch brings the tag back from origin, as in a workflow whose checkout lacks it.
  git tag -d v0.1.0 >/dev/null
  .github/scripts/verify-tag.sh --fetch v0.1.0 origin/main 2>/dev/null
  (! .github/scripts/verify-tag.sh --fetch v0.1.0 main >release.log 2>&1)
  grep -qxF -- '--fetch needs origin/BRANCH, not main' release.log
  (! GITHUB_REF=refs/tags/v0.1.0 GITHUB_SHA=0000000000000000000000000000000000000000 .github/scripts/verify-tag.sh v0.1.0 origin/main >release.log 2>&1)
  grep -qxF 'v0.1.0 moved after this run started: it no longer marks 0000000000000000000000000000000000000000' release.log
  # A ref renamed to point at an older signed tag object, and an unsigned annotated tag.
  git update-ref refs/tags/v9.9.9 "$(git rev-parse refs/tags/v0.1.0)"
  (! .github/scripts/verify-tag.sh v9.9.9 origin/main >release.log 2>&1)
  grep -qxF 'refs/tags/v9.9.9 points at a tag object made for another name' release.log
  git tag -d v9.9.9 >/dev/null
  # A tag that does not exist, and a ref without the signers file, each get a plain message.
  (! .github/scripts/verify-tag.sh v8.8.8 origin/main >release.log 2>&1)
  grep -qxF 'v8.8.8 does not exist here: fetch it, or pass --fetch' release.log
  (! .github/scripts/verify-tag.sh v0.1.0 4b825dc642cb6eb9a060e54bf8d69288fb56ca3 >release.log 2>&1)
  grep -qxF '4b825dc642cb6eb9a060e54bf8d69288fb56ca3 has no .github/allowed_signers' release.log
  git tag --no-sign -a -m plain plain
  (! .github/scripts/verify-tag.sh plain origin/main >release.log 2>&1)
  grep -qF 'plain has no SSH signature' release.log
  # The file as rendered lists no key, so a release before you add yours refuses.
  git checkout -q -b rendered
  cp "$rel/rendered_signers" .github/allowed_signers
  git commit -q -s -am 'chore: no keys'
  (! .github/scripts/verify-tag.sh v0.1.0 rendered >release.log 2>&1)
  grep -qxF 'v0.1.0 is not signed with a key in .github/allowed_signers on rendered.' release.log
  git checkout -q main
  git tag light
  (! .github/scripts/verify-tag.sh light origin/main >release.log 2>&1)
  grep -qxF 'light is a lightweight tag; make it with .github/scripts/tag-release.sh' release.log
  ssh-keygen -q -t ed25519 -N '' -f "$rel/other"
  echo "mallory@example.org namespaces=\"git\" $(cat "$rel/other.pub")" >>.github/allowed_signers
  git commit -q -s -am 'chore: trust another key'
  git -c user.signingkey="$rel/other.pub" tag -s -m other other
  git -c gpg.ssh.allowedSignersFile=.github/allowed_signers verify-tag other 2>/dev/null
  (! .github/scripts/verify-tag.sh other origin/main >release.log 2>&1)
  grep -qxF 'other is not signed with a key in .github/allowed_signers on origin/main.' release.log
  # tag-release.sh refuses the same tag before the push and deletes the tag it made.
  git reset -q --hard origin/main
  git tag -d v0.1.0 >/dev/null
  git config user.signingkey "$rel/other.pub"
  (! .github/scripts/tag-release.sh 0.1.0 >release.log 2>&1)
  grep -qxF 'v0.1.0 is not signed with a key in .github/allowed_signers on origin/main.' release.log
  (! git rev-parse -q --verify refs/tags/v0.1.0 >/dev/null)
  # A refused tag that was already here stays, and the message says how to delete it.
  git tag -s -m v0.1.0 v0.1.0
  (! .github/scripts/tag-release.sh 0.1.0 >release.log 2>&1)
  grep -qxF 'the refused tag v0.1.0 was already here; delete it, then run this again: git tag -d v0.1.0' release.log
  git rev-parse -q --verify refs/tags/v0.1.0 >/dev/null
)
# c lists three manifests in citesync.toml, and the recipe reads all three. With them at
# 0.2.0 and CITATION.cff at 0.1.0, the release stops at citesync with CHANGELOG.md
# unchanged. No remote: the check runs before the fetch.
cp -R c "$rel/c"
(
  cd "$rel/c"
  git init -q -b main
  sed -i 's/^## \[Unreleased\]$/&\n\n- first thing/' CHANGELOG.md
  sed -i 's/^version = "0.1.0"$/version = "0.2.0"/' api/pyproject.toml
  sed -i 's/^  "version": "0.1.0",$/  "version": "0.2.0",/' apps/web/package.json
  sed -i 's/^version = "0.1.0"$/version = "0.2.0"/' crates/cli/Cargo.toml
  echo 'version: 0.1.0' >>CITATION.cff
  git add -A
  git commit -qm base --no-verify
  (! just release 0.2.0 >../c-release.log 2>&1)
  grep -q "version-mismatch.*0.1.0" ../c-release.log
  git diff --quiet
)
# A web app's first run sets package.json to the version and commits it with
# CHANGELOG.md. The tag run refuses a package.json at another version on origin/main
# before it signs anything.
git init -q --bare -b main "$rel/s-origin.git"
cp -R s "$rel/s"
(
  # shellcheck disable=SC2030,SC2031 # only this subshell reads them
  export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null
  # The identity comes from the repo's git config, signed by the key above.
  unset GIT_AUTHOR_NAME GIT_AUTHOR_EMAIL GIT_COMMITTER_NAME GIT_COMMITTER_EMAIL
  cd "$rel/s"
  git init -q -b main
  git remote add origin "$rel/s-origin.git"
  git config user.name 'Marie Curie'
  git config user.email curie@example.org
  git config gpg.format ssh
  git config user.signingkey "$rel/key.pub"
  echo "curie@example.org namespaces=\"git\" $(cat "$rel/key.pub")" >>.github/allowed_signers
  sed -i 's/^## \[Unreleased\]$/&\n\n- first thing/' CHANGELOG.md
  git add -A
  git commit -q -s -m 'chore: init'
  git push -q origin main
  just release 0.2.0 >/dev/null
  test "$(git show --name-only --format= HEAD | sort | tr '\n' ' ')" = 'CHANGELOG.md package.json '
  grep -qx '  "version": "0.2.0",' package.json
  git push -q origin main
  sed -i 's/^  "version": "0.2.0",$/  "version": "0.1.0",/' package.json
  git commit -q -s -am 'chore: set another version'
  git push -q origin main
  (! just release 0.2.0 >release.log 2>&1)
  grep -qxF 'package.json on origin/main is at 0.1.0, not 0.2.0' release.log
  (! git rev-parse -q --verify refs/tags/v0.2.0 >/dev/null)
  test -z "$(git -C "$rel/s-origin.git" tag)"
)
# The release workflow refuses a tag that differs from package.json, before it publishes.
# shellcheck disable=SC2016 # literal $app and ${TAG#v}
grep -qF '[ "$app" = "${TAG#v}" ] || { echo "::error::web/package.json is at $app, not ${TAG#v}"; exit 1; }' d/.github/workflows/release.yml
(lacks -q 'differs from package.json' a/.github/workflows/release.yml)

# publish_to_crates: rust-release.yml replaces release.yml and creates the release itself, the
# environment and first-release steps follow, and only a binary builds and attests archives.
# cb is a binary at the root, cl a library in crates/lib.
test ! -e a/.github/workflows/rust-release.yml
test -f a/.github/workflows/release.yml
grep -qx 'publish = false' a/Cargo.toml
for p in cb cl; do
  test -f $p/.github/workflows/rust-release.yml
  test ! -e $p/.github/workflows/release.yml
  grep -q 'environment: crates' $p/.github/workflows/rust-release.yml
  grep -q 'rust-lang/crates-io-auth-action@' $p/.github/workflows/rust-release.yml
  grep -q 'verify-tag.sh' $p/.github/workflows/rust-release.yml
  grep -q 'cargo publish --locked --no-verify' $p/.github/workflows/rust-release.yml
  grep -q 'crates.io' $p/.github/first-release.md
  grep -q 'for env in .*crates' $p/justfile
done
# The job graph: only publish holds the OIDC token, the release job waits for it and checks nothing out.
uv run --no-project --with pyyaml python - cb/.github/workflows/rust-release.yml cl/.github/workflows/rust-release.yml <<'PYTEST'
import sys, yaml
for path in sys.argv[1:]:
    jobs = yaml.safe_load(open(path))["jobs"]
    assert jobs["release"]["needs"] == ["build", "publish"], path
    assert jobs["build"]["outputs"]["notes"] == "${{ steps.notes.outputs.sha256 }}", path
    assert jobs["release"]["permissions"] == {"contents": "write"}, path
    assert not any("checkout" in s.get("uses", "") for s in jobs["release"]["steps"]), path
    assert jobs["publish"]["environment"] == "crates" and jobs["publish"]["permissions"]["id-token"] == "write", path
    leaks = [n for n, j in jobs.items() if n != "publish" and "id-token" in j.get("permissions", {})]
    assert not leaks, (path, leaks)
PYTEST
# With npm too, one workflow makes the GitHub release, and it is the crates one.
test ! -e cn/.github/workflows/release.yml
uv run --no-project --with pyyaml python - cn/.github/workflows/ts-release.yml cn/.github/workflows/rust-release.yml <<'PYTEST'
import sys, yaml
npm, crates = (yaml.safe_load(open(p))["jobs"] for p in sys.argv[1:])
assert "release" not in npm and "release" in crates, (npm.keys(), crates.keys())
PYTEST
# wp: a binary crate in crates/cli beside a web app in web. rust-release.yml takes over from
# release.yml, refuses a tag that differs from web/package.json, and builds and uploads the
# binaries from the crate's directory.
test ! -e wp/.github/workflows/release.yml
uv run --no-project --with pyyaml python - wp/.github/workflows/rust-release.yml <<'PYTEST'
import sys, yaml
jobs = yaml.safe_load(open(sys.argv[1]))["jobs"]
build = jobs["build"]["steps"]
assert any(s.get("name") == "refuse a tag that differs from package.json" and "/web/package.json" in s["run"] for s in build)
assert jobs["binaries"]["defaults"]["run"]["working-directory"] == "crates/cli", jobs["binaries"]["defaults"]
upload = next(s for s in jobs["binaries"]["steps"] if "upload-artifact" in s.get("uses", ""))
assert upload["with"]["path"] == "crates/cli/dist/*", upload
PYTEST
# Binary: archives named as cargo binstall looks them up, attested and checked before upload.
grep -q 'binstall' cb/Cargo.toml
grep -qF 'pkg-url = "{ repo }/releases/download/v{ version }/{ name }-{ target }.{ archive-format }"' cb/Cargo.toml
# shellcheck disable=SC2016 # literal workflow text, not shell expansions
grep -qF 'tar -czf "dist/$name-$TARGET.tar.gz"' cb/.github/workflows/rust-release.yml
grep -qF 'crates-bin-aarch64-apple-darwin.tar.gz' cb/.github/workflows/rust-release.yml
# Exercise the rendered archive and smoke steps with and without a project-owned schema.
uv run --no-project --with pyyaml python - cb/.github/workflows/rust-release.yml <<'PYTEST'
import os, pathlib, subprocess, sys, tarfile, tempfile, yaml, zipfile
workflow = yaml.safe_load(pathlib.Path(sys.argv[1]).read_text())
steps = workflow["jobs"]["binaries"]["steps"]
commands = {s.get("name"): s["run"] for s in steps if "run" in s}
assert next(i for i, s in enumerate(steps) if s.get("name") == "smoke-test the Rust archive") < next(
    i for i, s in enumerate(steps) if "actions/upload-artifact@" in s.get("uses", "")
)
for target in ("x86_64-unknown-linux-gnu", "x86_64-pc-windows-msvc"):
    for with_schema in (False, True):
        with tempfile.TemporaryDirectory() as tmp:
            root = pathlib.Path(tmp)
            tools = root / "tools"
            tools.mkdir()
            (tools / "cargo").write_text("#!/bin/sh\nexit 0\n")
            # The smoke step runs the binary only for the runner's own target. This runner is
            # Linux, and the fake 7z drops the executable bit, so the Windows run is skipped.
            (tools / "rustc").write_text("#!/bin/sh\necho 'host: x86_64-unknown-linux-gnu'\n")
            # The Windows runner supplies 7z. Use the real ZIP format in this fixture.
            (tools / "7z").write_text("#!" + sys.executable + "\n"
                "import sys, zipfile\n"
                "if sys.argv[1] == 'a':\n"
                " with zipfile.ZipFile(sys.argv[3], 'w') as z:\n"
                "  for name in sys.argv[4:]: z.write(name)\n"
                "else:\n"
                " assert sys.argv[1] == 'x'\n"
                " with zipfile.ZipFile(sys.argv[2]) as z: z.extractall()\n")
            for tool in tools.iterdir():
                tool.chmod(0o755)
            binary = "crates-bin.exe" if "windows" in target else "crates-bin"
            built = root / "target" / target / "release"
            built.mkdir(parents=True)
            (built / binary).write_text("#!/bin/sh\necho 'crates-bin 1.2.3'\n")
            (root / "LICENSE").write_text("licence text")
            (built / binary).chmod(0o755)
            if with_schema:
                (root / "output.schema.json").write_text('{"type":"object"}')
            env = dict(os.environ, PATH=str(tools) + os.pathsep + os.environ["PATH"], TARGET=target, TAG="v1.2.3")
            subprocess.run(["bash", "-c", commands["build and archive"]], cwd=root, env=env, check=True)
            archive = next((root / "dist").iterdir())
            if "windows" in target:
                with zipfile.ZipFile(archive) as z:
                    names = set(z.namelist())
            else:
                with tarfile.open(archive) as tar:
                    names = set(tar.getnames())
            full = {binary, "LICENSE"} | ({"output.schema.json"} if with_schema else set())
            assert names == full, names
            smoke = ["bash", "-c", commands["smoke-test the Rust archive"]]
            out = subprocess.run(smoke, cwd=root, env=env, check=True, capture_output=True, text=True).stdout
            # A target this runner cannot execute says so instead of passing silently.
            assert ("--version is not checked" in out) == (target != "x86_64-unknown-linux-gnu"), out

            # Negative controls: repack the archive with other files, or run another tag.
            (root / binary).write_bytes((built / binary).read_bytes())
            (root / binary).chmod(0o755)
            (root / "extra.txt").write_text("unplanned")

            def red(files, text, **overrides):
                if "windows" in target:
                    with zipfile.ZipFile(archive, "w") as z:
                        for f in files:
                            z.write(root / f, f)
                else:
                    with tarfile.open(archive, "w:gz") as tar:
                        for f in files:
                            tar.add(root / f, arcname=f)
                bad = subprocess.run(smoke, cwd=root, env=dict(env, **overrides), capture_output=True, text=True)
                assert bad.returncode and text in bad.stdout, (files, text, bad)

            if with_schema:
                red([binary, "LICENSE"], "output.schema.json")
            red(sorted(full - {"LICENSE"}), "holds")
            red(sorted(full | {"extra.txt"}), "holds")
            if "windows" not in target:
                red(sorted(full), "reports", TAG="v9.9.9")

# Exercise the verification step before the registry upload.
steps = workflow["jobs"]["publish"]["steps"]
attest = next(i for i, s in enumerate(steps) if s.get("id") == "attest")
verify = next(i for i, s in enumerate(steps) if s.get("name") == "verify attestations before publishing")
publish = next(i for i, s in enumerate(steps) if s.get("name") == "publish to crates.io")
assert attest < verify < publish
assert steps[verify]["env"]["BUNDLE"] == "${{ steps.attest.outputs.bundle-path }}"
with tempfile.TemporaryDirectory() as tmp:
    root = pathlib.Path(tmp)
    (root / "dist").mkdir()
    artifact = root / "dist/crates-bin-x86_64-unknown-linux-gnu.tar.gz"
    artifact.write_bytes(b"original bytes")
    bundle = root / "bundle.json"
    bundle.write_bytes(artifact.read_bytes())
    gh = root / "gh"
    gh.write_text("""#!/bin/bash
set -eu
test "$#" -eq 11
test "$1 $2 $4 $5 $6 $8 $9 ${10} ${11}" = 'attestation verify --repo example-org/crates-bin --bundle --signer-workflow example-org/crates-bin/.github/workflows/rust-release.yml --source-ref refs/tags/v1.0.0'
cmp -s "$3" "$7" || { echo 'artifact does not match bundle' >&2; exit 1; }
""")
    gh.chmod(0o755)
    env = dict(PATH=str(root) + os.pathsep + os.environ["PATH"], GH_REPO="example-org/crates-bin", BUNDLE=str(bundle), RUNNER_TEMP=str(root), GITHUB_REF="refs/tags/v1.0.0")
    smoke = ["bash", "-c", steps[verify]["run"]]
    subprocess.run(smoke, cwd=root, env=env, check=True)
    # The release job checks the downloaded files against these sums before it uploads them.
    sums = ["sha256sum", "-c", "../SHA256SUMS"]
    subprocess.run(sums, cwd=root / "dist", check=True)
    artifact.write_bytes(b"changed bytes")
    assert subprocess.run(sums, cwd=root / "dist", capture_output=True).returncode
    bad = subprocess.run(smoke, cwd=root, env=env, capture_output=True, text=True)
    assert bad.returncode and "artifact does not match bundle" in bad.stderr, bad
PYTEST
(lacks -q '^publish = false' cb/Cargo.toml)
grep -q 'name=crates-bin' cb/.github/workflows/rust-release.yml
grep -q 'actions/attest@' cb/.github/workflows/rust-release.yml
grep -qF 'sha256sum -c ../checksums/SHA256SUMS' cb/.github/workflows/rust-release.yml
grep -q 'gh attestation verify' cb/.github/workflows/rust-release.yml
# The check names the workflow that signed, so another workflow's attestation of the same bytes fails it.
# shellcheck disable=SC2016 # literal workflow text
grep -qF -- '--signer-workflow "$GH_REPO/.github/workflows/rust-release.yml"' cb/.github/workflows/rust-release.yml
# shellcheck disable=SC2016 # literal workflow text
grep -qF -- '--signer-workflow "$GH_REPO/.github/workflows/python-release.yml"' c/.github/workflows/python-release.yml
# Publish refuses a .crate, archive or SBOM that changed after the job that built it, before it
# signs or uploads anything. Runs the rendered digest steps of build (and binaries) and publish.
uv run --no-project --with pyyaml python - cl/.github/workflows/rust-release.yml cb/.github/workflows/rust-release.yml <<'PYTEST'
import pathlib, shutil, subprocess, sys, tempfile, yaml
targets = ["x86_64-unknown-linux-gnu", "aarch64-unknown-linux-gnu", "aarch64-apple-darwin", "x86_64-pc-windows-msvc"]
for path in sys.argv[1:]:
    jobs = yaml.safe_load(pathlib.Path(path).read_text())["jobs"]
    binary = "binaries" in jobs
    crate = "crates-bin" if binary else "crates-lib"
    assert jobs["build"]["outputs"]["digest"] == "${{ steps.digest.outputs.value }}", path
    steps = jobs["publish"]["steps"]
    names = [s.get("name") for s in steps]
    refuse = names.index("refuse a package that changed after the build")
    attest = next(i for i, s in enumerate(steps) if s.get("id") == "attest")
    assert refuse < attest < names.index("publish to crates.io"), path
    expected = "${{ needs.build.outputs.digest }}"
    if binary:
        assert jobs["binaries"]["outputs"] == {t: "${{ steps.digest.outputs.%s }}" % t for t in targets}, path
        expected += "".join(" ${{ needs.binaries.outputs.%s }}" % t for t in targets)
    assert steps[refuse]["env"]["EXPECTED"] == expected, path
    # Each job records its hashes before it uploads anything.
    for job in ("build", "binaries") if binary else ("build",):
        steps_ = jobs[job]["steps"]
        at = next(i for i, s in enumerate(steps_) if s.get("id") == "digest")
        before = [s["with"]["name"] for s in steps_[:at] if "upload-artifact@" in s.get("uses", "")]
        assert not set(before) & {"crate", "sbom", "dist-${{ matrix.target }}"}, (path, job, before)

    def run(step, cwd, **env):
        output = cwd / "output"
        output.unlink(missing_ok=True)
        subprocess.run(["bash", "-c", step["run"]], cwd=cwd, check=True,
                       env=dict(PATH="/usr/bin:/bin", GITHUB_OUTPUT=str(output), **env))
        key, value = output.read_text().strip().split("=", 1)
        return key, value

    with tempfile.TemporaryDirectory() as tmp:
        tmp = pathlib.Path(tmp)
        build, publish = tmp / "build", tmp / "publish"
        (build / "sbom").mkdir(parents=True)
        (build / f"sbom/{crate}-1.2.3.cdx.json").write_bytes(b"{}")
        (publish / "dist").mkdir(parents=True)
        shutil.copy(build / f"sbom/{crate}-1.2.3.cdx.json", publish / "dist")
        if not binary:
            (tmp / "package-target/package").mkdir(parents=True)
            (tmp / f"package-target/package/{crate}-1.2.3.crate").write_bytes(b"crate bytes")
            shutil.copy(tmp / f"package-target/package/{crate}-1.2.3.crate", publish / "dist")
        step = next(s for s in jobs["build"]["steps"] if s.get("id") == "digest")
        digests = [run(step, build, RUNNER_TEMP=str(tmp))[1]]
        if binary:
            step = next(s for s in jobs["binaries"]["steps"] if s.get("id") == "digest")
            for target in targets:
                leg = tmp / target
                (leg / "dist").mkdir(parents=True)
                (leg / f"dist/{crate}-{target}.tar.gz").write_bytes(target.encode())
                shutil.copy(leg / f"dist/{crate}-{target}.tar.gz", publish / "dist")
                key, value = run(step, leg, TARGET=target)
                assert key == target, (path, key)
                digests.append(value)
        command = ["bash", "-c", steps[refuse]["run"]]
        env = dict(PATH="/usr/bin:/bin", EXPECTED=" ".join(digests))
        subprocess.run(command, cwd=publish, env=env, check=True)
        files = sorted((publish / "dist").iterdir())
        assert len(files) == (5 if binary else 2), (path, files)
        for changed in files:
            original = changed.read_bytes()
            changed.write_bytes(b"changed bytes")
            result = subprocess.run(command, cwd=publish, env=env, capture_output=True, text=True)
            assert result.returncode and "changed after the build" in result.stdout, (path, changed, result)
            changed.write_bytes(original)
        # Two files that trade contents keep the same set of hashes: refused by name.
        first, second = files[0].read_bytes(), files[1].read_bytes()
        files[0].write_bytes(second)
        files[1].write_bytes(first)
        result = subprocess.run(command, cwd=publish, env=env, capture_output=True, text=True)
        assert result.returncode and "changed after the build" in result.stdout, (path, "swapped", result)
        files[0].write_bytes(first)
        files[1].write_bytes(second)
        # A file the build never made is refused too.
        (publish / "dist/extra.txt").write_bytes(b"extra")
        assert subprocess.run(command, cwd=publish, env=env, capture_output=True).returncode, path
PYTEST
# PyPI keeps what it takes: publish verifies each file's attestation against this workflow and
# tag before the upload, not only in the release job after it.
uv run --no-project --with pyyaml python - c/.github/workflows/python-release.yml <<'PYTEST'
import pathlib, subprocess, sys, tempfile, yaml
steps = yaml.safe_load(pathlib.Path(sys.argv[1]).read_text())["jobs"]["publish"]["steps"]
names = [s.get("name") for s in steps]
verify = names.index("verify attestations before publishing")
attest = next(i for i, s in enumerate(steps) if s.get("id") == "attest")
upload = next(i for i, s in enumerate(steps) if "pypa/gh-action-pypi-publish@" in s.get("uses", ""))
assert attest < verify < upload, (attest, verify, upload)
assert steps[verify]["env"]["BUNDLE"] == "${{ steps.attest.outputs.bundle-path }}"
with tempfile.TemporaryDirectory() as tmp:
    root = pathlib.Path(tmp)
    (root / "dist").mkdir()
    wheel = root / "dist/render_api-1.2.3-py3-none-any.whl"
    wheel.write_bytes(b"wheel bytes")
    bundle = root / "bundle.json"
    bundle.write_bytes(wheel.read_bytes())
    gh = root / "gh"
    gh.write_text("""#!/bin/bash
set -eu
test "$#" -eq 11
test "$1 $2 $4 $5 $6 $8 $9 ${10}" = 'attestation verify --repo example-org/render-api --bundle --signer-workflow example-org/render-api/.github/workflows/python-release.yml --source-ref'
[ "${11}" = refs/tags/v1.2.3 ] || { echo 'source ref does not match bundle' >&2; exit 1; }
cmp -s "$3" "$7" || { echo 'file does not match bundle' >&2; exit 1; }
""")
    gh.chmod(0o755)
    env = dict(PATH=f"{root}:/usr/bin:/bin", GH_REPO="example-org/render-api", BUNDLE=str(bundle), GITHUB_REF="refs/tags/v1.2.3")
    command = ["bash", "-c", steps[verify]["run"]]
    subprocess.run(command, cwd=root, env=env, check=True)
    wrong_ref = subprocess.run(command, cwd=root, env=dict(env, GITHUB_REF="refs/tags/v1.2.4"), capture_output=True, text=True)
    assert wrong_ref.returncode and "source ref does not match bundle" in wrong_ref.stderr, wrong_ref
    wheel.write_bytes(b"changed bytes")
    mismatch = subprocess.run(command, cwd=root, env=env, capture_output=True, text=True)
    assert mismatch.returncode and "file does not match bundle" in mismatch.stderr, mismatch
PYTEST
# Each build job checks the real wheel, sdist, npm tarball or .crate against the project's own
# lists before it uploads anything. Build each package from a copy of the render, run the step,
# then drop each promised file from the built package in turn and expect the step to name it.
uv run --no-project --with pyyaml python - "$out" <<'PYTEST'
import fnmatch, os, pathlib, shutil, subprocess, sys, tarfile, tempfile, zipfile, yaml
out = pathlib.Path(sys.argv[1])
pack = [shutil.which("pnpm") or "npm", "pack", "--pack-destination", "dist-pack"]
cases = [  # render, workflow, the step that makes the package, the artifact that uploads it
    ("x", "python-release.yml", "uv build", "dist"),
    ("k", "python-release.yml", "uv build", "dist"),
    ("c", "python-release.yml", "uv build", "dist"),
    ("t", "ts-release.yml", "pnpm pack --pack-destination dist-pack", "package"),
    ("m", "ts-release.yml", "pnpm pack --pack-destination dist-pack", "package"),
    ("cl", "rust-release.yml", 'cargo package --locked --target-dir "$RUNNER_TEMP/package-target"', "crate"),
    ("cb", "rust-release.yml", 'cargo package --locked --target-dir "$RUNNER_TEMP/package-target"', None),
]

def members(path):
    if path.suffix == ".whl":
        with zipfile.ZipFile(path) as z:
            return z.namelist()
    with tarfile.open(path) as t:
        return [m.name.partition("/")[2] for m in t.getmembers()]

def drop(path, pattern):
    """Rewrite the package without the members the pattern matches."""
    keep = lambda name: not fnmatch.fnmatchcase(name, pattern)
    copy = path.with_name("copy-" + path.name)
    if path.suffix == ".whl":
        with zipfile.ZipFile(path) as src, zipfile.ZipFile(copy, "w") as dst:
            for info in src.infolist():
                if keep(info.filename):
                    dst.writestr(info, src.read(info))
    else:
        with tarfile.open(path) as src, tarfile.open(copy, "w:gz") as dst:
            for m in src.getmembers():
                if keep(m.name.partition("/")[2]):
                    dst.addfile(m, src.extractfile(m) if m.isfile() else None)
    copy.replace(path)

for render, workflow, build, artifact in cases:
    if "cargo" in build and not shutil.which("cargo"):
        print(f"check-render: cargo not installed, {render} .crate contents not checked")
        continue
    job = yaml.safe_load((out / render / ".github/workflows" / workflow).read_text())["jobs"]["build"]
    steps = job["steps"]
    names = [s.get("name") for s in steps]
    at = names.index("check the package contents")
    # After the step that makes the package, before its upload and its hash.
    made = next(i for i, s in enumerate(steps) if s.get("run", "").startswith(build))
    uploads = [i for i, s in enumerate(steps) if artifact and s.get("with", {}).get("name") == artifact]
    digests = [i for i, s in enumerate(steps) if s.get("id") == "digest"]
    assert made < at and all(at < i for i in uploads + digests), (render, made, at, uploads, digests)
    assert artifact is None or uploads, (render, artifact)
    with tempfile.TemporaryDirectory() as tmp:
        ws, runner = pathlib.Path(tmp, "ws"), pathlib.Path(tmp, "runner")
        shutil.copytree(out / render, ws, symlinks=True)
        runner.mkdir()
        work = ws / job.get("defaults", {}).get("run", {}).get("working-directory", ".")
        env = dict(os.environ, GITHUB_WORKSPACE=str(ws), RUNNER_TEMP=str(runner))
        if "uv build" in build:
            subprocess.run(["uv", "build", "-q"], cwd=work, env=env, check=True)
        elif build.startswith("pnpm"):
            (work / "dist").mkdir()
            for name in ("index.js", "index.d.ts", "main.js"):
                (work / "dist" / name).write_text("export {};\n")
            (work / "dist-pack").mkdir()  # npm pack, unlike pnpm, does not create it
            made = subprocess.run(pack, cwd=work, env=env, capture_output=True, text=True)
            assert made.returncode == 0, (render, made)
        else:
            subprocess.run(["cargo", "package", "--no-verify", "--allow-dirty", "--target-dir", str(runner / "package-target")],
                           cwd=work, env=env, check=True, capture_output=True)
        command = ["bash", "-c", steps[at]["run"]]
        result = subprocess.run(command, cwd=work, env=env, capture_output=True, text=True)
        assert result.returncode == 0, (render, result)
        packages = [p for p in (*work.glob("dist/*"), *work.glob("dist-pack/*.tgz"), *runner.glob("package-target/package/*.crate"))
                    if p.name.endswith((".whl", ".tar.gz", ".tgz", ".crate"))]
        checked = 0
        for package in packages:
            kind = "wheel" if package.suffix == ".whl" else "sdist" if package.name.endswith(".tar.gz") else "npm" if package.suffix == ".tgz" else "crate"
            listed = [line.strip() for line in (ws / f".github/{kind}-contents.txt").read_text().splitlines()]
            listed = [line for line in listed if line and not line.startswith("#")]
            assert len(listed) >= 2, (render, kind, listed)
            for pattern in listed:
                assert any(fnmatch.fnmatchcase(m, pattern) for m in members(package)), (render, package.name, pattern)
                original = package.read_bytes()
                drop(package, pattern)
                result = subprocess.run(command, cwd=work, env=env, capture_output=True, text=True)
                assert result.returncode == 1 and f"{package.name} lacks {pattern}, which {kind}-contents.txt promises" in result.stdout, (render, pattern, result)
                package.write_bytes(original)
                checked += 1
        assert checked >= 2, (render, checked)
PYTEST
# What each new project's lists promise: the licence where the package can reach it, the
# README, the module and its py.typed where the template ships one.
grep -qx 'cli_me/py.typed' x/.github/wheel-contents.txt
grep -qxF '*.dist-info/licenses/LICENSE' x/.github/wheel-contents.txt
(lacks -q 'py.typed' k/.github/wheel-contents.txt)
grep -qxF '*.dist-info/licenses/LICENSE' c/.github/wheel-contents.txt
grep -qx 'LICENSE' c/.github/sdist-contents.txt
grep -qx 'README.md' cl/.github/crate-contents.txt
grep -qx 'LICENSE' cl/.github/crate-contents.txt
grep -qx 'LICENSE' m/.github/npm-contents.txt
# A published nested package carries its own LICENSE and README, which pnpm pack, cargo
# package and license-files take only from the package's own directory. An unpublished
# one has neither copy, and an unpublished Python package names no license-files.
for f in c/api/LICENSE c/apps/web/LICENSE c/apps/web/README.md cl/crates/lib/LICENSE cl/crates/lib/README.md m/web/LICENSE m/web/README.md; do test -s "$f"; done
cmp -s c/LICENSE c/apps/web/LICENSE
grep -qx 'license-files = \["LICENSE"\]' c/api/pyproject.toml
grep -qF 'BSD 3-Clause' m/web/LICENSE
for f in b/svc/LICENSE m/py/LICENSE m/crates/lib/LICENSE m/crates/lib/README.md; do test ! -e "$f"; done
(lacks -q '^license-files' m/py/pyproject.toml)
grep -qF '](https://github.com/example-org/mono-me/blob/main/README.md)' c/apps/web/README.md
grep -qx 'LICENSE' t/.github/npm-contents.txt
grep -qx 'LICENSE' cb/.github/crate-contents.txt
grep -qx 'src/main.rs' cb/.github/crate-contents.txt
grep -qx 'src/lib.rs' cl/.github/crate-contents.txt
test ! -e a/.github/scripts/check-package-contents.sh
test ! -e a/.github/wheel-contents.txt
# The script fails closed: a list that promises nothing, a directory line, a missing list, a
# tar package with two top directories and a promise that only a directory entry meets.
uv run --no-project python - x/.github/scripts/check-package-contents.sh <<'PYTEST'
import io, pathlib, subprocess, sys, tarfile, tempfile, zipfile
script = pathlib.Path(sys.argv[1]).resolve()

def tar(path, names, dirs=()):
    with tarfile.open(path, "w:gz") as t:
        for name in dirs:
            info = tarfile.TarInfo(name)
            info.type = tarfile.DIRTYPE
            t.addfile(info)
        for name in names:
            info = tarfile.TarInfo(name)
            info.size = 1
            t.addfile(info, io.BytesIO(b"x"))

with tempfile.TemporaryDirectory() as tmp:
    tmp = pathlib.Path(tmp)
    tar(tmp / "one.tgz", ["package/LICENSE", "package/dist/index.js"], dirs=["package/data"])
    tar(tmp / "two.tgz", ["package/LICENSE", "other/LICENSE"])
    with zipfile.ZipFile(tmp / "m-1.whl", "w") as z:
        z.writestr("m/__init__.py", "")
        z.writestr("m/data/", "")
    cases = [  # list text, package, exit code, the error it prints
        ("LICENSE\n", "one.tgz", 0, ""),
        ("  LICENSE  \n# comment\n\ndist/*.js\n", "one.tgz", 0, ""),
        ("# nothing but comments\n", "one.tgz", 1, "list.txt promises no file"),
        ("*\n", "one.tgz", 1, "line * matches any file, so it promises nothing"),
        ("LICENSE\n*/*\n", "one.tgz", 1, "line */* matches any file"),
        ("LICENSE\ndist/\n", "one.tgz", 1, "names the directory dist/: write dist/* to promise a file in it"),
        ("data*\n", "one.tgz", 1, "one.tgz lacks data*"),
        ("LICENSE\n", "two.tgz", 1, "two.tgz holds other/LICENSE outside its top directory package/"),
        ("m/__init__.py\n", "m-1.whl", 0, ""),
        ("m/data/*\n", "m-1.whl", 1, "m-1.whl lacks m/data/*"),
    ]
    for text, package, code, error in cases:
        (tmp / "list.txt").write_text(text)
        result = subprocess.run(["bash", str(script), "list.txt", package], cwd=tmp, capture_output=True, text=True)
        assert result.returncode == code and error in result.stdout, (text, package, result)
    result = subprocess.run(["bash", str(script), "gone.txt", "one.tgz"], cwd=tmp, capture_output=True, text=True)
    assert result.returncode == 1 and result.stdout == "::error::gone.txt is missing: it lists the files each package must hold\n", result
PYTEST
# `just package-contents` runs the same check on a local build before tagging, and `just
# release` runs it before it fetches or tags. A render that publishes nothing has neither.
for r in x k c t cb cl; do
  grep -qx 'package-contents:' "$r/justfile"
  awk '/^release version:/ { r = 1 } r && /just package-contents/ { p = NR } r && /git fetch --quiet origin main/ { exit !(p && p < NR) }' "$r/justfile"
done
(lacks -q 'package-contents' a/justfile)
cp -R x "$out/x-contents"
(
  cd "$out/x-contents"
  just package-contents >contents.log 2>&1
  rm src/cli_me/py.typed
  (! just package-contents >contents.log 2>&1)
  grep -qxF '::error::cli_me-0.1.0-py3-none-any.whl lacks cli_me/py.typed, which wheel-contents.txt promises' contents.log
)
rm -rf "$out/x-contents"
if command -v cargo >/dev/null; then
  cp -R cb "$out/cb-contents"
  (
    cd "$out/cb-contents"
    cargo generate-lockfile -q
    just package-contents
    rm README.md
    (! just package-contents >contents.log 2>&1)
    grep -qF 'lacks README.md, which crate-contents.txt promises' contents.log
  )
  rm -rf "$out/cb-contents"
else
  echo "check-render: cargo not installed, just package-contents not run on a crate"
fi
grep -q 'x86_64-pc-windows-msvc' cb/.github/workflows/rust-release.yml
# Library: no archives or binstall metadata, but the .crate file is attested and attached
# beside the SBOM; nested crate paths.
(lacks -q 'binstall' cl/crates/lib/Cargo.toml)
(lacks -q '^publish = false' cl/crates/lib/Cargo.toml)
grep -q 'actions/attest@' cl/.github/workflows/rust-release.yml
grep -q 'working-directory: crates/lib' cl/.github/workflows/rust-release.yml
grep -q 'cargo publish --locked --no-verify --manifest-path crates/lib/Cargo.toml' cl/.github/workflows/rust-release.yml
# One shared release step in every release workflow: a leftover draft is replaced, a published release stays.
# shellcheck disable=SC2016 # literal workflow text
for f in a/.github/workflows/release.yml t/.github/workflows/ts-release.yml c/.github/workflows/python-release.yml cb/.github/workflows/rust-release.yml cl/.github/workflows/rust-release.yml; do
  grep -qF 'if [ "$state" = true ]; then gh release delete "$TAG" --yes; fi' "$f"
  grep -qF 'gh release edit "$TAG" --draft=false' "$f"
done

# Native release SBOMs: every release exports a CycloneDX 1.5 SBOM per stack with that stack's
# own package manager and refuses one with no components when the lockfile has runtime
# dependencies. A Compose-only repo has no lockfile, so its release stays notes only.
(lacks -q 'sbom' cr/.github/workflows/release.yml)
test ! -e cr/.github/scripts/check-sbom.sh
# A nested Go library, for the version its SBOM reads from git. Outside */ so no other area sees it.
"${copier[@]}" --vcs-ref=HEAD --data project_name=nest-go --data 'stacks=[go]' --data go_dir=pkg/lib \
  "$repo" "$out/sbom-go/n" >/dev/null 2>&1
# Private language projects still publish notes. Only the npm/crates publish jobs keep OIDC.
# The existing private web app render also checks the notes job's package version check.
"${copier[@]}" --vcs-ref=HEAD --data project_name=private-npm --data public=false --data 'stacks=[ts]' \
  --data ts_kind=library --data publish_to_npm=true "$repo" "$out/sbom-private/npm" >/dev/null 2>&1
"${copier[@]}" --vcs-ref=HEAD --data project_name=private-rust --data public=false --data 'stacks=[rust]' \
  --data rust_kind=library --data publish_to_crates=true --data license=MIT --data 'project_description=A package for a test' \
  "$repo" "$out/sbom-private/crates" >/dev/null 2>&1
# The first crates.io and npm release: trusted publishing cannot create a name, so the checklist
# hand-publishes the scaffold as 0.0.0 and leaves 0.1.0 to the workflow. An npm-only publisher
# with no other reason for the checklist still gets it.
for f in cn/.github/first-release.md sbom-private/npm/.github/first-release.md; do
  grep -qF '**npm**' "$f"
  grep -qF 'npm pkg set version=0.0.0' "$f"
done
grep -qF 'version = "0.0.0"' cn/.github/first-release.md
grep -qF 'cargo publish --allow-dirty' cn/.github/first-release.md
grep -qF 'cargo yank --version 0.0.0 crates-npm' cn/.github/first-release.md
grep -qF 'npm deprecate crates.npm@0.0.0' cn/.github/first-release.md
test "$(grep -c 'clean checkout' cn/.github/first-release.md)" = 2
test "$(grep -c 'then run .just release 0.1.0.' cn/.github/first-release.md)" = 2
(lacks -q 'Tagging .v0.1.0' cn/.github/first-release.md)
(lacks -qF '**crates.io**' sbom-private/npm/.github/first-release.md)
OUT=$out uv run --no-project --with pyyaml python - <<'PYTEST'
import hashlib, json, os, pathlib, shutil, subprocess, tempfile, yaml
out = pathlib.Path(os.environ["OUT"])
check = out / "a/.github/scripts/check-sbom.sh"
def document(count, spec="1.5"):
    return json.dumps({"bomFormat": "CycloneDX", "specVersion": spec, "metadata": {"component": {"name": "p"}},
                       "components": [{"name": f"dep{i}"} for i in range(count)]})
# The guard alone. Red first: an empty SBOM from a lockfile with runtime dependencies fails.
empty = json.loads(document(0))
del empty["components"]
for text, dependencies, ok in [(document(0), "dep\n", False), (document(0), "", True), (document(2), "dep\n", True),
                               (json.dumps(empty), "", True), (json.dumps(dict(empty, components=None)), "", False),
                               (json.dumps(dict(empty, components=False)), "", False),
                               (document(1, "1.6"), "", False), ("{}", "", False)]:
    with tempfile.TemporaryDirectory() as tmp:
        sbom = pathlib.Path(tmp) / "x.cdx.json"
        sbom.write_text(text)
        result = subprocess.run([check, sbom, "1.5"], input=dependencies, capture_output=True, text=True)
        assert (result.returncode == 0) == ok, (text, dependencies, result)
        if not ok and dependencies:
            assert "lists no components, but the lockfile has runtime dependencies" in result.stdout, result

# Each rendered export step, with fakes for the package managers: N components in the SBOM the
# exporter writes, DEPS the runtime dependencies the lockfile names. CALLS records the commands.
FAKE = r'''#!/bin/bash
echo "$(basename "$0") $*" >>"$CALLS"
write() { python3 -c 'import json, os, sys; json.dump({"bomFormat": "CycloneDX", "specVersion": "1.5", "metadata": {"component": {"name": "p", **({"version": os.environ["V"]} if os.environ.get("V") else {})}}, "components": [{"name": f"c{i}"} for i in range(int(os.environ["N"]))]}, open(sys.argv[1], "w"))' "$1"; }
after() { local want=$1; shift; while [ $# -gt 1 ]; do [ "$1" = "$want" ] && { echo "$2"; return; }; shift; done; }
case "$(basename "$0") $1" in
  "uv export") case " $* " in *" --format cyclonedx1.5 "*) write "$(after -o "$@")" ;; *) printf '%s' "$DEPS" ;; esac ;;
  "pnpm sbom") write "$(after --out "$@")" ;;
  "cargo cyclonedx")
    [ -z "${REWRITE_LOCK:-}" ] || echo rewritten >Cargo.lock
    write "$(after --override-filename "$@").json" ;;
  "cargo metadata")
    if [[ " $* " == *" --locked "* ]] && { [ ! -f Cargo.lock ] || [ -n "${STALE_LOCK:-}" ]; }; then
      echo 'the lock file needs to be updated but --locked was passed' >&2
      exit 1
    fi
    # A same-name dependency elsewhere in the workspace is not the package being released.
    python3 -c 'import json, os; name = os.environ["CRATE"]; print(json.dumps({"workspace_root": os.getcwd(), "resolve": {"root": "main"}, "packages": [{"id": "main", "name": name, "dependencies": [{"name": d, "kind": None} for d in os.environ["DEPS"].split()]}, {"id": "other", "name": name, "dependencies": [{"name": "sibling-only", "kind": None}]}]}))' ;;
  # Like cyclonedx-gomod, the module version comes from the tag in the enclosing git work tree.
  "go run") V=$(git describe --tags 2>/dev/null) write "$(after -output "$@")" ;;
  "go mod") [ "$2 $3" != "edit -json" ] || { [ -z "${FAIL_EDIT:-}" ] || exit 1; echo '{"Tool": [{"Path": "golang.org/x/vuln/cmd/govulncheck"}]}'; } ;;
  "go list")
    if [ -n "${REAL_GO:-}" ]; then exec "$REAL_GO" "$@"; fi
    if [ -n "${SIBLING_DEP:-}" ] && [ "${!#}" = "./..." ]; then printf '%s' "$SIBLING_DEP"; fi
    printf '%s' "$DEPS" ;;
  *) echo "unexpected: $0 $*" >&2; exit 2 ;;
esac
'''
def run(path, step, work, **extra):
    """Run an export step from WORK, the checkout, with fake package managers in WORK/bin."""
    (work / "bin").mkdir(exist_ok=True)
    for tool in ("uv", "pnpm", "cargo", "go"):
        (work / "bin" / tool).write_text(FAKE)
        (work / "bin" / tool).chmod(0o755)
    (work / ".github/scripts").mkdir(parents=True, exist_ok=True)
    (work / ".github/scripts/check-sbom.sh").write_bytes((out / path.split("/")[0] / ".github/scripts/check-sbom.sh").read_bytes())
    (work / ".github/scripts/check-sbom.sh").chmod(0o755)
    runner = work.parent / "runner"
    (runner / "sbom").mkdir(parents=True, exist_ok=True)
    env = {"PATH": f"{work / 'bin'}:/usr/bin:/bin", "CALLS": str(work / "calls"), "GITHUB_REF_NAME": "v1.2.3",
           "RUNNER_TEMP": str(runner), "GITHUB_WORKSPACE": str(work), **step.get("env", {}), **extra}
    return subprocess.run(["bash", "-c", step["run"]], cwd=work / step.get("working-directory", "."), env=env,
                          capture_output=True, text=True), runner
def tracked_lock(work, content="locked"):
    (work / "Cargo.lock").write_text(content)
    git = ["git", "-c", "core.hooksPath=/dev/null", "-c", "commit.gpgsign=false"]
    env = {k: v for k, v in os.environ.items() if k == "PATH" or k.startswith(("GIT_AUTHOR_", "GIT_COMMITTER_"))}
    env |= {"GIT_CONFIG_GLOBAL": "/dev/null", "GIT_CONFIG_NOSYSTEM": "1"}
    for args in (["init", "-q"], ["add", "Cargo.lock"], ["commit", "-qm", "lock"]):
        subprocess.run(git + args, cwd=work, env=env, check=True)

def steps(path, job, name):
    jobs = yaml.safe_load((out / path).read_text())["jobs"]
    return next(s for s in jobs[job]["steps"] if s.get("name") == name)
cases = [
    ("a/.github/workflows/release.yml", "sbom", "export and check the Python SBOM", "render-me-python-1.2.3", "", ["--no-default-groups --all-extras --format cyclonedx1.5"]),
    ("a/.github/workflows/release.yml", "sbom", "export and check the TypeScript SBOM", "render-me-ts-1.2.3", "", ["sbom --prod --lockfile-only --sbom-format cyclonedx --sbom-type application --sbom-spec-version 1.5"]),
    ("a/.github/workflows/release.yml", "sbom", "export and check the Rust SBOM", "render-me-rust-1.2.3", "render-me", ["--spec-version 1.5 --all-features --target all --no-build-deps"]),
    ("a/.github/workflows/release.yml", "sbom", "export and check the Go SBOM", "render-me-go-1.2.3", "", ["mod edit -droptool=golang.org/x/vuln/cmd/govulncheck", "mod tidy", "mod -type library -json -output-version 1.5"]),
    ("i/.github/workflows/release.yml", "sbom", "export and check the Go SBOM", "1tool-go-1.2.3", "", ["app -json -output-version 1.5"]),
    ("t/.github/workflows/ts-release.yml", "build", "export and check the release SBOM", "sbom/lib-me-1.2.3.tgz", "", ["--sbom-type library --sbom-spec-version 1.5"]),
    ("cl/.github/workflows/rust-release.yml", "build", "export and check the release SBOM", "sbom/crates-lib-1.2.3", "crates-lib", ["--spec-version 1.5 --all-features --target all --no-build-deps"]),
]
for path, job, name, stem, crate, flags in cases:
    step = steps(path, job, name)
    for count, dependencies, ok in [(0, "dep\n", False), (0, "", True), (2, "dep\n", True)]:
        with tempfile.TemporaryDirectory() as tmp:
            work = pathlib.Path(tmp) / "checkout"
            work.mkdir()
            if crate:
                tracked_lock(work)
            (work / "package.json").write_text(json.dumps({"dependencies": {d: "1" for d in dependencies.split()}}))
            (work / "dist-pack").mkdir()
            (work / "dist-pack/lib-me-1.2.3.tgz").touch()
            # The step runs from the checkout root here, whatever its working-directory.
            result, runner = run(path, {**step, "working-directory": "."}, work, N=str(count), DEPS=dependencies, CRATE=crate)
            assert (result.returncode == 0) == ok, (path, name, count, dependencies, result)
            calls = (work / "calls").read_text()
            assert all(flag in calls for flag in flags), (path, name, calls)
            if ok:
                written = list(runner.glob("sbom/*.cdx.json")) + list(work.glob("sbom/*.cdx.json"))
                assert [p.name for p in written] == [pathlib.Path(stem).name + ".cdx.json"], (path, name, written)

# Both Rust exports validate the tagged lock before the exporter could update it. Refuse an
# absent, stale, untracked or rewritten lock. A tracked valid lock is covered by cases above.
for path, job, name, _, crate, _ in cases:
    if not crate:
        continue
    export = {**steps(path, job, name), "working-directory": "."}
    for fault in ("missing", "stale", "untracked", "rewritten"):
        with tempfile.TemporaryDirectory() as tmp:
            work = pathlib.Path(tmp) / "checkout"
            work.mkdir()
            if fault in ("stale", "rewritten"):
                tracked_lock(work)
            elif fault == "untracked":
                subprocess.run(["git", "init", "-q", str(work)], check=True)
                (work / "Cargo.lock").write_text("untracked")
            env = {"STALE_LOCK": "1"} if fault == "stale" else {"REWRITE_LOCK": "1"} if fault == "rewritten" else {}
            result, _ = run(path, export, work, N="1", DEPS="dep", CRATE=crate, **env)
            calls = (work / "calls").read_text().splitlines()
            assert result.returncode and calls[0] == "cargo metadata --locked --all-features --format-version 1", (fault, result, calls)
            assert any(line.startswith("cargo cyclonedx") for line in calls) == (fault == "rewritten"), (fault, calls)

# The binary export checks only the main package. Use real go list when available, with
# a locally replaced dependency that only a sibling package imports (no module downloads).
go_bin = "i/.github/workflows/release.yml"
go_export = steps(go_bin, "sbom", "export and check the Go SBOM")
with tempfile.TemporaryDirectory() as tmp:
    work = pathlib.Path(tmp) / "checkout"
    (work / "other").mkdir(parents=True)
    (work / "dep").mkdir()
    (work / "go.mod").write_text("module example.org/app\n\ngo 1.24\n\nrequire example.org/dep v0.0.0\nreplace example.org/dep => ./dep\n")
    (work / "dep/go.mod").write_text("module example.org/dep\n\ngo 1.24\n")
    (work / "main.go").write_text("package main\nfunc main() {}\n")
    (work / "dep/dep.go").write_text("package dep\n")
    (work / "other/other.go").write_text('package other\nimport _ "example.org/dep"\n')
    env = {"GOTOOLCHAIN": "local", "GOENV": "off", "GOPROXY": "off", "GOSUMDB": "off",
           "GOFLAGS": "-buildvcs=false", "GOCACHE": str(work / "cache")}
    if real_go := shutil.which("go"):
        env["REAL_GO"] = real_go
    result, _ = run(go_bin, go_export, work, N="0", DEPS="", SIBLING_DEP="example.org/dep", **env)
    assert result.returncode == 0, result
    assert (work / "calls").read_text().splitlines()[-1].endswith(" .")
    # Negative control: scanning the entire module would find the sibling's dependency.
    red = {**go_export, "run": go_export["run"].replace("' . |", "' ./... |")}
    result, _ = run(go_bin, red, work, N="0", DEPS="", SIBLING_DEP="example.org/dep", **env)
    assert result.returncode and "lists no components" in result.stdout, result

# The Go library export stops when `go mod edit -json` fails, and reads the module version from
# git also when the module is nested below the checkout root.
go_step = steps("a/.github/workflows/release.yml", "sbom", "export and check the Go SBOM")
with tempfile.TemporaryDirectory() as tmp:
    work = pathlib.Path(tmp) / "checkout"
    work.mkdir()
    result, _ = run("a/.github/workflows/release.yml", go_step, work, N="1", DEPS="", FAIL_EDIT="1")
    assert result.returncode != 0 and "droptool" not in (work / "calls").read_text(), result
nested = out / "sbom-go/n/.github/workflows/release.yml"
go_step = next(s for s in yaml.safe_load(nested.read_text())["jobs"]["sbom"]["steps"] if s.get("name") == "export and check the Go SBOM")
assert go_step["working-directory"] == "pkg/lib", go_step
with tempfile.TemporaryDirectory() as tmp:
    work = pathlib.Path(tmp) / "checkout"
    (work / "pkg/lib").mkdir(parents=True)
    git = ["git", "-C", str(work), "-c", "commit.gpgsign=false", "-c", "tag.gpgsign=false"]
    subprocess.run(git + ["init", "-q"], check=True)
    subprocess.run(git + ["commit", "-q", "--allow-empty", "-m", "release"], check=True)
    subprocess.run(git + ["tag", "v1.2.3"], check=True)
    result, runner = run("a/.github/workflows/release.yml", go_step, work, N="1", DEPS="")
    assert result.returncode == 0, result
    written = json.loads((runner / "sbom/nest-go-go-1.2.3.cdx.json").read_text())
    assert written["metadata"]["component"].get("version") == "v1.2.3", written["metadata"]

# The release.yml jobs: only attest holds the OpenID Connect token and it runs no project code;
# the release job waits for it and verifies every SBOM before the draft exists.
for render in ("a", "i", "s"):
    jobs = yaml.safe_load((out / render / ".github/workflows/release.yml").read_text())["jobs"]
    assert list(jobs) == ["sbom", "attest", "release"], jobs.keys()
    assert "permissions" not in jobs["sbom"], jobs["sbom"]
    assert jobs["attest"]["permissions"]["id-token"] == "write" and jobs["attest"]["needs"] == "sbom"
    assert not any("run" in s or "checkout" in s.get("uses", "") for s in jobs["attest"]["steps"]), jobs["attest"]
    assert jobs["release"]["needs"] == ["sbom", "attest"] and jobs["release"]["permissions"] == {"contents": "write"}
    assert jobs["sbom"]["outputs"]["notes"] == "${{ steps.notes.outputs.sha256 }}", jobs["sbom"]
    # Notes and tag checks fail in the sbom job, before anything is exported or attested; the
    # release job, which holds the write token, checks nothing out and runs no project script.
    runs = [s.get("run", "") for s in jobs["sbom"]["steps"]]
    notes = next((i for i, r in enumerate(runs) if "release-notes.sh" in r), None)
    assert notes is not None, (render, "the sbom job checks no release notes", runs)
    assert any("verify-tag.sh" in r for r in runs[:notes]) and not any("SBOM" in r for r in runs[:notes]), runs
    assert any("package.json is at" in r for r in runs[:notes]) == (render == "s"), runs
    assert not any("checkout" in s.get("uses", "") or ".github/scripts" in s.get("run", "") for s in jobs["release"]["steps"]), jobs["release"]
    assert any(s.get("with", {}).get("name") == "release-notes" for s in jobs["release"]["steps"]), jobs["release"]
    publish = jobs["release"]["steps"][-1]["run"]
    assert publish.index("gh attestation verify") < publish.index("gh release create"), publish
    assert "--signer-workflow \"$GH_REPO/.github/workflows/release.yml\" --source-ref \"$GITHUB_REF\"" in publish
    assert "$NOTES_SHA256" in publish and jobs["release"]["steps"][-1]["env"]["NOTES_SHA256"] == "${{ needs.sbom.outputs.notes }}"
cr = yaml.safe_load((out / "cr/.github/workflows/release.yml").read_text())["jobs"]
assert list(cr) == ["release"], cr.keys()
# Cargo normally writes the crate under the workspace root's target directory.
# Exercise the exact rendered package step in a nested workspace when Cargo is available.
crate_build = yaml.safe_load((out / "cl/.github/workflows/rust-release.yml").read_text())["jobs"]["build"]
package = next(s["run"] for s in crate_build["steps"] if s.get("run", "").startswith("cargo package"))
assert package == 'cargo package --locked --target-dir "$RUNNER_TEMP/package-target"', package
crate_path = next(s["with"]["path"] for s in crate_build["steps"] if s.get("with", {}).get("name") == "crate")
assert crate_path == "${{ runner.temp }}/package-target/package/crates-lib-*.crate", crate_path
if shutil.which("cargo"):
    with tempfile.TemporaryDirectory() as tmp:
        root = pathlib.Path(tmp)
        crate = root / crate_build["defaults"]["run"]["working-directory"]
        (crate / "src").mkdir(parents=True)
        (root / "Cargo.toml").write_text('[workspace]\nmembers = ["crates/lib"]\nresolver = "2"\n')
        (crate / "Cargo.toml").write_text('[package]\nname = "crates-lib"\nversion = "0.1.0"\ndescription = "Fixture"\nedition = "2021"\nlicense = "MIT"\n')
        (crate / "src/lib.rs").write_text("pub fn value() -> u32 { 1 }\n")
        runner = root / "runner"
        env = dict(os.environ, CARGO_NET_OFFLINE="true", RUNNER_TEMP=str(runner))
        subprocess.run(["cargo", "generate-lockfile", "--offline"], cwd=crate, env=env, check=True, capture_output=True)
        subprocess.run(["bash", "-c", package], cwd=crate, env=env, check=True, capture_output=True)
        artifact_glob = crate_path.removeprefix("${{ runner.temp }}/")
        assert [p.name for p in runner.glob(artifact_glob)] == ["crates-lib-0.1.0.crate"], crate_path

private = (
    ("j/.github/workflows/release.yml", None, ["notes", "release"]),
    ("sbom-private/npm/.github/workflows/ts-release.yml", "publish to npm", ["build", "publish", "release"]),
    ("sbom-private/crates/.github/workflows/rust-release.yml", "publish to crates.io", ["build", "publish", "release"]),
)
for path, publish_step, names in private:
    jobs = yaml.safe_load((out / path).read_text())["jobs"]
    assert list(jobs) == names, (path, jobs.keys())
    assert not any("attestations" in job.get("permissions", {}) for job in jobs.values()), path
    assert not any("actions/attest@" in step.get("uses", "") or step.get("with", {}).get("name") in {"sbom", "provenance"}
                   for job in jobs.values() for step in job["steps"]), path
    if publish_step:
        assert jobs["publish"]["permissions"]["id-token"] == "write", path
        assert any(step.get("name") == publish_step for step in jobs["publish"]["steps"]), path
    else:
        assert "verify-tag.sh" in jobs["notes"]["steps"][1]["run"], path
        assert any(step.get("name") == "refuse a tag that differs from package.json" for step in jobs["notes"]["steps"]), path
    release = jobs["release"]
    assert release["permissions"] == {"contents": "write"}, path
    assert not any("checkout" in step.get("uses", "") for step in release["steps"]), path
    command = release["steps"][-1]
    assert command["env"]["GH_REPO"] == "${{ github.repository }}", path
    assert 'test "$(sha256sum ' in command["run"] and 'gh release create "$TAG" --draft' in command["run"], path
    assert " ./*" not in command["run"], path
# A public-configured project can still be private at tag time. Skip only the attestation
# path then, while verifying the original notes and publishing a notes-only release.
can_attest = "${{ !github.event.repository.private }}"
for path in ("a/.github/workflows/release.yml", "t/.github/workflows/ts-release.yml", "cl/.github/workflows/rust-release.yml"):
    jobs = yaml.safe_load((out / path).read_text())["jobs"]
    if "attest" in jobs:
        assert jobs["attest"]["if"] == can_attest, path
        assert "github.event.repository.private || needs.attest.result == 'success'" in jobs["release"]["if"], path
    else:
        assert all(step["if"] == can_attest for step in jobs["publish"]["steps"]
                   if "actions/attest@" in step.get("uses", "")), path
    for job, spec in jobs.items():
        if job == "attest":
            continue
        for step in spec["steps"]:
            artifact = step.get("with", {}).get("name")
            if artifact in {"sbom", "provenance", "checksums", "crate"} or step.get("with", {}).get("path") == "assets/":
                assert step["if"] == can_attest, (path, job, step)
    command = jobs["release"]["steps"][-1]
    assert command["env"]["ATTACH_ASSETS"] == can_attest, path
    with tempfile.TemporaryDirectory() as tmp:
        work = pathlib.Path(tmp)
        notes = work / ("release/notes" if "attest" in jobs else "notes")
        notes.mkdir(parents=True)
        text = b"Release notes\n"
        (notes / "notes.md").write_bytes(text)
        gh = work / "gh"
        gh.write_text("""#!/bin/bash
set -eu
[ "$GH_REPO" = example.org/test ]
case "$1 $2" in
  'release view') echo 'release not found' >&2; exit 1 ;;
  'release create') [ "$#" -eq 9 ] && [ -f "${9}" ] && echo 'drafted' ;;
  'release edit') echo 'published' ;;
  *) exit 2 ;;
esac
""")
        gh.chmod(0o755)
        env = dict(PATH=f"{work}:/usr/bin:/bin", RUNNER_TEMP=tmp, GH_REPO="example.org/test",
                   ATTACH_ASSETS="false", TAG="v1.2.3", NOTES_SHA256=hashlib.sha256(text).hexdigest())
        command = ["bash", "-c", command["run"]]
        result = subprocess.run(command, cwd=work, env=env, text=True, capture_output=True)
        assert result.returncode == 0 and result.stdout == "drafted\npublished\n", (path, result)
        (notes / "notes.md").write_bytes(b"Changed notes\n")
        result = subprocess.run(command, cwd=work, env=env, text=True, capture_output=True)
        assert result.returncode and "release notes changed" in result.stdout, (path, result)

# ts-release attaches the tarball and SBOM only where it makes the release; beside crates.io it makes none.
for path, attaches in (("t/.github/workflows/ts-release.yml", True), ("cn/.github/workflows/ts-release.yml", False)):
    text = (out / path).read_text()
    assert ("actions/attest@" in text) == attaches and ("pnpm sbom" in text) == attaches, path
    # publish refuses a tarball or SBOM changed after build, before it signs or uploads anything.
    jobs = yaml.safe_load(text)["jobs"]
    record = next(step for step in jobs["build"]["steps"] if step.get("id") == "digest")
    assert jobs["build"]["outputs"]["digest"] == "${{ steps.digest.outputs.value }}", path
    steps = jobs["publish"]["steps"]
    names = [step.get("name") for step in steps]
    refuse = names.index("refuse a package that changed after the build")
    assert steps[refuse]["env"]["EXPECTED"] == "${{ needs.build.outputs.digest }}", path
    assert refuse < names.index("publish to npm"), path
    assert all(refuse < i for i, step in enumerate(steps) if step.get("id") == "attest"), path
    with tempfile.TemporaryDirectory() as tmp:
        build, publish = pathlib.Path(tmp, "build"), pathlib.Path(tmp, "publish")
        (build / "dist-pack").mkdir(parents=True)
        (build / "dist-pack/lib-me-1.2.3.tgz").write_bytes(b"packed bytes")
        if attaches:
            (build / "sbom").mkdir()
            (build / "sbom/lib-me-1.2.3.tgz.cdx.json").write_bytes(b"{}")
        output = pathlib.Path(tmp, "output")
        subprocess.run(["bash", "-c", record["run"]], cwd=build, check=True,
                       env=dict(PATH="/usr/bin:/bin", GITHUB_OUTPUT=str(output)))
        expected = output.read_text().removeprefix("value=").strip()
        assert len(expected) == 64, (path, expected)
        # download-artifact puts the tarball at the top and the SBOM under sbom/.
        publish.mkdir()
        shutil.copy(build / "dist-pack/lib-me-1.2.3.tgz", publish)
        if attaches:
            shutil.copytree(build / "sbom", publish / "sbom")
        command = ["bash", "-c", steps[refuse]["run"]]
        env = dict(PATH="/usr/bin:/bin", EXPECTED=expected)
        subprocess.run(command, cwd=publish, env=env, check=True)
        swapped = [publish / "lib-me-1.2.3.tgz"] + ([publish / "sbom/lib-me-1.2.3.tgz.cdx.json"] if attaches else [])
        for changed in swapped:
            original = changed.read_bytes()
            changed.write_bytes(b"changed bytes")
            result = subprocess.run(command, cwd=publish, env=env, capture_output=True, text=True)
            assert result.returncode and "changed after the build" in result.stdout, (path, changed, result)
            changed.write_bytes(original)
    verify = "verify the npm tarball before publishing"
    assert (verify in names) == attaches, path
    if not attaches:
        continue
    pos = names.index(verify)
    attest = next(i for i, step in enumerate(steps) if step.get("id") == "attest")
    assert attest < pos < names.index("publish to npm")
    assert steps[pos]["if"] == can_attest
    assert steps[pos]["env"]["BUNDLE"] == "${{ steps.attest.outputs.bundle-path }}"
    with tempfile.TemporaryDirectory() as tmp:
        work = pathlib.Path(tmp)
        artifact = work / "lib-me-1.2.3.tgz"
        artifact.write_bytes(b"packed bytes")
        bundle = work / "bundle.json"
        bundle.write_bytes(artifact.read_bytes())
        gh = work / "gh"
        gh.write_text("""#!/bin/bash
set -eu
test "$#" -eq 11
test "$1 $2 $4 $5 $6 $8 $9 ${10}" = 'attestation verify --repo example-org/lib-me --bundle --signer-workflow example-org/lib-me/.github/workflows/ts-release.yml --source-ref'
[ "${11}" = refs/tags/v1.2.3 ] || { echo 'source ref does not match bundle' >&2; exit 1; }
cmp -s "$3" "$7" || { echo 'tarball does not match bundle' >&2; exit 1; }
""")
        gh.chmod(0o755)
        env = dict(PATH=f"{work}:/usr/bin:/bin", GH_REPO="example-org/lib-me",
                   BUNDLE=str(bundle), GITHUB_REF="refs/tags/v1.2.3")
        command = ["bash", "-c", steps[pos]["run"]]
        subprocess.run(command, cwd=work, env=env, check=True)
        wrong_ref = subprocess.run(command, cwd=work, env=dict(env, GITHUB_REF="refs/tags/v1.2.4"),
                                   capture_output=True, text=True)
        assert wrong_ref.returncode and "source ref does not match bundle" in wrong_ref.stderr
        artifact.write_bytes(b"changed bytes")
        mismatch = subprocess.run(command, cwd=work, env=env, capture_output=True, text=True)
        assert mismatch.returncode and "tarball does not match bundle" in mismatch.stderr
PYTEST
