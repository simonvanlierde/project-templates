# project-templates

[![Copier](https://img.shields.io/endpoint?url=https://raw.githubusercontent.com/copier-org/copier/master/img/badge/badge-black.json)](https://github.com/copier-org/copier)
[![CI](https://github.com/simonvanlierde/project-templates/actions/workflows/ci.yml/badge.svg)](https://github.com/simonvanlierde/project-templates/actions/workflows/ci.yml)
[![license](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)
[![release](https://img.shields.io/github/v/release/simonvanlierde/project-templates)](https://github.com/simonvanlierde/project-templates/releases/latest)
[![OpenSSF Scorecard](https://api.scorecard.dev/projects/github.com/simonvanlierde/project-templates/badge)](https://scorecard.dev/viewer/?uri=github.com/simonvanlierde/project-templates)
[![OpenSSF Best Practices](https://www.bestpractices.dev/projects/16002/badge)](https://www.bestpractices.dev/projects/16002)
[![DOI](https://zenodo.org/badge/DOI/10.5281/zenodo.23701980.svg)](https://doi.org/10.5281/zenodo.23701980)

Start a Python, TypeScript, Rust, Go or Docker repo with this [Copier](https://copier.readthedocs.io)
template. Combine stacks as needed. You get local checks, CI with actions pinned to exact
commits, and weekly template update PRs.

[Choose a project type](https://simonvanlierde.com/project-templates/choose/) or go to the
[quick start](#quick-start). If you already use the template, see [what changed](CHANGELOG.md)
and [how to update](docs/updates.md#keeping-your-project-up-to-date).

Research projects start with `CITATION.cff` and a [first-release checklist](docs/setup.md#first-release)
for Zenodo and Software Heritage. [Publishing](docs/setup.md#publishing) covers optional
registry releases without stored registry tokens.

## Data pipelines

List sources in `sources.toml`. The `data-pipeline` kind uses
[sourceledger](https://github.com/simonvanlierde/sourceledger) to record each download's
URL, hash and date on every output row. Checks fail if an output is stale or a source has
no reuse terms. This row comes from `data/processed/example-co2.parquet`:

| source_id | source_url | retrieved_at | vintage | raw_sha256 | Year | Mean | Uncertainty |
| --- | --- | --- | --- | --- | --- | --- | --- |
| example-co2 | `https://raw.githubusercontent.com/datasets/co2-ppm/8c40972…/co2-annmean-mlo.csv` | 2026-10-17T22:30:03Z | datasets/co2-ppm commit 8c40972 | `b1548ededea6f9b7eecac370753de8d8da6e0afafe1041f749a11db78c2e33c4` | 1959 | 315.98 | 0.12 |

The raw and processed data stay out of git, so the repository never redistributes a
source. [Python project kinds](https://simonvanlierde.com/project-templates/python-kinds/#data-pipeline)
lists the files, the CI checks and how to swap in your own sources.

## Quick start

Install [Copier](https://copier.readthedocs.io/en/stable/#installation) 9.19 or later
and [just](https://just.systems). If you have [uv](https://docs.astral.sh/uv/) but no
Copier, use `uvx copier` in place of `copier`. The data pipeline needs uv too.

```sh
mkdir mydata && cd mydata && git init
copier copy --data 'stacks=[python]' --data python_kind=data-pipeline gh:simonvanlierde/project-templates .
just pipeline  # fetch, build and validate the example source
just check
git add -A && git commit -m "chore: scaffold"
```

Then replace the example source in `sources.toml` with your own.

### Any other project

Leave out `--data` so Copier [asks what to generate](docs/usage.md#the-questions).
Install the toolchain for your stack: `uv` for Python, `pnpm` for TypeScript, `cargo` for
Rust or `go` for Go. Follow the generated README for any other tools.

```sh
mkdir myproject && cd myproject && git init
copier copy gh:simonvanlierde/project-templates .
```

Run the setup commands Copier prints for the stacks you chose. Run `just check`, then
commit the scaffold and its lockfiles. CI needs the lockfiles to install dependencies.
After the first push, run `just repo-settings` to protect `main`
([what it sets](docs/setup.md#protecting-main)).

### Updating

`copier update` pulls a new template release into your project as a merge, and a weekly
workflow opens that pull request for you
([how](docs/updates.md#keeping-your-project-up-to-date)). [CHANGELOG.md](CHANGELOG.md) lists
what each release changes and the upgrade steps a breaking one needs.

### Your details

Copier asks for your GitHub user, name and email. A licensed library, or a Python
research or data-pipeline project, also asks for your ORCID iD. These answers have no
defaults, so nobody publishes the template author's details by accident. To have Copier
fill them in, save them once in its
[settings file](https://copier.readthedocs.io/en/stable/settings/):
`~/.config/copier/settings.yml` on Linux, `~/Library/Application Support/copier/settings.yml`
on macOS, or wherever `COPIER_SETTINGS_PATH` points.

```yaml
defaults:
  github_user: your-github-name
  author_name: Your Name
  author_email: you@example.com
  author_orcid: "0000-0000-0000-0000"
```

## Docs

See the [documentation site](https://simonvanlierde.com/project-templates/) for setup,
hosting, and reference. The [OpenSSF badge guide](https://simonvanlierde.com/project-templates/levels/#openssf-best-practices-badge)
shows a project that passed and the steps you still do by hand.

## About this project

- [CONTRIBUTING.md](CONTRIBUTING.md): how to test a template change before you tag it.
- [docs/design.md](docs/design.md): who can change what, the workflows that can publish,
  and the security assurance case.
- [docs/decisions/](docs/decisions/README.md): the decisions behind the template's shape.
- [SECURITY.md](SECURITY.md): how to report a vulnerability and verify a release.
- [GOVERNANCE.md](GOVERNANCE.md): who decides, who can release, and who takes over.
- [Roadmap](https://simonvanlierde.com/project-templates/roadmap/): what is planned for the next year.
- [CODE_OF_CONDUCT.md](CODE_OF_CONDUCT.md): how people treat each other here.
