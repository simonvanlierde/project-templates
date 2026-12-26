# CI checks

What CI and the git hooks check in a generated project, why, and what the template leaves out. A condition in parentheses is the answer that turns the piece on; a value in `extras` is an [optional feature](usage.md#optional-features).

## What every scaffold gets

Every rendered project has these. A piece that depends on the stack or the `license` answer says so.

| Piece | Where | Why |
| --- | --- | --- |
| Pinned action digests with version comments | Every workflow | Tags are mutable; SHA digests prevent supply-chain tampering. Dependabot bumps both |
| Pinned git hook SHAs with `# frozen:` comments | `.pre-commit-config.yaml` | Reproducible hook execution across local machines and CI. Dependabot updates both |
| Minimal default permissions (`contents: read` or `{}`) | Every workflow | Implements least privilege; elevated permissions granted per job |
| `concurrency` with `cancel-in-progress` | Non-release workflows | Cancels stale PR runs when new commits push. Excludes release, property, and copier-update workflows. `mutation.yml` cancels only its pull request runs, never the weekly one |
| `timeout-minutes` on all jobs | Every workflow | Prevents hung jobs from consuming runner minutes |
| Shared caches saved only on the default branch | Caching workflows | PRs can restore shared caches without filling the repository quota with copies other PRs cannot reuse |
| `persist-credentials: false` on checkout | Every workflow | Prevents subsequent job steps from reusing the runner checkout token |
| Stack validation checks | `python.yml`, `ts.yml`, `rust.yml`, `go.yml` | Executes lint, format, type-check, test, and dependency audits matching `just check` |
| Git hooks executed in CI | `checks.yml` | Enforces hook compliance even if local contributors omit `prek install` |
| Conventional commit and PR title checks | `committed.toml`, commit-msg hook, `pr-title.yml` | Enforces clean git history for squash merges to `main` |
| zizmor workflow auditor | Git hook and CI | Scans workflows for injection vulnerabilities, leaked secrets, and compromised actions |
| jactionlint | Git hook and CI | Validates workflow syntax, expressions, and shell commands in `run:` blocks |
| Dependency review | `checks.yml` (PRs only) | Blocks pull requests that introduce dependencies with known security advisories |
| Cooldown period on dependency updates | `.github/dependabot.yml` or `renovate.json5` | Delays non-critical updates by 7 days to allow malicious releases to be detected and yanked |
| Dependency license check | `python.yml` (`scripts/check_licenses.py`), `ts.yml` (`scripts/checkLicenses.mjs`), `rust.yml` (`cargo deny`), `go.yml` (osv-scanner); not with `license=none` | Lists the license of each dependency that ships, not dev tooling, on every pull request and fails on one the project's license cannot take. The allow-list follows the `license` answer: permissive licenses and MPL-2.0 for every project, the GPL family for a GPL or AGPL one |
| Scheduled dependency audits | `advisories.yml` | Runs weekly scans (`uv audit`, `pnpm audit`, `cargo deny`, `govulncheck`, `zizmor`) without commits |
| Scheduled link validation | `links.yml` | Validates internal and external links weekly via lychee and reports broken URLs |
| Failure issues for scheduled runs and main | `report-failure.yml`, called by `platforms.yml`, `property.yml`, `mutation.yml`, `live.yml`, `copier-update.yml`, `advisories.yml`, `links.yml`, `fair.yml`, `cold-install.yml`, `docker.yml`, `scorecard.yml`, a data pipeline's `python.yml`, the daily `preview-retire.yml` sweep, and on a push to `main` by the workflows that deploy (`ts.yml` for a web app, `site.yml`, `docs.yml`) | Opens an issue when a scheduled run or a deploying push run fails, or comments on the one already open, so a failure reaches the maintainer |
| Multi-version Python testing | `python.yml` (`library` kind) | Tests packages across all supported minor versions from `python_min` to `python_version` |
| Public API break detection | `python.yml` (griffe, with `publish_to_pypi`), `ts.yml` (API Extractor, with `publish_to_npm`), `rust.yml` (cargo-semver-checks, Rust libraries) | Compares the public API with the last release and fails on a break ([API-break check](usage.md#api-break-check)) |
| Container security scans | `docker.yml` (`docker` stack with `docker_image`) | Trivy scans images for HIGH/CRITICAL vulnerabilities; weekly scheduled rebuilds check base updates |
| Compose and shell lint | `compose.yml` (Compose-only repo) | Validates the Compose files against `.env.example`, then runs shellcheck and shfmt on the tracked shell scripts |

## Cache writes

GitHub isolates a pull request's cache entries under its merge ref. Other pull requests
cannot reuse those entries, but they count against the same repository quota. A manual
run on a feature branch can also save a cache other branches cannot use.

- Use `actions/cache/restore` in check jobs and guard `actions/cache/save` with
  `github.ref == format('refs/heads/{0}', github.event.repository.default_branch)`.
  This works for pushes, regular pull requests, schedules, and manual runs. Keep
  `pull_request_target` and merged pull-request cleanup restore-only: their ref can
  be the base branch. If you rename the default branch, review existing
  `push.branches` filters too. The save condition follows the rename, but a workflow
  still needs a run on the new default branch to fill the cache.
- Check setup and composite actions for implicit saves. Turn those saves off when
  you manage the same cache with an explicit restore/save pair. Leave clean registry
  checks and release builds uncached where they already run cold. For example, Python
  publishing disables uv caching, and the Docker push job reads no shared layer cache.
- In repositories using `pnpm/setup`, keep lockfile verification on. The action
  stores its small verification record separately from packages and executables.
  With `pnpm/setup` 3.2, `save-cache: false` alone does not stop the pinned pnpm
  executable from being cached when the action's cache is enabled.

Use **Actions → Caches** or [`gh cache list`](https://cli.github.com/manual/gh_cache_list)
to compare cache keys and sizes. Pass `--ref refs/heads/main` for the default branch
(substitute its name if it is not `main`) or `--ref refs/pull/42/merge` for PR 42.
On a miss, check that the writer ran and compare its cache key, path, runner, and
container with the restore job. After a change, check a PR run for unwanted saves
and the next default-branch run of the writer for a populated key.

## Public repositories and citation

These follow the `public` answer, the `license` answer or the project kind.

| Piece | Where | Why |
| --- | --- | --- |
| CodeQL code scanning | GitHub default setup, turned on by `just repo-settings` (when `public`) | Finds injection and other security bugs in the code; free for public repos |
| `SECURITY.md` | `.github/` (when `public`) | Documents private vulnerability disclosure procedures, SLAs (14 days), and remediation policies |
| `CONTRIBUTING.md`, `CODE_OF_CONDUCT.md`, PR template | `.github/` (when `public`) | Provides contributor setup instructions, sign-off guidelines, and Contributor Covenant 3.0 |
| Issue forms | `.github/ISSUE_TEMPLATE/` (when `public`) | Structured templates for bugs and feature requests, validated against GitHub schemas |
| DCO sign-off check | `dco.yml` (when `public`) | Verifies `Signed-off-by:` lines on fork commits; enforced on all branches with `level=community`. The `dco-signoff` commit-msg hook refuses an unsigned commit locally in every public render |
| `CITATION.cff`, `codemeta.json` | Licensed `library` kinds, plus licensed Python `research` and `data-pipeline` | Maintained for Zenodo, Software Heritage, and GitHub citation. `citesync` verifies consistency |
| REUSE licensing check | `reuse` git hook (when licensed) | Fails while a file has no copyright and license in `REUSE.toml` or `LICENSES/` |
| OpenSSF Scorecard | `scorecard.yml` (when `public`) | Evaluates supply-chain security practices and generates README status badges |
| FAIR software checks | `fair.yml` (when `public` with citation) | Validates repo compliance against fair-software.eu recommendations |

## What the extras add

Each piece turns on with one value in `extras`.

| Piece | Where | Why |
| --- | --- | --- |
| Code coverage reporting | `python.yml`, `ts.yml`, `codecov.yml` (`codecov` extra) | Uploads coverage to Codecov; flags PR regressions exceeding 2 percentage points. Rust and Go have no coverage recipe or upload yet; they come when a Rust or Go project needs them |
| Scheduled extended property tests | `property.yml` (`property` extra) | Runs 10,000 cases per property (or 10 minutes of Go fuzzing) weekly; excluded from PRs |
| Mutation testing | `mutation.yml` (`mutation` extra) | Measures test resilience against injected bugs. The full run is weekly; for Python and Rust it fails on a new survivor, while Stryker (TypeScript) and gremlins (Go) exit 0 and only list survivors. A ready pull request that touches the stack's source also gets an advisory diff job that mutates only the code it changed; it is not a required check and never replaces the weekly run |
| Pull request benchmarks | `benchmarks.yml` (`codspeed` extra) | Runs CodSpeed instruction-count benchmarks on PRs that touch benchmarked code and on every push to `main`, using OIDC authentication. A public project's `CONTRIBUTING.md` asks for a benchmark case at the documented input bound for parsers and importers, and a release check of the capped entry points |
| Documentation site build | `docs.yml` (`docs_site` extra) | Builds `docs/` on every pull request and push to `main` (Zensical in `--strict` mode, or Starlight followed by link, anchor, origin, script-hash and axe checks), and, with the default `docs_deploy=true`, deploys that build from `main` to GitHub Pages |
| Tests on macOS and Windows | `platforms.yml` (`platforms` extra) | Runs each stack's tests on `macos-latest` and `windows-latest` weekly, without lint or type checks. Also runs on a pull request that changes the workflow; not a required check |
| Tests against real services | `live.yml` (`live` extra) | Runs the Python tests marked `live`, which plain `pytest` skips, weekly and on manual dispatch, so a fake cannot drift from the service it stands in for. Not run on pull requests |
| Cold-install setup verification | `cold-install.yml` (`cold_install` extra) | Runs the README's `## Usage` `sh` blocks in a minimal Debian container, rewriting bare `<cmd> <pkg>` install lines to install from the checkout (extras or version pins still hit the registry), and prints a notice without failing when `## Usage` has no `sh` block. Renders only for a project that publishes to PyPI, npm or crates.io. Runs on a pull request that changes the README or `.python-version`, and weekly |

## Web apps and sites

The `web-app` kind of the TypeScript stack, or a `site`.

| Piece | Where | Why |
| --- | --- | --- |
| Production deploy from CI | `ts.yml` (`web-app` kind) | Deploys the build the checks ran on to a Cloudflare Worker on each push to `main`, through a `production` environment limited to `main` |
| Pull request previews | `ts.yml` and `site.yml` preview jobs, `preview-retire.yml` (`web-app` kind, or a `site`) | Deploys each open, ready pull request to its own Worker, and deletes it when the pull request closes, merges or turns draft |
| Static site on GitHub Pages or a Worker | `site.yml` (`site`) | Builds `site/` with `just site` on every pull request and push to `main`, and deploys that build from `main` to GitHub Pages, or to a Cloudflare Worker with `site_host=cloudflare` |
| Browser tests in Playwright container | `ts.yml` (`web-app` kind) | Runs end-to-end tests against production builds using the pinned Playwright container |
| Automated accessibility tests (axe) | `tests/e2e/a11y.spec.ts` (`web-app` kind) | Tests routes in light and dark modes against WCAG 2.0–2.2 Levels A and AA |
| Content-Security-Policy enforcement | `public/_headers`, `tests/e2e/csp.spec.ts` (`web-app` kind) | Validates strict CSP (`script-src 'self'`), HSTS, and frame protection without inline scripts |
| Viewport reflow validation | `tests/e2e/reflow.spec.ts` (`web-app` kind) | Verifies responsive layout at 320 px viewport width without horizontal scrollbars (WCAG 1.4.10) |
| Accessibility statement checks | `tests/e2e/accessibility-statement.spec.ts` (`web-app` kind) | Validates statement sections, contact details, and valid status |
| Legal page tests | `tests/e2e/legal-pages.spec.ts` (`web-app` kind) | Ensures all legal pages render properly, are linked from every route in `LEGAL_LINKED_FROM`, and link back home |
| Clean state on initial load | `tests/e2e/privacy.spec.ts` (`web-app` kind) | Verifies routes set no cookies, create no storage beyond what its `ALLOWED` lists, and contact only declared origins on load |
| Bundle size budget enforcement | `scripts/checkBundleBudget.mjs` (`web-app` kind) | Fails builds if the largest gzipped JavaScript file exceeds its ceiling, or if a pull request grows the JavaScript by more than 5% and 2 kB against `main` without the `bundle-growth` label |

## Publishing and release

| Piece | Where | Why |
| --- | --- | --- |
| Publication provenance | Release workflows | Generates Sigstore attestations and provenance bundles for PyPI, npm, GHCR and Rust binary release archives |
| Tag-based release publishing | Release workflows | Restricts publishing to version tags (`vX.Y.Z`) signed with a key in `.github/allowed_signers` on the default branch; disables manual workflow dispatch |

Rendered workflows default to `contents: read` or `{}`. Docker containers execute as non-root users ([Docker images](tooling.md#docker-images)).

> **Note**
>
> GitHub disables scheduled workflows in a public repository after 60 days without activity. Push a commit or re-enable them in the Actions tab.

CI skips hooks that require the local runtime environment (`ruff`, `ty`, `biome`, `tsc`, `cargo fmt`, `golangci-lint fmt`), as stack workflows run them directly. The slow hooks (`cargo clippy`, `golangci-lint run`, `vitest`) run before a push, not on commit, so the commit-stage run in CI never reaches them; the stack workflows run them too. It also skips `betterleaks`, which operates only on staged files.

## What is left out, and why

| Omitted | Rationale | When to add |
| --- | --- | --- |
| In-workflow Renovate | Requires private GitHub App and secrets; Dependabot works out of the box | When advanced Renovate configuration options are required |
| release-please | Creates release PR churn on every push; ill-suited for tag-driven research releases | When release frequency justifies automated changelog PR generation |
| Repository history secret scan | GitHub secret scanning covers public repos; local hooks scan staged commits | For private repositories without GitHub Advanced Security |
| Docker base images pinned to SHA | The base image tag matches the `python_version` answer | In production deployments requiring byte-exact base images |
| Unified "CI result" job | Stack-specific workflows are small enough to list directly in branch rules | When workflow matrices expand beyond manual ruleset configuration |
| CODEOWNERS | Unnecessary for single-maintainer repositories | When adding multi-maintainer teams with distinct ownership areas |
| Multi-browser Playwright matrix | Triples CI test duration; modern engines rarely exhibit isolated rendering bugs | When using browser-specific Web APIs across rendering engines. Run Firefox and WebKit on pushes to `main` and weekly, and gate deploy on them instead of PRs |
| Dynamic CSP inline script hashing | Template enforces strict `script-src 'self'` without inline scripts | Not needed under current zero-inline-script policy |
| Offline service workers | Aggressive caching complicates rollback of broken deployments | When offline availability is an explicit user requirement |

## Path filters

A path filter skips work a pull request cannot affect. It never applies to pushes to `main` or to scheduled runs, which give CodSpeed its base results and let a configured cache writer fill a missing key. The one exception is `docker.yml` with a nested `python_dir`, which filters its push trigger too: a push that changes no build context has no image to build.

- **Required checks:** a workflow that a ruleset requires takes no workflow-level `paths:`. A pull request it skips never reports the check, so the merge waits for it ([Protecting main](setup.md#protecting-main), "Requires pull requests").
- **Optional single-purpose workflows** filter their `pull_request` trigger by path: `benchmarks.yml`, `cold-install.yml`, and `docker.yml` when the image builds from a subdirectory.
- **Repos with independent parts** (such as a web app beside a Python pipeline): add a
  `changes` job that lists the PR's changed files and sets an output per part. Files outside
  every part (workflows, root config) select all parts.
  - Gate each part's jobs with `if: ${{ !cancelled() && needs.changes.outputs.<part> != 'false' }}`
    so a failed `changes` job runs everything, and a skipped required job counts as passed.
  - For a matrix job, add a small non-matrix gate job that needs it and passes when the
    matrix succeeded or was skipped (skipped matrix legs report no check names).
  - Downstream jobs must check `needs.<job>.result` explicitly, or a failed `changes` job
    will skip them.
- **Single-stack repos** use no filter: the jobs run in parallel and a skip saves little.

## Caveats

- **Dependency review:** Requires GitHub dependency graph. While it is off in a public repository, the job skips with a notice; `just repo-settings` turns it on by enabling Dependabot alerts. Skipped on private repositories without GitHub Advanced Security.
- **zizmor:** Online audits (impostor commits, i.e. spoofed commit SHAs, and action advisories) require a GitHub token. CI passes the read-only `github.token`; locally, set `GH_TOKEN` to run online checks.
- **Accessibility scope:** Automated axe and reflow tests apply exclusively to the `web-app` kind. CLI programs receive a static `docs/accessibility.md` specification.
- **Local network bindings:** Local development servers bind `127.0.0.1` (`just serve`, Docker Compose port mappings, Vite dev servers). Deployed services communicate over HTTPS.
- **Data pipeline network access:** `data-pipeline` projects fetch live sources in CI. The pipeline retries transient network errors three times over 35 seconds before failing.
