# Set up the repo

One-time GitHub setup after [rendering the template](usage.md): making a repo public,
protecting `main`, syncing the About box, and publishing releases.

## Public repos

`public` defaults to `yes`. Answering `no` for a private repo omits `.github/SECURITY.md`,
`CONTRIBUTING.md`, `CODE_OF_CONDUCT.md`, `pull_request_template.md`, issue forms, and the
DCO sign-off check.

Public repos also get `.github/workflows/scorecard.yml` to publish
[OpenSSF Scorecard](https://scorecard.dev) results for the README badge.

### Making a repo public

Before switching a private repo to public:

1. Scan git history for committed secrets:

   ```sh
   betterleaks git --log-opts=--all .
   ```

   Revoke any detected credentials and rewrite history before publishing.
2. Check package name availability on target registries ([PyPI](https://pypi.org/search/),
   [crates.io](https://crates.io), [npm](https://www.npmjs.com)).
3. Review open issues and PRs to remove internal notes or identifiers.
4. Check the status statement in `README.md`.

Then switch the template settings with Copier:

```sh
copier update --data public=true --data license=MIT
```

## Protecting main

Run `just repo-settings` once after creating the repo, and again whenever ruleset templates
change. It requires admin permissions and applies `.github/rulesets/main.json` via `gh`:

- Blocks force-pushes and branch deletions.
- Enforces linear history and squash merges.
- Requires pull requests. In private repos, `git hooks`, `pull request title`, and
  `dependency review` must pass.
- In public repos, requires one approving review after the latest push. Required checks
  live in `.github/rulesets/main-checks.json`: the same three checks, `DCO sign-off`, each
  root-level stack check (`ts: lint, types, tests`, etc.), `compose` in a Compose-only
  repo, `site: build` when the project has a site, and `docs: build` when `docs_site` is
  enabled. Nested stack workflows run only when their folder changes, so they are not
  required.
- With `dependency_bot=renovate`, lets the Renovate app bypass review for minor and patch
  updates once required checks pass.
- Applies `.github/rulesets/tags.json` so only admins can push `v*` tags.
- Enables Dependabot security alerts (`gh api -X PUT repos/OWNER/REPO/vulnerability-alerts`).
- In public repos, turns on secret scanning with push protection, private vulnerability
  reporting, and CodeQL default setup.
- Creates the `copier-update` environment, limited to `main`
  ([the update App](updates.md#the-update-app)). With a publish answer on, it also creates
  the release environments with required review ([Publishing](#publishing)). A web app also
  gets the `production` environment, limited to `main`, the `preview` environment, and the
  `bundle-growth` label.

In a public repo with one maintainer, nobody else can approve your pull requests. As an
admin, you merge your own with **Merge without waiting for requirements**. That skips the
required checks too, so wait until they pass. Other people's pull requests still need your
approval.

> **Note**
>
> A required check blocks any PR that skips its workflow, because a skipped check stays
> pending. If some PRs skip CI, remove `required_status_checks` from the ruleset or make
> the check always report.

One setting stays manual: requiring every GitHub Action to pin a full commit SHA. The
template's workflows already pin SHAs, but this setting also blocks unpinned actions added
later.

Check your current `allowed_actions` first (`gh api repos/OWNER/REPO/actions/permissions`),
because the call below sets `allowed_actions=all`:

```sh
gh api -X PUT repos/OWNER/REPO/actions/permissions -F enabled=true -f allowed_actions=all -F sha_pinning_required=true
```

## The GitHub About box

`just repo-about` syncs repository metadata with `gh repo edit`:

- Sets the description from `project_description`. When you change the description in the
  manifests or citation files, change the answer too, with
  `copier update --data project_description='...'`, or the recipe sets the old one.
- Sets the homepage from `site_url` (for a web app or Cloudflare site), from the GitHub
  Pages address, or from `[project].site_url` in `zensical.toml` when Zensical is the main
  site (keeping any existing homepage if unset).
- Adds stack topics (`python`, `typescript`, `rust`, `go`, `docker`) while keeping manual
  topics.

## Publishing

### Release steps

1. Set version `X.Y.Z` in each manifest (`pyproject.toml`, `package.json`, `Cargo.toml`;
   a web app's `package.json` is updated in step 2). In a citable project, update every
   manifest listed in `citesync.toml` (or every root manifest if there is no
   `citesync.toml`). `CITATION.cff` starts without a `version` field; once you add one after
   the first release, keep it in sync or `citesync` fails with `version-mismatch`.
2. Run `just release X.Y.Z`. It checks the version, runs `citesync` in citable projects,
   moves `## [Unreleased]` in `CHANGELOG.md` into `## [X.Y.Z] - YYYY-MM-DD`, updates
   compare links, and commits. For a web app, it also updates `package.json` in the same
   commit.
3. Review everything the release ships and fix any issues until a pass finds nothing. Then
   run `just review-stamp`, which commits `.github/release-review`, a hash of every file and the commit it covers.
   The stamp proves the tree has not changed since it was made, not that anyone reviewed it.
4. Merge both commits to `main`, then run `just release X.Y.Z` again on up-to-date `main`.
   It refuses a `main` with no stamp or changes after the stamp, and names the diff to
   review. Otherwise it signs the annotated tag `vX.Y.Z` on `origin/main`, verifies it
   against `.github/allowed_signers`, and pushes it. See
   [Signed release tags](#signed-release-tags) for the key setup. Every workflow that
   publishes on a tag runs the same stamp check, so a tag pushed by hand publishes nothing.

### Which workflow publishes

| Option | Disabled | Enabled |
| --- | --- | --- |
| `publish_to_pypi` | Marked `Private :: Do Not Upload` | `python-release.yml` publishes to PyPI |
| `publish_to_npm` | `"private": true` in `package.json` | `ts-release.yml` publishes to npm |
| `publish_to_crates` | `publish = false` in `Cargo.toml` | `rust-release.yml` publishes to crates.io |
| `publish_to_ghcr` | Images built and tested only | `docker.yml` pushes to GHCR |

- **PyPI (`python-release.yml`):** publishes to PyPI and attaches distributions and Sigstore
  provenance to the GitHub release.
- **crates.io (`rust-release.yml`):** publishes to crates.io and creates the GitHub release
  (Copier refuses `publish_to_pypi` and `publish_to_crates` together). Rust binaries also
  attach `cargo binstall` archives for four targets, verify each archive's file list
  (including `output.schema.json` when present), check `--version` where runnable, and
  verify attestations before publishing.
- **npm (`ts-release.yml`):** publishes to npm. Creates the GitHub release only when neither
  PyPI nor crates.io is enabled. The two workflows run on their own, so PyPI or crates.io can
  take the version while npm fails. Re-run the npm job if the cause has passed. A fix that
  needs a new commit needs a new patch tag, because the other registry keeps this version.
- **No registry enabled:** `release.yml` creates the GitHub release from `CHANGELOG.md`.

### Extra Python release assets

For extra GitHub release files in a Python package, set `python_release_asset_dirs` to
package-relative directories (for example `[export, metadata/generated]`). If those files
need a build step, add `.github/scripts/build-release-assets.sh` at the repo root; the build
job runs it from the package directory.

Asset rules:

- Regular files under 2 GiB with case-insensitive unique names across the release.
- Filenames start with a letter, digit, or underscore; use only letters, digits,
  underscores, dots, and hyphens; max 242 bytes (so the attestation bundle name fits).
- `<sdist>.sbom` is reserved for the SBOM attestation.
- Max 499 files total (including distributions and SBOM) to leave room for attestations.

### Release SBOMs

When `public` is on and the repo is public, generic releases attach a CycloneDX 1.5 SBOM per
stack. Public crates.io and npm releases attach their own stack's SBOM when that workflow
creates the GitHub release. PyPI keeps its existing attestation and SBOM steps.

Each stack uses its native exporter: `uv export` (optional extras in, dependency groups
out), `pnpm sbom --prod`, `cargo cyclonedx` (normal dependencies only), or
`cyclonedx-gomod`. An SBOM can be empty only when the stack has no locked runtime
dependencies ([decision 0013](decisions/0013-native-package-manager-sboms.md)).

### Recovering from a failed publish

- **Nothing uploaded yet:** re-run the failed CI job on the existing tag. Check PyPI first
  for partial uploads, because PyPI rejects duplicate filenames.
- **Something already uploaded:** keep the tag and cut a new patch release. This includes a
  failure in `docker.yml`'s attestation step after pushing the image, because re-running the
  job rebuilds the image and repoints semver tags.

### Trusted publishing (OIDC)

1. Configure trusted publishers on [pypi.org](https://pypi.org/manage/account/publishing/),
   [npmjs.com](https://docs.npmjs.com/trusted-publishers/), or crates.io (`just repo-settings`
   prints the crates.io URL). Trusted publishing cannot create an npm package or a crate, so
   publish the scaffold as `0.0.0` by hand first. Then run `just release 0.1.0`.
   `.github/first-release.md` has the commands.
2. Turn on publishing in Copier:

   ```sh
   copier update --data publish_to_pypi=true
   ```

3. Run `just repo-settings` to create the publishing environments (`pypi`, `npm`, `crates`,
   `ghcr`) with yourself as required reviewer and a `v*` tag policy (`ghcr` also allows
   `main`).

### Signed release tags

Every tag-triggered release workflow (`release.yml`, `python-release.yml`,
`rust-release.yml`, `ts-release.yml`, and `docker.yml`) runs `.github/scripts/verify-tag.sh`
first. It accepts only an annotated tag with an SSH signature from a key in
`.github/allowed_signers` on the default branch. Reading `.github/allowed_signers` from
`main` stops an attacker from adding their own key on the tagged commit. GitHub's "Verified" badge is not enough because it accepts any
GitHub user's key. `tag-release.sh` runs the same check before pushing.

`.github/allowed_signers` renders with no keys, so the first release fails until you add
yours. Configure SSH signing (`git config gpg.format ssh` and
`git config user.signingkey ~/.ssh/id_ed25519.pub`), append your key, and commit to `main`:

```sh
echo "$(git config user.email) namespaces=\"git\" $(cat "$(git config --type=path user.signingkey | sed 's/\.pub$//').pub")" >>.github/allowed_signers
```

Notes:

- GPG-signed tags fail this check (`git tag -v` uses the allowed signers file for SSH
  signatures only).
- This check relies on the `v*` tag ruleset restricting tags to admins, because a tag runs
  the workflow from its own commit.
- `allowed_signers` is yours after the first render; `copier update` leaves it alone.
- Verify a tag locally with `git -c gpg.ssh.allowedSignersFile=.github/allowed_signers tag -v vX.Y.Z`.
- `copier update` and Renovate still follow the newest `v*` tag of the template whether or
  not its release workflow accepted it.

### First release

Public citable projects, `standard`/`community` projects, and repos with `publish_to_pypi`,
`publish_to_crates` or `publish_to_npm` get `.github/first-release.md`. It lists only the
one-time release steps your answers need: signing key, PyPI trusted publishing, the `0.0.0`
hand-publish and trusted publisher for crates.io or npm, Zenodo,
[Software Heritage](https://archive.softwareheritage.org/save/),
[Research Software Directory](https://research-software-directory.org), and the OpenSSF
Best Practices badge.

`just repo-settings` prints the command to open that file as an issue. Delete the file once
the issue is open.

Public citable READMEs include a Software Heritage badge. It shows "not found" until the
archive visits the repo, then links to the archived copy and SWHID. After `just release`
pushes a tag, it prints the Software Heritage save link.
