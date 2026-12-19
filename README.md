# project-templates

[![Copier](https://img.shields.io/endpoint?url=https://raw.githubusercontent.com/copier-org/copier/master/img/badge/badge-black.json)](https://github.com/copier-org/copier)
[![CI](https://github.com/simonvanlierde/project-templates/actions/workflows/ci.yml/badge.svg)](https://github.com/simonvanlierde/project-templates/actions/workflows/ci.yml)
[![license](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)
[![release](https://img.shields.io/github/v/release/simonvanlierde/project-templates)](https://github.com/simonvanlierde/project-templates/releases/latest)
[![OpenSSF Scorecard](https://api.scorecard.dev/projects/github.com/simonvanlierde/project-templates/badge)](https://scorecard.dev/viewer/?uri=github.com/simonvanlierde/project-templates)
[![OpenSSF Best Practices](https://www.bestpractices.dev/projects/16002/badge)](https://www.bestpractices.dev/projects/16002)
[![DOI](https://zenodo.org/badge/DOI/10.5281/zenodo.23701980.svg)](https://doi.org/10.5281/zenodo.23701980)

Start a Python, TypeScript, Rust, Go or Docker repo with this [Copier](https://copier.readthedocs.io)
template. Combine stacks as needed. Every project gets local checks, CI with actions pinned
to commit SHAs, and weekly template update PRs.

[Choose a project type](https://simonvanlierde.com/project-templates/choose/) or jump to the
[quick start](#quick-start). Already using the template? See [what changed](CHANGELOG.md)
and [how to update](https://simonvanlierde.com/project-templates/updates/#keeping-your-project-up-to-date).

Licensed research and data-pipeline repos start with `CITATION.cff`. Public repos also get a
[first-release checklist](https://simonvanlierde.com/project-templates/setup/#first-release)
for Zenodo and Software Heritage.
[Publishing](https://simonvanlierde.com/project-templates/setup/#publishing) covers optional
registry releases without stored tokens.

## Quick start

Install [Copier](https://copier.readthedocs.io/en/stable/#installation) 9.19+,
[just](https://just.systems), [GitHub CLI (`gh`)](https://cli.github.com/) (for `just repo-settings`),
and the toolchain for your stack (`uv` for Python, `pnpm` for TypeScript, `cargo` for Rust,
or `go` for Go). Non-TypeScript stacks also use [uv](https://docs.astral.sh/uv/) to install
git hooks (`prek`). If you have `uv` but not Copier, use `uvx copier` instead of `copier`.

Create an empty repo and run Copier:

```sh
mkdir myproject && cd myproject && git init -b main
copier copy gh:simonvanlierde/project-templates "$PWD"
```

Copier [asks what to generate](https://simonvanlierde.com/project-templates/usage/#the-questions).
To skip the interactive picks, get a pre-filled command from
[Help me choose](https://simonvanlierde.com/project-templates/choose/).

After Copier finishes:

1. Follow `## Set up` in the generated `DEVELOPMENT.md` to install dependencies, git hooks, and any stack tools. On older renders without that file, see Development in the generated README.
2. Run `just check` to verify the scaffold.
3. Commit the files and lockfiles, then create the GitHub repo and push.
   CI needs the lockfiles to install dependencies.
   The git hooks accept a [Conventional Commits](https://www.conventionalcommits.org/) subject
   in the imperative, with a sign-off (`-s`):

   ```sh
   git add -A
   git commit -s -m "chore: add project scaffold"
   gh repo create --source . --push --private   # or --public
   just repo-settings
   ```

   `just repo-settings` protects `main`
   ([what it sets](https://simonvanlierde.com/project-templates/setup/#protecting-main)).
4. Set up [the update App](https://simonvanlierde.com/project-templates/updates/#the-update-app) once for all your repos.
   Without it, a template update that changes `.github/workflows/` arrives as an issue, not a pull request.

### Updating

`copier update` merges a new template release into your project. A weekly workflow opens
that PR for you
([how updates work](https://simonvanlierde.com/project-templates/updates/#keeping-your-project-up-to-date)).
Check [CHANGELOG.md](CHANGELOG.md) for what changed and any breaking upgrade steps.

### Your details

Copier asks for your GitHub username, name and email. Licensed libraries and Python
research or data-pipeline projects also ask for your ORCID iD. These fields have no
defaults, so nobody publishes the wrong details by accident.

Save them once in Copier's [settings file](https://copier.readthedocs.io/en/stable/settings/)
so you don't retype them:

- Linux: `~/.config/copier/settings.yml`
- macOS: `~/Library/Application Support/copier/settings.yml`
- Custom: wherever `COPIER_SETTINGS_PATH` points

```yaml
defaults:
  github_user: your-github-name
  author_name: Your Name
  author_email: you@example.com
  author_orcid: "0000-0000-0000-0000"
```

## Docs

See the [documentation site](https://simonvanlierde.com/project-templates/) for setup,
hosting, Python project kinds and reference docs. The
[OpenSSF badge guide](https://simonvanlierde.com/project-templates/levels/#openssf-best-practices-badge)
lists the steps needed to earn a badge.

## About this project

- [CONTRIBUTING.md](CONTRIBUTING.md): report bugs, submit pull requests, and sign off commits.
- [DEVELOPMENT.md](DEVELOPMENT.md): set up the repo, run checks, and cut releases.
- [Architecture and security](https://simonvanlierde.com/project-templates/design/): actors, publishing workflows, and security assurance case.
- [Architecture decisions](https://simonvanlierde.com/project-templates/decisions/): the choices behind the template's shape.
- [SECURITY.md](SECURITY.md): report a vulnerability and verify a release.
- [GOVERNANCE.md](GOVERNANCE.md): who maintains the repo and how releases work.
- [Roadmap](https://simonvanlierde.com/project-templates/roadmap/): planned and out-of-scope work.
- [CODE_OF_CONDUCT.md](CODE_OF_CONDUCT.md): community standards.
