# Architecture

How the parts of this repository fit together, for people changing it. [DEVELOPMENT.md](DEVELOPMENT.md) has the commands. [docs/design.md](docs/design.md) is the page for users: who acts on a generated project, and which workflows hold tokens.

## Map

Copier reads the questions in `copier.yml` and renders `template/` into a new project. `scripts/check-render.sh` renders every answer set in `scripts/render/cases.sh` and checks the output. The docs site is built from `docs/`. The repository runs the hooks and workflows that it renders.

| Path | Holds |
| --- | --- |
| `copier.yml` | the questions, validators, computed answers, and which files an update leaves alone |
| `template/` | the files of a generated project. `*.jinja` files render; the others copy as they are |
| `includes/` | Jinja blocks that several template files, or this repo, include |
| `scripts/check-render.sh` | the render checks: renders the cases, then runs the areas over them |
| `scripts/render/` | one file per render area |
| `scripts/pin.sh` | prints the default of a version question in `copier.yml`, for the justfile and CI |
| `docs/`, `zensical.toml`, `docs-overrides/` | the docs site, with the chooser in `docs/assets/chooser.mjs` |
| `docs/decisions/` | decision records |
| `levels.toml` | the level ladder. `just levels-doc` writes its table into `docs/levels.md` |
| `.github/workflows/ci.yml` | CI for this repo, and the versions of the tools CI runs |

## From an answer to a file

A file that only some answers get has the condition in its name. Copier writes nothing when the name renders empty. For example, `public=false` leaves out the community files:

1. `copier.yml` asks `public`.
2. `template/.github/{% if public %}SECURITY.md{% endif %}.jinja` renders to an empty name when `public` is false, so the project gets no `SECURITY.md`.
3. Case `b` in `scripts/render/cases.sh` renders with `public=false`.
4. `scripts/render/repo.sh` checks every render: the community files are there exactly when its answers file says `public: true`.

A generated project owns some files after the first render, and others are samples it can delete. [Decision 0016](docs/decisions/0016-owned-and-sample-files.md) says how `copier.yml` sorts them, so that an update keeps the project's changes. A question that renames or replaces another reads the old answer in its default, for three minor releases ([decision 0015](docs/decisions/0015-old-answers-are-read-in-defaults.md)).

## Checks

`just check` runs the git hooks, the strict docs build, the docs page weights, the chooser checks and the render checks. [Decision 0017](docs/decisions/0017-render-once-bash-check-harness.md) records the design of the render checks.

The `cases` area renders every answer set once, in parallel, into one output directory. Case `e` renders from a tag in a private clone, so no tag lands in the repo. Every other area but `refusals` reads those renders:

| Area | Checks |
| --- | --- |
| `cases` | renders the answer sets; holds the checks that must see a render before another area changes it |
| `refusals` | each answer a validator must refuse is refused |
| `coverage` | every file in `template/` lands in at least one render |
| `parse` | every render parses, and every workflow keeps its caches off pull requests |
| `release` | the changelog, `just release`, the release workflows and their tag checks |
| `ci` | the CI workflows and badges: pins, Scorecard, citations and each feature in `extras` |
| `stacks` | each stack's layouts, bots, publishing workflows, licences and Docker |
| `web` | the web app |
| `site` | the static site, the docs site and their deploys |
| `hooks` | the generated git hooks, run for real |
| `recipes` | the just recipes and the tests each kind gets |
| `repo` | `just repo-settings` against a fake `gh`, community files and badges |
| `audit` | zizmor, jactionlint and the schema and Renovate validators over every cases render |
| `update` | `copier update` across releases, and the update workflow |

An area runs alone, or again on the same output. It builds or edits only in its own copy of a render. Each run of `scripts/check-render.sh` first removes what an earlier area left beside the renders. After each area, it audits the workflows of any render that the area added.

A new area goes into `all_areas` in `scripts/check-render.sh` and into one group of the `render-checks` job in `ci.yml`. `scripts/test-render-inputs.sh`, which the `refusals` area runs, fails when the two disagree.

CI renders the cases once and uploads them. The `render-checks` groups each check their own copy, and the `sites` group also runs `scripts/check-browser.sh` over the built sites and docs. CI also runs each stack's own checks on a render.

## Rules the checks hold

- Edit `template/`, never a render.
- Every file in `template/` lands in a render (`coverage`).
- Every question Copier asks has a row in `docs/usage.md` (the `doc-facts` hook).
- No tracked path is longer than 190 characters, so a Windows checkout works (`scripts/check-render.sh`).

## Decisions

[docs/decisions/README.md](docs/decisions/README.md) lists every record. Read it before you change the template's structure. A choice that is costly to reverse gets a new record.
