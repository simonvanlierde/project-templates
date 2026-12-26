# Developing project-templates

How to set up the repository, run its checks, and cut releases. [ARCHITECTURE.md](ARCHITECTURE.md) shows how its parts fit together, and [the README](README.md) is for people using the template.

## Set up

`just check` needs these tools. Where CI pins a version, the table says where to read it:

| Tool | Version or source |
| --- | --- |
| [uv](https://docs.astral.sh/uv/), which runs Copier | any recent release |
| [just](https://just.systems), git and jq | any recent release |
| [prek](https://prek.j178.dev), for the git hooks | `PREK_VERSION` in `.github/workflows/ci.yml` |
| Node | `scripts/pin.sh node_version` |
| pnpm | `scripts/pin.sh pnpm_version` |
| Playwright's Chromium | `scripts/pin.sh playwright_version` |
| cargo, from [Rust](https://rustup.rs) | any recent release |
| Docker, optional | any recent release |
| setsid, fuser and flock, for the site dev-server checks | util-linux and psmisc on Debian and Ubuntu. macOS has none of them, so the render skips those checks there |

Install prek and the browser, then the hooks:

```sh
uv tool install "prek==$(sed -n 's/^ *PREK_VERSION: *//p' .github/workflows/ci.yml)"
pnpm dlx "playwright@$(scripts/pin.sh playwright_version)" install chromium
prek install
```

Without Docker, the render skips the Compose and image checks and prints one line for each. CI runs them. The render runs one job per core. On an otherwise idle 12-core machine, `just check` takes about 6 minutes.

### Test an untagged change

Copier renders the latest tag by default, so your edits do not show up until you tag them. To render your working copy, including uncommitted edits, pass `--vcs-ref=HEAD`.

Point `COPIER_SETTINGS_PATH` at the CI settings file so `--defaults` fills the identity answers that have no default. For this run it replaces your own Copier settings. `uvx` runs Copier at the version CI pins (`COPIER_VERSION` in `.github/workflows/ci.yml`):

```sh
export COPIER_SETTINGS_PATH=$PWD/.github/ci-copier-settings.yml
copier_version=$(sed -n 's/^ *COPIER_VERSION: *//p' .github/workflows/ci.yml)
uvx --exclude-newer "1 week" "copier@$copier_version" copy --defaults --vcs-ref=HEAD . "$(mktemp -d)"
```

Drop `--defaults` to answer the questions yourself. Do not render into the repository root: the output would land among the template files.

### Render real projects from a pushed tag

Rendered from a tag, `.copier-answers.yml` records `_src_path` as `gh:simonvanlierde/project-templates`, so `copier update` works on any machine. Rendered from any other local commit, it keeps your local path, which leaks your home directory and breaks `copier update` everywhere else. Render a real project from a pushed tag, or fix `_src_path` and `_commit` by hand.

To test an update against a local checkout, point `_src_path` at it for that run, as the CI `update` job does.

## Check

`just check` runs the git hooks, strict docs build, docs page weights, chooser checks, and render checks that CI runs. The render includes uncommitted edits. Locally, the `audit` area skips jactionlint and the Renovate validator when they are not installed; CI fails instead. CI also runs `scripts/check-browser.sh`, the browser checks over the built sites and docs. [ARCHITECTURE.md](ARCHITECTURE.md#checks) says what each render area checks.

```sh
just check       # all local checks
just hooks       # git hooks on all files
just render      # render checks across all answer sets
just docs        # strict docs build and page-weight check
just docs-serve  # preview the documentation at http://localhost:8000
just chooser     # verify every chooser recommendation against the template
```

A failed `just render` keeps its renders and prints the command to rerun one area against them (`scripts/check-render.sh <out> <area>`). That rerun refuses once you edit `template/`, `includes/`, `copier.yml`, `scripts/render/cases.sh`, or the CI Copier settings: render the cases into a new directory then.

When prek waits on a lock that another repo's hooks hold on its shared cache, give the run its own cache with `PREK_HOME="$(mktemp -d)" just render`: about a minute slower, and 1.1 GB of disk.

A change that must not alter output: `just render-diff main`. It renders every case's answers at `main` and at your working tree, and prints any difference.

The render script checks which files each answer set produces, not the generated projects' own checks (CI runs those for each stack and kind). To run a generated project's checks locally, render into a directory and check it there:

```sh
out=$(mktemp -d) && scripts/check-render.sh "$out"
cd "$out/a" && git init -q && just py-sync py-check
```

## Add a question

A new question, answer or generated file touches these places, in one pull request. [ARCHITECTURE.md](ARCHITECTURE.md) explains how they fit together.

1. `copier.yml`: the question, its `help`, and a validator for each answer Copier must refuse. A question that renames or replaces another reads the old answer in its default ([decision 0015](docs/decisions/0015-old-answers-are-read-in-defaults.md)).
2. `template/`: the files. A file that only some answers get has the condition in its name.
3. `scripts/render/cases.sh`: a render that sets the answer, as a `--data` on a case or as a new case. The `coverage` area fails when a template file lands in no render.
4. The area file in `scripts/render/` for that part of the output: check the files the answer adds or removes, and their contents. A refused answer goes in `scripts/render/refusals.sh`.
5. `docs/usage.md`: a row in the questions table. The `doc-facts` hook fails without it.
6. `docs/assets/chooser.mjs`, when a chooser profile sets the answer. `just chooser` renders every profile.
7. `CHANGELOG.md` under `[Unreleased]`, with **Breaking** when an existing project must act.

## Maintainer tasks

### Repository rulesets and Pages

The branch and tag rulesets live in `.github/rulesets/`. After editing one, apply it with:

```sh
gh api -X PUT repos/simonvanlierde/project-templates/rulesets/<id> --input <file>
```

List ruleset IDs with `gh api repos/simonvanlierde/project-templates/rulesets`.

The docs workflow deploys `docs/` to GitHub Pages on pushes to `main`. Enable Settings > Pages > Build and deployment > Source: GitHub Actions before the first deploy.

### Release

`copier update` only sees tagged releases. Tag this repo after each change you want projects to receive, and add an entry to [CHANGELOG.md](CHANGELOG.md) (its intro explains version bumps).

An entry is at most two sentences: what changed for a project, then the action the project must take, if any. Details go in the linked docs or pull request. Leave out "nothing else to do": the changelog's intro already says a release is taken with `copier update`.

Each **Breaking** entry needs a bullet under the section's "Upgrade steps:" that says what a project must run or change. `scripts/check-release-fixtures.sh` fails when `[Unreleased]` has fewer upgrade steps than **Breaking** entries.

1. Move `[Unreleased]` entries in `CHANGELOG.md` under `## [X.Y.Z] - YYYY-MM-DD` and add its compare link.
2. Update `version` in `levels.toml` to `X.Y.Z` and run `just levels-doc` (the `levels-doc` hook fails until they match).
3. Update `release` in `zensical.toml` to `X.Y.Z` for the docs site announcement bar.
4. Fetch the release tags, so the chooser checks use the newest stable tag: `git fetch origin 'refs/tags/v*:refs/tags/v*'`. This form leaves other local tags alone, even with `fetch.prunetags` set.
5. Review everything the release ships, fix any issues until a pass finds nothing, then run `just review-stamp` to commit `.github/release-review`, a hash of every file and the commit it covers. It proves the tree has not changed since the stamp was made, not that anyone reviewed it. Merge that PR to `main`.
6. Run `template/.github/scripts/tag-release.sh X.Y.Z`. It refuses `main` without a fresh stamp, signs `vX.Y.Z` on `origin/main` with your SSH key, and pushes it.

The release workflow then creates an immutable GitHub release from that version's CHANGELOG section (do not create one by hand first). It refuses tags not signed by a key in `.github/allowed_signers` on `main`, a tree that no longer matches its review stamp, or a missing CHANGELOG section.
