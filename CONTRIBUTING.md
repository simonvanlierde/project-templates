# Working on the template

To report a bug or ask for a feature, open an
[issue](https://github.com/simonvanlierde/project-templates/issues) with the copier
answers you used and what the render did. Report a vulnerability as
[SECURITY.md](SECURITY.md) says, not in an issue. [docs/design.md](docs/design.md)
describes who acts on a generated project and what render and update do. Everyone here
follows the [code of conduct](CODE_OF_CONDUCT.md).

You need [uv](https://docs.astral.sh/uv/) (it runs copier), [just](https://just.systems),
git, jq, and prek for the hooks (`uv tool install prek`, then `prek install`).

The branch and tag rulesets live in `.github/rulesets/`. After you edit one, apply it with
`gh api -X PUT repos/simonvanlierde/project-templates/rulesets/<id> --input <file>`
(`gh api repos/simonvanlierde/project-templates/rulesets` lists the ids).

## Test an untagged change

Copier renders the latest tag by default, so your edits don't show up until you tag
them. To render your working copy, including uncommitted edits, pass `--vcs-ref=HEAD`.
Point `COPIER_SETTINGS_PATH` at the CI settings file. It fills the identity answers that
have no default, and `--defaults` stops at them without it. For this run it replaces your
own copier settings. uv runs copier at the version CI pins, `COPIER_VERSION` in
`.github/workflows/ci.yml`:

```sh
export COPIER_SETTINGS_PATH=$PWD/.github/ci-copier-settings.yml
copier_version=$(sed -n 's/^ *COPIER_VERSION: *//p' .github/workflows/ci.yml)
uvx "copier@$copier_version" copy --defaults --vcs-ref=HEAD . "$(mktemp -d)"
```

Drop `--defaults` to answer the questions yourself. Don't render into the repository
root: the output would land among the template files.

## Run the checks before you push

`just check` runs the git hooks, strict docs build, docs page weights, chooser checks and render checks CI runs. The render includes
uncommitted edits. The render checks run zizmor and jactionlint over four renders, and CI
over every render, with the CITATION.cff schema check, because `.jinja` files aren't YAML:

```sh
just check
```

`just hooks`, `just render`, `just docs` and `just chooser` run each part alone.
A failed `just render` keeps its renders and prints the command that reruns one area against
them, `scripts/check-render.sh <out> <area>`. It refuses once you edit `template/`, `includes/`, `copier.yml`,
`scripts/render/cases.sh` or the CI copier settings: render the cases into a new directory then.
The chooser checks every recommendation against the released template and current code.
`just docs-serve` previews the documentation at <http://localhost:8000>.
The docs workflow deploys `docs/` to GitHub Pages on pushes to `main`.
Enable Settings > Pages > Build and deployment > Source: GitHub Actions for the first deploy.

The render script checks which files each answer set produces. It doesn't run the
generated projects' own checks. CI does that for each stack and kind. To run one locally,
render into a directory and check it there:

```sh
out=$(mktemp -d) && scripts/check-render.sh "$out"
cd "$out/a" && git init -q && just py-sync py-check
```

The hooks in [.pre-commit-config.yaml](.pre-commit-config.yaml) are the coding standards:
shellcheck and shfmt for shell, yamllint and yamlfmt for YAML, rumdl for Markdown,
zizmor and jactionlint for workflows, and committed for commit messages. The generated
projects' own linters, such as ruff and biome, run in CI on each render.

## Add a test with each change

A change comes with tests. One that adds a question, an answer or a generated file adds
the test that proves it in the same pull request: a case in `scripts/render/`, which
`scripts/check-render.sh` runs, or a step in the CI job for that stack. A bug fix adds a
test that fails without the fix. Fix each warning a hook or linter gives, or silence it where it occurs and say why.

## Tag every change

`copier update` in a generated project only sees tagged releases. Tag this repository
after each change you want projects to receive, and add an entry to
[CHANGELOG.md](CHANGELOG.md). Its introduction says which part of the version to bump.

Before you tag, move the `[Unreleased]` entries under a `## [X.Y.Z] - YYYY-MM-DD`
heading and add its compare link. Set `version` in `levels.toml` to `X.Y.Z` and run
`just levels-doc`: the `levels-doc` hook fails until they match. Set `release` in
`zensical.toml` to `X.Y.Z` too, for the docs site's announcement bar. The chooser checks
automatically use the newest stable local tag, so fetch the release tags first. Review
everything the release ships and fix what the review finds until a pass finds nothing, then
run `just review-stamp`, which commits `.github/release-review`: a hash of every file the
review covered. Merge that. Then run `template/.github/scripts/tag-release.sh X.Y.Z`.
It refuses a `main` with no stamp, or one that changed after it, and names the diff to review.
It signs the tag `vX.Y.Z` on `origin/main` with your SSH signing key and pushes it, which
runs the release workflow. The workflow publishes a GitHub release with that version's
section as its notes. It refuses a tag not signed with a key in `.github/allowed_signers` on
`main`, or one with no CHANGELOG section, and then publishes nothing. Releases here are immutable, so don't create
one by hand first: the workflow leaves an existing release as it is.

## Write pull requests for any reader

Commit messages and the pull request title, which becomes the squash commit subject, follow
[committed.toml](committed.toml): Conventional Commits, an imperative summary, no period.
The commit-msg hook checks each commit and the `pull request title` check checks the title.
Write the summary in lower case too; nothing checks that. A revert is titled
`revert: <original subject>`: rename the `Revert "..."` title that GitHub's Revert button
writes, or the check fails.

This repository is public. A pull request body is one line on its purpose and a few
bullets on what changed. Leave out steps for the maintainer, such as tagging after the
merge, and long check logs.

## Render real projects from a pushed tag

Rendered from a tag, `.copier-answers.yml` records `_src_path` as
`gh:simonvanlierde/project-templates`, so `copier update` works on any machine. Rendered
from any other local commit, it keeps your local path. That leaks your home directory and
breaks `copier update` everywhere else. Render a real project from a pushed tag, or fix
`_src_path` and `_commit` by hand.

To test an update against a local checkout, point `_src_path` at it for that run, as
the CI `update` job does.

## Sign off your commits

Every commit in a pull request carries a `Signed-off-by:` line, which says you wrote the
change or have the right to submit it under the MIT license: the
[Developer Certificate of Origin 1.1](https://developercertificate.org/). `git commit -s`
adds it, and the commit-msg hook refuses a commit without it. To add it to commits you
already made, run `git fetch origin`, then `git rebase --signoff origin/main`. That works in
a clone of this repository, where `origin` is the only remote. If you work from a fork, use the
remote that points at this repository (often `upstream`) in place of `origin`. If you pushed the
branch already, update it with `git push --force-with-lease`, not a plain `--force`. The `dco` workflow fails any pull request with a commit that lacks
it, the maintainer's included. Commits a bot writes in its own pull request are skipped,
since Renovate adds the line itself. A human commit on a bot's branch is still checked.

## How pull requests merge

A ruleset on `main` requires the `ci ok`, `git hooks`, `renovate extract` and `DCO sign-off`
checks. GitHub's auto-merge lands a pull request once they pass, which is also how Renovate's
non-major updates merge.

## Who maintains this

[GOVERNANCE.md](GOVERNANCE.md) names the maintainer, who can merge and release, and what
happens if he is unavailable.
