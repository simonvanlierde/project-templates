# Contributing

To report a bug or ask for a feature, open an
[issue](https://github.com/simonvanlierde/project-templates/issues) with the Copier
answers you used and what the render did. Report a vulnerability as
[SECURITY.md](SECURITY.md) says, not in an issue. [docs/design.md](docs/design.md)
describes who acts on a generated project and what render and update do. Everyone here
follows the [code of conduct](CODE_OF_CONDUCT.md).

## Set up and check

[DEVELOPMENT.md](DEVELOPMENT.md) says how to install the tools, render an untagged change,
and run `just check`. [ARCHITECTURE.md](ARCHITECTURE.md) shows how the questions, the
template files and the checks fit together.

The hooks in [.pre-commit-config.yaml](.pre-commit-config.yaml) are the coding standards:
shellcheck and shfmt for shell, yamllint and yamlfmt for YAML, rumdl for Markdown,
zizmor and jactionlint for workflows, and committed for commit messages. The generated
projects' own linters, such as ruff and biome, run in CI on each render.

## Add a test with each change

A change comes with tests. One that adds a question, an answer, or a generated file
follows the [Add a question](DEVELOPMENT.md#add-a-question) checklist, which says where
its render and its checks go. A bug fix adds a test that fails without the fix. Fix each
warning a hook or linter gives, or silence it where it occurs and say why.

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

A ruleset on `main` requires two checks: `DCO sign-off`, and `ci ok`, which passes only
when every job in `.github/workflows/ci.yml` passes. Those jobs include `git hooks`,
`renovate extract`, the render checks and each stack's own job. GitHub's auto-merge
lands a pull request once both checks pass, which is also how Renovate's non-major
updates merge.

## Who maintains this

[GOVERNANCE.md](GOVERNANCE.md) names the maintainer, who can merge and release, and what
happens if he is unavailable.
