# Tools

The tools each stack uses, their default settings, and how releases are built.
[usage.md](usage.md#choosing-your-stacks) lists the files each stack creates, and
[ci-baseline.md](ci-baseline.md) lists every workflow check.

## Tools per stack

| Stack      | Lint and format                          | Types                       | Tests                                    | Packaging                            |
| ---------- | ---------------------------------------- | --------------------------- | ---------------------------------------- | ------------------------------------ |
| Python     | `ruff`                                   | `ty`                        | `pytest`                                 | `uv`, locked, `uv_build` backend     |
| TypeScript | `biome`                                  | `tsc` (`svelte-check` for Svelte) | `vitest`, plus Playwright and axe for a `web-app` | `pnpm`, plus Vite for a `web-app` |
| Rust       | `rustfmt`, `clippy`                      | `rustc`                     | `cargo nextest`, plus `cargo test --doc` | `cargo`, checked by `cargo-deny`     |
| Go         | `golangci-lint` (`gofumpt`, `goimports`) | `go vet`, via golangci-lint | `go test -race`, Examples included       | Go modules, checked by `govulncheck` |

Python and Zensical projects set a minimum uv version in `pyproject.toml`. CI uses that
version. Projects with TypeScript, a site or documentation pages also record the Node.js
major version in `.node-version` for local version managers.

## Rust lints

Clippy lints live in `[lints]` in `Cargo.toml`. The policy enables clippy's `pedantic` group plus restriction lints against shortcuts: `unwrap_used`, `expect_used`, `dbg_macro`, `todo`, `unimplemented`, and `allow_attributes_without_reason`. `unsafe_code` is forbidden. Libraries also warn on `missing_docs` and prints to standard output or error.

`clippy.toml` permits `unwrap`, `expect`, and `dbg!` in tests. `deny.toml` limits dependencies to crates.io and to the licenses the project's license can take ([ci-baseline.md](ci-baseline.md)).

Install `cargo-nextest` and `cargo-deny` once per machine. A Rust library's `api` job runs [cargo-semver-checks](usage.md#api-break-check) against the last `v*` tag.

## Go lints

Lints live in `.golangci.yml` for golangci-lint v2. The policy enables `standard` linters plus `bodyclose`, `errorlint`, `gocritic`, `gosec`, `misspell`, `modernize`, `nilerr`, `noctx`, `revive`, `sloglint`, `unconvert`, `unparam`, and `usestdlibvars`. `gosec` and `noctx` are disabled in tests. `gofumpt` and `goimports` handle formatting.

Install golangci-lint once per machine. The template pins the golangci-lint version, which `copier update` bumps. `govulncheck` is configured as a `tool` dependency in `go.mod` and requires no separate installation.

## Git hooks

[prek](https://prek.j178.dev), a drop-in pre-commit replacement, runs the hooks. One `.pre-commit-config.yaml` covers all stacks. The generated DEVELOPMENT.md pins the version in the `uv tool install` command. TypeScript-only projects use the `@j178/prek` devDependency.

| Area | Hooks |
| --- | --- |
| Every project | file hygiene, `check-toml`, `committed` (commit messages), `typos`, `lychee`, `rumdl` (Markdown), `betterleaks` (secrets), `shellcheck`, `yamlfmt`, `yamllint`, `jsonvet`, `zizmor`, `jactionlint` |
| Public or licensed | `dco-signoff` (public), `reuse` (licensed) |
| Citable | `check-citation-file-format`, `citesync` |
| Python | `ruff-check`, `ruff-format`, `ty`, `nbstripout`, [`sp-repo-review`](levels.md#scientific-python-repo-review) |
| TypeScript | `biome`, `tsc` (`svelte-check` for Svelte), and `vitest` in a web app (before a push) |
| Rust | `cargo-fmt`, `cargo-clippy` (before a push) |
| Go | `golangci-lint-fmt`, `golangci-lint` (before a push) |
| Python image | `hadolint-docker`, which needs a running Docker daemon |

Whitespace and spelling hooks leave canonical texts in `LICENSES/` unchanged. Secret scanning and other validation still cover that directory.

## Spelling and link checks

Two git hooks validate prose:

- `typos`: detects spelling errors in code, comments, and documentation. It reports them and fails without changing a file: fix the word, or add project-specific terms to `_typos.toml` at the repository root:

  ```toml
  [default.extend-words]
  ue = "ue"
  ```

  Use `[default.extend-identifiers]` for a whole identifier such as `PNGs`, which typos splits into separate words.

  The hook also reads `.github/typos-template.toml`, which holds the words the template's own files use. `copier update` replaces that file, so keep your words in `_typos.toml`.

  A word listed in both files takes the template file's value, so `_typos.toml` cannot flag a word the template allows. The hook runs from the repository root and needs `.github/typos-template.toml` there: if you delete or move it, every typos run fails with "could not read config".

  typos knows English only. The hook skips gettext `.po` files and anything in a `locales/` directory; list other files with text in other languages under `[files] extend-exclude` in `_typos.toml`.

- `lychee`: validates links. The local git hook runs offline and checks relative paths. The weekly workflow `.github/workflows/links.yml` checks both internal and external web links. Both read `lychee.toml`, which skips Jinja `{{ }}` and `{% %}` in HTML templates and, in a web app, resolves root-relative links such as `/favicon.svg` in the Vite `public/` directory.

## Documentation rules

- **Full URLs in package READMEs:** PyPI, npm, and crates.io render the project's `README.md` on their package pages. Relative links break when viewed on registry sites, so links to repository files and directories use absolute GitHub URLs (`https://github.com/<owner>/<repo>/...`). A render with `publish_to_pypi`, `publish_to_npm` or `publish_to_crates` writes its README links this way.
- **Stable links to documentation on `main`:** When documentation or CLI error messages link to rules or guides, point to `main`. Rule identifiers are permanent; if a rule is deprecated or removed, keep a stub heading so historical links continue to resolve.
- **Single source of truth:** `README.md` holds the user overview and quickstart; `DEVELOPMENT.md` holds setup, checks, and maintainer tasks; code comments and docstrings define API contracts; `docs/` holds extended guides and references.

## Tasks

[just](https://just.systems) runs the tasks. The root `justfile` imports a `just/<stack>.just` module per stack. Recipes use a stack prefix (`py-`, `ts-`, `rs-`, `go-`, and `docker-` in a [Compose-only repo](usage.md#compose-only-repos)). The exceptions are kind-specific: `fetch`, `build`, `validate` and `pipeline` (data-pipeline), `serve` (web-service) and `up` (docker).

`just check` runs the checks of every enabled stack, then the `local-check` recipe in `just/local.just` if there is one. In a Compose-only repo it validates the Compose file and lints the shell scripts.

Coverage is opt-in. `just py-cov` and `just ts-cov` print summaries without threshold gates. With the `codecov` extra, CI uploads coverage to Codecov, and `just check` runs the TypeScript tests with coverage.

## Documentation site

With the `docs_site` extra, [Zensical or Starlight](usage.md#documentation-site) builds `docs/` into a site. Zensical runs from the uv lockfile in `docs-site/`, and mkdocstrings renders a Python library's API reference. Starlight runs with pnpm and Node in `docs-site/`.

## Docker images

The Dockerfile follows upstream uv patterns: multi-stage builds on `-slim` base images, BuildKit cache mounts, a non-root runtime user, and OCI labels.

## Dependencies

Generated projects use Dependabot by default. `dependency_bot=renovate` writes equivalent rules to `renovate.json5`. Both bots follow these policies:

- Weekly version updates grouped into three PRs: actions and hooks, dev tooling, and minor/patch runtime updates.
- Runtime major versions get separate individual PRs.
- Updates wait one week before opening, majors included.
- Security updates bypass the cooldown.
- In repos owned by `simonvanlierde`, `simonvanlierde` hooks and packages also bypass the
  bot cooldown (other owners wait the week). In `data-pipeline` repos, `uv` resolves
  `sourceledger` without waiting, since the template floor can be newer than a week.

Dependabot also combines npm security updates into one PR. Renovate refreshes lockfiles weekly on Monday.

uv's `exclude-newer = "1 week"` and pnpm's `minimumReleaseAge` hold back local installs to match the bot cooldown. Go has no equivalent cooldown.

To lock an urgent security patch before the cooldown expires, add a temporary exemption:

- **uv**: add the package under `[tool.uv]` in `pyproject.toml` with a timestamp after the patch release, then run `uv lock --upgrade-package <pkg>`:

  ```toml
  exclude-newer-package = { certifi = "2026-10-21T00:00:00Z" }
  ```

  Do not rely solely on `uv lock --exclude-newer-package <pkg>=<timestamp>`; later `uv sync` calls reset it. Remove the entry once the patch is a week old.

- **pnpm**: run `pnpm audit --fix=update`. This adds an entry under `minimumReleaseAgeExclude` in `pnpm-workspace.yaml`. You can also add it manually and run `pnpm install`:

  ```yaml
  minimumReleaseAgeExclude:
    - is-odd@3.0.1
  ```

  `minimumReleaseAgeExcludePrune` removes the entry automatically once the lockfile moves past that version.

The Docker base image tag (`python_version`) is a Copier answer. Rebuilds pull the latest security patches for that tag.

Fresh renders generate without lockfiles. The initial `uv lock` or `pnpm install` locks the newest versions past the one-week cooldown. Once committed, CI installs strictly from lockfiles.

Both `just check` and CI run dependency audits:

- `uv audit` for Python dependencies.
- `pnpm audit --prod` for production TypeScript packages. Astro site workflows use `pnpm audit` to include build tools.
- `cargo deny check` for Rust crates and licenses.
- `govulncheck` for Go code paths.
- **License check** (unless `license=none`): `scripts/check_licenses.py` (Python),
  `pnpm run licenses` (TypeScript and Astro production deps), `cargo deny list` (Rust), and
  `osv-scanner` (Go).
  - Checks shipped dependencies only: Python runtime deps, extras, and workspace members (no
    dev groups); TypeScript `--prod` packages; Rust runtime crates; all Go modules in
    `go.mod` (`go tool` included).
  - Refuses `LGPL-2.1-only` in every project (incompatible with GPL-3.0).
  - The Python check inspects Linux, macOS, and Windows selections via throwaway uv
    environments (needs network or a warm uv cache). Packages lacking SPDX metadata fall
    back to license classifiers; if both are missing, add the normalized `name==version` its
    row shows under `KNOWN` in `scripts/check_licenses.py`. `KNOWN` also decides for an
    expression refused only for its `LicenseRef-` ids, and its row then shows that expression
    after `KNOWN over:`. It never passes any other expression the metadata refuses. An entry
    that decides nothing gets a warning.
- Knip for unused TypeScript files, exports, and packages.

## Release workflows

Release workflows separate artifact build from artifact publication:

1. **Build**: re-runs checks and tests the packaged artifact directly. Installs the Python wheel into a clean environment to run tests, or verifies npm packages with `publint`.
2. **Publish**: downloads the built artifact and uploads it using OpenID Connect (`id-token: write`). This job runs no project code.

The npm workflow's build job records a digest of the tarball and SBOM, and the publish job refuses files that changed after the build before it signs or uploads them. When it creates a public GitHub release, it also verifies the tarball's attestation against the signer workflow and release tag before uploading to npm.

A final job attaches the packages (wheels, the npm tarball, a Rust library's `.crate` or a binary's archives), a CycloneDX SBOM and provenance bundles to the GitHub release, after `gh attestation verify` passes on each. `release.yml` attaches the SBOMs and their bundles. Images pushed to GHCR include an SBOM and a signed provenance attestation.

The PyPI and crates.io build jobs record a hash of each package file and SBOM. The publish job refuses a file that changed after the build, before it attests anything, and verifies each attestation against the release workflow and tag. PyPI then gets those exact files. crates.io gets a `.crate` that `cargo publish` packages again from the tag. For a library, the job compares crates.io's checksum with the attested `.crate` after the upload.

Before it uploads a package, each build job checks that the wheel, sdist, npm tarball or `.crate` holds every file its list in `.github/` promises (`wheel-contents.txt`, `sdist-contents.txt`, `npm-contents.txt`, `crate-contents.txt`). A new project's lists name the licence, the README, the module and its `py.typed` where the template ships them. The lists are the project's: add a line for each data file the package must ship, and `copier update` leaves them alone. A list that promises nothing, or names a directory, fails the build. `just package-contents` builds the packages and runs the same check locally, and `just release` runs it before it tags. A Rust binary's archives get a stricter check: exactly the binary, its schema and its licence files.
