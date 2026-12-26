# Use the template

The [README](https://github.com/simonvanlierde/project-templates/blob/main/README.md#quick-start)
shows how to start a project. This page is the reference for template questions, stacks,
monorepos, licenses, and optional features.

Other guides, in the order you usually need them:

- [Setting up the repo](setup.md): public repos, protecting `main`, the About box, and
  publishing.
- [Hosting](hosting.md): static sites, Cloudflare Workers, PR previews, and social cards.
- [Updates](updates.md): template updates, dependency bots, and adopting the template in an
  existing repo.
- [Levels](levels.md): public-repo standards and the OpenSSF badge.

## The questions

A single-stack project asks at most 10 questions (11 for a web app). Answer `yes` to
`customise` for advanced options, or `no` to use defaults.

| Question | Asked when | Effect |
| --- | --- | --- |
| `project_name` | Always | Repo, directory, package, crate, and image names |
| `project_description` | Always | One-line summary for README, metadata, and citations |
| `stacks` | Always | Packages, CI workflows, and `just` recipes |
| `python_kind`, `ts_kind`, `rust_kind`, `go_kind` | Stack selected | Package layout and CI setup |
| `web_framework` | `ts_kind=web-app` | React, Preact (smaller bundle), or Svelte 5 |
| `user_data` | `ts_kind=web-app` | Controls privacy statement and terms page ([Legal pages](#legal-pages)) |
| `public` | Always | Adds `.github/` community files and defaults license to MIT |
| `github_user`, `author_name`, `author_email` | Always | Repo URLs, badges, licenses, and metadata |
| `customise` | Always | `yes` asks advanced questions; `no` takes defaults |
| `author_orcid` | Licensed `library`, or Python `research`/`data-pipeline` | Citation metadata |
| `docker_image` | `docker` + `python` selected | Builds a Python image and Compose service; `no` gives a [Compose-only repo](#compose-only-repos) |

Identity answers have no defaults. Skip prompts with `--data` or `--data-file`:

```sh
copier copy --data 'stacks=[python]' --data python_kind=research gh:simonvanlierde/project-templates "$PWD"
copier copy --data-file answers.yml gh:simonvanlierde/project-templates "$PWD"
```

### Advanced questions (`customise=yes`)

| Question | Default |
| --- | --- |
| `license`, `copyright_year` | MIT if `public`, else none; current year |
| `data_license` | CC-BY-4.0 (`research`), CC0-1.0 (`data-pipeline`), none without a license ([Licenses](#licenses)) |
| `python_dir`, `ts_dir`, `rust_dir`, `go_dir` | `.` (repo root) |
| `python_layout` | `src` (`src/<module>`); use `flat` when [adopting an existing package](updates.md#adopting-the-template-in-an-existing-python-package) |
| `dependency_bot` | Dependabot |
| `site`, `site_host` | None; GitHub Pages (`cloudflare` deploys to a Worker) ([Static site](hosting.md#static-site)) |
| `public_data` | Off; adds CORS headers for `/data/*` in `_headers` ([Interface and public data](hosting.md#interface-and-public-data)) |
| `robots_txt` | Off; Worker sites and root web apps ship `robots.txt` automatically; `yes` adds it to Pages sites and sub-path apps ([Crawler policy](hosting.md#crawler-policy)) |
| `worker` | Off; adds a Worker script for `/api/*` ([Worker script](hosting.md#worker-script)) |
| `extras` | `cold_install` (tests README install in a clean container) at `standard`/`community`, plus `platforms` for CLIs and libraries; else none ([Optional features](#optional-features)) |
| `level` | `standard` for public licensed repos ([Levels](levels.md)) |
| `decision_records` | On for `web-service`, `data-pipeline`, `web-app`, Compose-only, and `community` ([Decision records](#decision-records)) |
| `module_name`, `go_module` | Derived from `project_name` and `github_user` |
| `python_version`, `python_min`, `node_version`, `go_version` | Current stable releases (`python_min` is two minor versions below, and at least 3.13 as SPEC 0 asks) |
| `rust_version` | Crate MSRV (`rust-version` in `Cargo.toml`), current stable minor by default |
| `docs_deploy` | On with `docs_site`; `false` when another workflow publishes the docs ([Documentation site](#documentation-site)) |
| `python_api` | On with a Zensical docs site; asked when publishing to PyPI ([API-break check](#api-break-check)) |
| `publish_to_pypi`, `publish_to_npm`, `publish_to_crates`, `publish_to_ghcr` | Off ([Publishing](setup.md#publishing)) |
| `python_release_asset_dirs` | Empty; extra GitHub release asset folders for PyPI releases ([Publishing](setup.md#publishing)) |
| `app_port` | `8000` |
| `site_url` | `https://<project>.<github_user>.workers.dev` (`<project>-site` for Cloudflare sites). Use another host for a [custom domain](hosting.md#custom-domains), or end with a path for [an app under a path](hosting.md#an-app-under-a-path) |

`copier update` keeps earlier answers even when `customise` is `no`. Change one setting with
`copier update --data <key>=<value>`, or prompt for one with `copier update --ask <key>`.

### Starting answers for a common repo

[Help me choose](choose.md) asks what you are building and prints a ready `copier copy`
command with the stack and kind filled in. Copier still prompts for identity fields, and
`--data` overrides single answers.

### Layering another template

You can layer an organisation template (telemetry, contacts, org defaults) on top of this one
by giving it its own answers file (`_answers_file: .copier-answers.<name>.yml` in its
`copier.yml`). Commit this template's render first, then copy the layer into the same repo:

```sh
copier copy gh:<org>/<overlay> .
```

Copier takes the overlay's newest tag and writes its answers to `.copier-answers.<name>.yml`.
Commit that too. Update each layer separately with
`copier update --answers-file .copier-answers.<name>.yml`.

## Choosing your stacks

Select any combination of stacks:

| Stack | What it adds |
| --- | --- |
| `python` | Python package with `pyproject.toml`, `src/`, `tests/`, and `uv` ([Python kinds](python-kinds.md)) |
| `ts` | TypeScript package or Vite web app ([TypeScript kinds](#typescript-kinds)) |
| `rust` | Rust crate (library or binary) with strict clippy lints |
| `go` | Go module (library or binary) with `golangci-lint` |
| `docker` | Dockerfile for Python + root `compose.yaml`; without `python`, a [Compose-only repo](#compose-only-repos) |

Each stack adds a CI workflow in `.github/workflows/` and recipes in `just/<stack>.just`.
Every project gets `README.md`, `DEVELOPMENT.md`, `CHANGELOG.md`, `.gitignore`, `.editorconfig`, dependency bot
config, git hooks, and `AGENTS.md`. Licensed projects also get `LICENSE` and `REUSE.toml`.

CLI binaries (Rust, Go, or Python `data-pipeline`) get `docs/accessibility.md` documenting
terminal output (`NO_COLOR`, plain redirected output, error formats). Edit it to match your
program.

With `decision_records` enabled, architectural choices live in `docs/decisions/`
([Decision records](#decision-records)).

## TypeScript kinds

| `ts_kind` | Target |
| --- | --- |
| `library` | ES module compiled by `tsc` to `dist/`, publishable to npm |
| `app` | Node application compiled to `dist/`, not published |
| `web-app` | Vite single-page app deployed to a Cloudflare Worker |

`web-app` asks for `web_framework` (React, Preact, or Svelte 5) and `user_data`
([Legal pages](#legal-pages)), and includes:

- **Starter app & tests:** `index.html`, `src/main.tsx`, `src/App.tsx`, and Vitest
  (Svelte uses `src/main.ts`, `src/App.svelte`, `src/App.test.ts`, and `svelte-check`; Biome
  lints only `.svelte` `<script>` blocks).
- **Playwright e2e tests (`tests/e2e/`):** axe accessibility scans (light/dark) and CSP
  enforcement.
- **Legal pages:** linked from the starter footer.
- **Cloudflare Worker config:** `public/_headers`, `wrangler.jsonc` (plus optional
  [Worker script](hosting.md#worker-script)), `production` deploy job, and PR previews.
- **UI screenshots (`just ts-shots`):** full-page captures of every route at 390 px and
  1440 px, light and dark, in `shots/`.
- **Bundle budget (`scripts/checkBundleBudget.mjs`):** caps the largest gzipped JS file at
  100 KiB (keep it at least 25% above your build; raise only when needed in its own commit).
  Also fails PRs that grow the largest file or total JS by more than 5% and 2 kB vs `main`
  unless labeled `bundle-growth` (`just repo-settings` creates the label). CI stores
  `bundle-sizes` on `main` for 90 days and skips the growth check with a notice when no
  baseline exists.
- **Page-weight budget (`scripts/page-weight.mjs`):** caps each page's gzipped first visit
  at 200 kB (1 kB = 1,000 bytes), run by `pnpm run page-weight`, `just ts-check`, and CI.
- **Product and design stubs:** `PRODUCT.md` and `DESIGN.md` in the web app folder (yours to
  edit; updates leave them alone).

Starter files (`src/App.*`, `src/App.test.*`, `src/main.*`, `src/app.css`, Worker script) are
yours after the first render; `copier update` never touches or recreates them. Updates also
leave `index.html`, `tests/e2e/routes.ts`, and `docs/*.md` alone, but recreate them if
deleted.

### Legal pages

Legal pages live in `docs/` and compile to HTML at build time:

| Document | Route | When generated |
| --- | --- | --- |
| `docs/accessibility.md` | `/accessibility` | Always |
| `docs/privacy.md` | `/privacy` | Always (includes storage disclosure) |
| `docs/terms.md` | `/terms` | `user_data=accounts` |

`user_data` options: `nothing`, `browser` (local storage only), or `accounts` (server-side
data). Playwright tests verify rendering, required contact info, no undeclared storage or
network requests, links from every route in `LEGAL_LINKED_FROM` (`tests/e2e/routes.ts`), and
links back to `/`. See [Web legal pages](web-legal.md) for how to fill them in.

## Compose-only repos

For repos that compose upstream images without building a Dockerfile, set `stacks=[docker]`
(or combine `docker` with `python` and pass `--data docker_image=false`).

The render skips `Dockerfile` and `docker.yml`, and adds:

- `compose.yaml` (example service pinned by digest, healthcheck, `127.0.0.1` port) and
  `.env.example` (both yours after the first render).
- `just check`: runs `docker compose --env-file .env.example config -q`, then `shellcheck`
  and `shfmt` (2-space indent, digest-pinned images) on all `*.sh` files and scripts with an
  `sh`/`bash`/`dash`/`ksh` shebang, then `local-check` from `just/local.just` if present.
  Needs a Docker daemon.
- `.github/workflows/compose.yml`: runs `just docker-check` with `contents: read` (required
  on `main` when `public` is on).
- `docker-compose` ecosystem in the dependency bot.

`just docker-fmt` (and `just fmt`) formats shell scripts. The `shellcheck` and `shfmt` images
in `just/docker.just` are pinned by digest and updated manually. `app_port` and
`publish_to_ghcr` are skipped because there is no image to build or push.

## One package or a monorepo

Packages default to the repo root. For multiple packages, set `customise=yes` and give each
stack a directory (for example `python_dir: apps/api`, `ts_dir: apps/web`):

```text
apps/api/{pyproject.toml,src,tests,Dockerfile,.dockerignore}
apps/web/{package.json,tsconfig.json,biome.json,src}
compose.yaml
.github/workflows/
justfile, just/, .pre-commit-config.yaml, .copier-answers.yml
```

Workflows and root config stay at the repo root. Two stacks can also share the root.

## Licenses

Available code licenses:

- **MIT** (default): permissive reuse with attribution.
- **Apache-2.0**: permissive reuse with an explicit patent grant.
- **BSD-3-Clause**: permissive reuse without endorsement.
- **GPL-3.0-or-later**: copyleft requiring derivative works to stay GPL.
- **AGPL-3.0-or-later**: network copyleft covering hosted services.

`research` and `data-pipeline` projects also set `data_license` for `data/` (defaults:
CC-BY-4.0 for `research`, CC0-1.0 for `data-pipeline`, since pipelines commit only fetch
logs and outputs keep their source licenses).

Licensed projects follow [REUSE](https://reuse.software): `REUSE.toml` declares rules, full
texts live in `LICENSES/`, and the `reuse` hook checks compliance. External files copied into
the repo need `SPDX-FileCopyrightText` and `SPDX-License-Identifier` headers or a
`REUSE.toml` entry.

## API-break check

- **Python:** libraries with `publish_to_pypi` and `python_api` get an `api` job in
  `python.yml` that runs `griffe` against the last git tag. Any name without a leading
  underscore counts as public. Copier asks `python_api` when publishing to PyPI (default on
  with Zensical docs, off otherwise). Disable it for CLI-only packages with
  `copier update --data python_api=false`, or prefix internal modules with `_`
  (e.g. `_check.py`).
- **Rust:** libraries always get an `api` job in `rust.yml` and `just rs-api` locally,
  running [cargo-semver-checks](https://github.com/obi1kenobi/cargo-semver-checks) against
  the last `v*` tag. Breaks pass only after a major bump (or minor before 1.0), and it passes
  before the first tag. `rs-check` omits it so intentional breaks don't block other checks.

## Decision records

`decision_records` adds `docs/decisions/` with a [MADR 4.0.0](https://adr.github.io/madr/)
index and an initial record noting the template start. It defaults to on for `web-service`,
`data-pipeline`, `web-app`, Compose-only, and `community` repos, and off for small tools.
Both files are yours after the first render.

## Optional features

`extras` is a multiselect under `customise`: `codecov`, `codspeed`, `profiling`,
`cold_install`, `platforms`, `docs_site`, `property`, `mutation`, and `live`. Stack-specific
extras require that stack; `property` and `mutation` require a library kind.

Public, licensed repos at `standard` or `community` start with `cold_install`, plus
`platforms` for CLIs and libraries. `cold_install` renders `cold-install.yml` only when
the project sets `publish_to_pypi`, `publish_to_npm` or `publish_to_crates`.

To change extras later:

- **Interactively:** `copier update --ask extras` (starts from your current selection).
- **In a script:** pass the complete list, because an explicit list replaces the whole
  selection (including `cold_install`):

  ```sh
  copier update --data 'extras=[cold_install,codecov,property]'
  ```

Updates from v0.14.0 migrate the old boolean answers and `test_extras` into `extras`
automatically. Replace old `--data codecov=true` or `--data 'test_extras=[...]'` flags with
`extras`.

### Tests on macOS and Windows

`platforms` adds `platforms.yml`, running each stack's test suite on `macos-latest` and
`windows-latest` every Monday (`uv run pytest`, `pnpm run test`,
`cargo test --locked --all-features`, `go test ./...`). It catches OS issues like missing
`encoding="utf-8"`, hardcoded `/` paths, POSIX-only modules, and case-sensitive filenames.

- Skips lint, type checks, and Go's `-race` (needs a C compiler on Windows).
- Checks out committed bytes without CRLF conversion so file-hash tests pass.
- Also runs on PRs that edit the workflow and via manual dispatch; not a required check.
- Opens or comments on an issue if a weekly run fails.

Projects with `python_windows` before 0.18.0 migrate to `platforms` on `copier update`. If
`main` required `python: tests (windows)`, run `just repo-settings` from the update branch
before merging, because the old check won't report on the update PR.

### Coverage on Codecov

`codecov` (Python and TypeScript) uploads coverage to [Codecov](https://codecov.io). PRs fail
only if overall coverage drops by more than 2 percentage points.

1. Register the repo on Codecov and copy the upload token.
2. Save it as `CODECOV_TOKEN` (`gh secret set CODECOV_TOKEN`).
3. Enable `codecov` in `extras`.

### Benchmarks on CodSpeed

`codspeed` (Python and Rust) adds `.github/workflows/benchmarks.yml` and starter benchmarks
(`tests/test_benchmarks.py` or `benches/codspeed.rs`), measuring simulated CPU instructions
on PRs touching benchmarked code and on every push to `main`.

1. Import the repo on [codspeed.io](https://codspeed.io).
2. Set PR comments to "On Change" in CodSpeed settings.
3. Enable `codspeed` in `extras`.

### Profiling

`profiling` (Python and Rust) adds profiling recipes:

- **Python:** `just py-profile <script or -m module> <args>` runs `pyinstrument` via
  `uv run --with` without changing project dependencies.
- **Rust:** adds `[profile.profiling]` to `Cargo.toml`, `just rs-profile <cmd>`
  ([samply](https://github.com/mstange/samply)), and `just rs-counters <cmd>` (`perf stat`
  five times; requires local kernel perf support).

### Test extras

Libraries can enable `property` and `mutation` in `extras`:

| Option | Python | TypeScript | Rust | Go |
| --- | --- | --- | --- | --- |
| `property` | Hypothesis | fast-check | proptest | Native fuzz (`FuzzAdd`) |
| `mutation` | mutmut (`just py-mutation`) | Stryker (`just ts-mutation`) | cargo-mutants (`just rs-mutation`) | gremlins (`just go-mutation`) |

**Property tests** run fast locally and in CI; weekly `.github/workflows/property.yml` runs
extended suites (10,000 cases or 10 minutes of fuzzing).

**Mutation testing** runs weekly in `.github/workflows/mutation.yml` and locally via
`just <stack>-mutation`. Non-draft PRs touching source files also run an advisory
`<stack>-diff` job (non-required). Python and Rust fail on surviving mutants; TypeScript and
Go exit 0 and print survivors.
The weekly Python and Rust runs, and the Python diff run, split into four jobs balanced by
mutant count: mutmut and cargo-mutants already use every core of a runner, so only more jobs
make a run shorter. `just py-mutation-shard 2/4` runs the second Python group by hand, `just rs-mutation-shard 1/4`
the second Rust one (cargo-mutants counts from 0).

For Python, `just py-mutation` fails on any survivor not listed in
`tests/mutation-baseline.txt`, and also fails if a listed mutant no longer survives. Each
line is `<mutant-name> <reason>` (list only untestable equivalents; recheck when functions
change). Pass a pattern to run a subset, e.g. `just py-mutation 'mypkg.core.x_parse__mutmut_*'`
(the stale-baseline check then covers only the mutants it matches).

Full mutation runs take minutes to hours, so use diff recipes during development (each takes
an optional git ref, e.g. `just py-mutation-diff main`):

| Stack | Diff recipe | Scope |
| --- | --- | --- |
| Python | `just py-mutation-diff` | Functions/methods changed since `origin/main` (`just/mutation_patterns.py`) |
| Rust | `just rs-mutation-diff` | `cargo mutants --in-diff` against `origin/main` |
| Go | `just go-mutation-diff` | `gremlins unleash --diff` against `origin/main` |
| TypeScript | `just ts-mutation-diff` | Whole changed `src/*.ts` files (Stryker has no line-diff mode; lists survivors without failing) |

### Tests against real services

`live` (Python) is for tests that call the real services your other tests fake, such as an
API a pipeline fetches from. It adds:

- a `live` pytest marker, deselected by default, so `pytest` and `just py-check` skip
  these tests;
- `tests/test_live.py`, one marked sample test to replace (yours from the first render);
- `just py-live`, which runs only the marked tests;
- `.github/workflows/live.yml`, which runs `just py-live` every Monday and on manual
  dispatch, and opens or comments on an issue when a weekly run fails.

The workflow has no secrets. A test that needs a token gets it through an environment you
add to the workflow.

### Documentation site

Enable `docs_site` in `extras` to build `docs/` into a search-indexed GitHub Pages site at
`https://<user>.github.io/<repo>/` directly from the same Markdown files.

The `docs_deploy` answer defaults to `true`. If another workflow publishes your docs, pass `--data docs_deploy=false` to `copier copy`
or `copier update`. Copier saves the answer. The `docs: build` check still runs on PRs and
on pushes to `main`. Your publishing workflow can run `just docs` and place `_docs/` at
its chosen path. Set that address in `zensical.toml` (`site_url`) or
`docs-site/astro.config.mjs` (`SITE` and `BASE`). Existing Starlight configs that join
`BASE` and page paths directly need a leading slash on a nested path and no trailing slash. Use `""` for the
host root in those configs. If you enabled `robots_txt`, update the `Sitemap:` URL
in `docs/robots.txt` (Zensical) or `docs-site/public/robots.txt` (Starlight).

`docs_engine` picks the builder ([decision 0012](decisions/0012-docs-engine-per-toolchain.md))
and isn't asked interactively. New projects use these defaults:

- **Zensical** (default for Python repos, or repos with neither TS nor Rust): runs via `uv`.
- **Starlight** (default for TS or Rust repos without Python): runs via `pnpm` and Node
  ([Starlight docs engine](#starlight-docs-engine)).

Updates keep the saved engine. A site from before v0.16.0, which saved no `docs_engine`,
stays on Zensical. A site added later with `copier update --data 'extras=[...,docs_site]'`
gets the same default as a new project. To choose a different engine when copying or
updating, pass `--data docs_engine=zensical` or `--data docs_engine=starlight`. To keep
Zensical on a site from before v0.16.0 while passing `--data extras=...`, set
`docs_engine=zensical` in the same update.

Both engines use `docs/assets/docs-tokens.css` (yours to edit to match `DESIGN.md`), system
fonts, local browser search, and no third-party requests.

#### Zensical setup and files

- `zensical.toml` and `docs/index.md` (yours; updates leave them alone). Without `nav`, the
  menu follows `docs/`.
- `docs/assets/docs-tokens.css` and `docs/og-card.html` (run `just og-card` and commit
  `docs/assets/og.png`; see [Social card](hosting.md#social-card)).
- `docs/reference.md` (Python libraries with `python_api`): expands `::: <module>` via
  `mkdocstrings` without importing the package.
- `docs-site/pyproject.toml`: pins Zensical (and `mkdocstrings-python`) in its own Python
  3.14 environment. Run `just docs-sync` and commit `docs-site/uv.lock`. If a root `uv`
  workspace matches `docs-site`, add `docs-site` to `[tool.uv.workspace].exclude` first.
- `just docs` builds into `_docs/`; `just docs-serve` previews on port 8000;
  `just docs-page-weight` enforces the 200 kB gzipped first-visit budget per page. The search
  index and its worker, which every page loads, count once for the whole site, against 150 kB.
- `.github/workflows/docs.yml` builds and checks page weight on PRs (`docs: build` is
  required in public repos) and, by default, deploys to Pages from `main`.
- Strict builds: broken links and relative links outside `docs/` (like `../README.md`) fail
  the build. Use full GitHub URLs for files outside `docs/`.
- `docs-overrides/main.html` adds Open Graph and Twitter meta tags from `zensical.toml`
  (`site_url`, `site_description`, `og_image`, plus per-page `description:` front matter).
  `docs/assets/docs.css`, `docs/assets/docs.js`, and `docs-overrides/partials/source.html`
  fix link contrast and mobile keyboard access.

Updating an existing `zensical.toml` (which updates don't touch): add these keys while
keeping your existing lists/tables (`just repo-about` also reads `[project].site_url`):

```toml
[project]
extra_css = ["assets/docs-tokens.css", "assets/docs.css"]
extra_javascript = ["assets/docs.js"]

[project.theme]
font = false
custom_dir = "docs-overrides"

[project.extra]
og_image = "assets/og.png"

[project.markdown_extensions.pymdownx.highlight]
anchor_linenums = false
```

To also adopt the footer, edit links, and light/dark/system toggle from newer renders, copy
`repo_name`, `edit_uri`, `copyright`, `features`, `[project.theme.icon]`,
`[[project.theme.palette]]`, `generator = false`, and `[[project.extra.social]]` from a fresh
render, then test navigation and search with keyboard at narrow widths.

#### Starlight docs engine

`docs_engine=starlight` renders a `docs-site/` package instead of `zensical.toml` and
`docs-overrides/`:

- `docs-site/package.json` & `pnpm-workspace.yaml`: pinned Astro, Starlight, and Sätteri
  with a 7-day cooldown. Run `just docs-sync` and commit `docs-site/pnpm-lock.yaml`.
- `docs-site/astro.config.mjs`: yours after the first render; sets `site`, `base`
  (`/<repo>` by default), `outDir` (`_docs/`), trailing slashes, and OG tags. Add a `sidebar` array to
  order/label pages manually.
- `docs-site/markdown.mjs`: rewrites repo links to GitHub, drops duplicate h1s, wraps wide
  tables/code in keyboard-scrollable boxes, and fails on broken links or `<script>` tags.
- `docs-site/csp-hash.mjs`: injects a strict per-page CSP meta tag (same-origin assets,
  hashed inline scripts, `'wasm-unsafe-eval'` for Pagefind) and marks 404 `noindex`.
- `docs-site/script-hashes.json`: written by `just docs-hashes` and committed. `just docs`
  fails if an upgrade introduces an unreviewed inline script; re-run `just docs-hashes` after
  reviewing.
- Commands: `just docs` (builds + runs `check.mjs`), `just docs-check` (Chromium + axe + `/`
  search shortcut at 400 px and 1440 px, light and dark), `just docs-serve`
  (prints the preview URL for the configured base), `just docs-page-weight`, and `just og-card`
  (`docs-site/public/og.png`).
- `.github/workflows/docs.yml` audits the lockfile (`advisories.yml` repeats weekly), runs
  `just docs`, `just docs-check`, and `just docs-page-weight`, and deploys to Pages by default.

Starlight does not generate a Python API reference; use Zensical if you need one.

#### Constraints on `docs_site`

- To combine `docs_site` with a `site` on GitHub Pages, set `docs_deploy=false`. A repo
  has one Pages site. To publish both separately, put the `site` [on a Worker](hosting.md#hosting-on-a-worker).
- Cannot combine `docs_site` with a root-level web app (`ts_dir=.`), because the web app
  keeps its legal pages in `docs/`. Move the web app to a subfolder (e.g. `ts_dir=web`) to
  use both.
