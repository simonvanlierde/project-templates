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

`copier update` only sees tagged releases. Tag this repo after each change you want projects
to receive, and add an entry to [CHANGELOG.md](CHANGELOG.md) (its intro explains version
bumps).

Release steps:

1. Move `[Unreleased]` entries in `CHANGELOG.md` under `## [X.Y.Z] - YYYY-MM-DD` and add its
   compare link.
2. Update `version` in `levels.toml` to `X.Y.Z` and run `just levels-doc` (the `levels-doc`
   hook fails until they match).
3. Update `release` in `zensical.toml` to `X.Y.Z` for the docs site announcement bar.
4. Fetch release tags so chooser checks use the newest stable tag.
5. Review everything the release ships, fix any issues until a pass finds nothing, then run
   `just review-stamp` to commit `.github/release-review` (a hash of all reviewed files).
   Merge that PR to `main`.
6. Run `template/.github/scripts/tag-release.sh X.Y.Z`. It refuses `main` without a fresh
   stamp, signs `vX.Y.Z` on `origin/main` with your SSH key, and pushes it.

The release workflow then creates an immutable GitHub release from that version's CHANGELOG
section (don't create one by hand first). It refuses tags not signed by a key in
`.github/allowed_signers` on `main` or missing a CHANGELOG section.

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

Every commit in a PR needs a `Signed-off-by:` line confirming you wrote the change or have
the right to submit it under the MIT license
([Developer Certificate of Origin 1.1](https://developercertificate.org/)).

- Use `git commit -s` (the `dco-signoff` hook and `dco` workflow reject unsigned commits,
  including the maintainer's; bot-authored PR commits are exempt, but human commits on a
  bot branch are checked).
- To sign off existing commits:

  ```sh
  git fetch origin
  git rebase --signoff origin/main
  ```

  From a fork, use your upstream remote instead of `origin`. If you already pushed, update
  the branch with `git push --force-with-lease`.

## How pull requests merge

A ruleset on `main` requires the `ci ok`, `git hooks`, `renovate extract` and `DCO sign-off`
checks. GitHub's auto-merge lands a pull request once they pass, which is also how Renovate's
non-major updates merge.

## Who maintains this

[GOVERNANCE.md](GOVERNANCE.md) names the maintainer, who can merge and release, and what
happens if he is unavailable.
