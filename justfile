# Task runner: https://just.systems. `just` lists the recipes, `just <name>` runs one.

# List the recipes (what a bare `just` runs).
default:
    @just --list

# CI is the source of truth. It also runs the generated projects' own checks, which are too
# slow for here, and scripts/check-browser.sh. The render's audit area skips jactionlint and
# the Renovate validator when they are not installed.

# Run the git hooks, strict docs build, page weights, chooser and render checks before you push.
check: hooks docs docs-page-weight chooser render

# Run every git hook over the whole repo, as the `git hooks` job does.
hooks:
    prek run -a

# The render includes uncommitted edits. It tags HEAD only in a private clone, so runs can
# overlap in one worktree or many.

# Render the answer sets in scripts/render/cases.sh and check the output.
render:
    #!/usr/bin/env bash
    set -euo pipefail
    out=$(mktemp -d)
    # Keep the renders of a failed run to look at, and to rerun one area against.
    trap 'rc=$?; if [ "$rc" -eq 0 ]; then rm -rf "$out"; else echo "renders kept in $out; rerun an area with: scripts/check-render.sh $out <area>; delete it when done" >&2; fi' EXIT
    scripts/check-render.sh "$out"

# Diff every case render at a ref against the working tree: no output means byte-identical.
render-diff ref="main":
    #!/usr/bin/env bash
    set -euo pipefail
    out=$(mktemp -d)
    trap 'rc=$?; if [ "$rc" -eq 0 ]; then rm -rf "$out"; else echo "renders kept in $out" >&2; fi' EXIT
    scripts/render-diff.sh {{ quote(ref) }} "$out"

# Stamp a hash of every file in HEAD after the release review; tag-release.sh and the release workflow refuse a tree that changed since.
review-stamp:
    #!/usr/bin/env bash
    set -euo pipefail
    if template/.github/scripts/review-stamp.sh --check HEAD 2>/dev/null; then
        echo "The release review stamp already matches HEAD: nothing to commit"
        exit 0
    fi
    # The commit goes on the second line, so the tag step can name the diff since the review.
    stamp=$(template/.github/scripts/review-stamp.sh)
    printf '%s\n%s\n' "$stamp" "$(git rev-parse HEAD)" >.github/release-review
    git add .github/release-review
    git commit -s -m "chore: record the release review" -- .github/release-review

# Write the Levels table in docs/levels.md from levels.toml; `--check` fails when it is stale.
levels-doc *args:
    uv run scripts/levels_doc.py {{ args }}

# Check a repo against levels.toml and print its results as JSON (docs/levels.md#checking-a-repo).
check-level *args:
    uv run scripts/check_level.py {{ args }}

# Keep the docs builder on the version that new projects receive.
zensical_version := `scripts/pin.sh zensical_version`

# Build docs/ into _docs/; warnings fail the build.
docs:
    uvx --exclude-newer "1 week" zensical@{{zensical_version}} build --strict

# Fail when a page in _docs/ is over its first-visit weight budget. The script is the one
# rendered sites run; its .jinja name is why node reads it from stdin. Run after `just docs`.
docs-page-weight:
    node --input-type=module - _docs /project-templates < includes/page-weight.mjs.jinja

playwright_version := `scripts/pin.sh playwright_version`

# Render scripts/og-card.html to docs/assets/og.png and put its hash in the og:image URL,
# since link previews cache by URL. Needs Chromium: `pnpm dlx playwright@<version> install chromium`.
og-card:
    pnpm dlx playwright@{{ playwright_version }} screenshot --viewport-size=1200,630 "file://$PWD/scripts/og-card.html" "$PWD/docs/assets/og.png"
    sed -E -i.bak "s/og\.png(\?v=[0-9a-f]+)?\"/og.png?v=$(shasum -a 256 docs/assets/og.png | cut -c1-8)\"/" zensical.toml && rm zensical.toml.bak

# Serve docs/ at http://localhost:8000, rebuilt on each save.
docs-serve:
    uvx --exclude-newer "1 week" zensical@{{zensical_version}} serve

# Check chooser recommendations against the released template and the current code.
chooser:
    node --test scripts/test-chooser.mjs
    node scripts/check-chooser-renders.mjs
