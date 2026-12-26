# Updates

Check the [upgrade notes](https://github.com/simonvanlierde/project-templates/blob/main/CHANGELOG.md)
before merging an update PR. To bring an existing repo onto the template, start with the
[adoption guides](#adopting-the-template-in-an-existing-repo).

## Keeping your project up to date

`copier update` runs a three-way merge against the latest template release.

**Files updates never overwrite:** the template writes these once, and then they are yours.
The ones you meet most are `README.md`, `CHANGELOG.md`, `_typos.toml`, `CITATION.cff`,
`zensical.toml` and `docs/index.md`, a Compose-only repo's `compose.yaml` and `.env.example`,
and the web app starter code. The full list is `_skip_if_exists` in the template's
[`copier.yml`](https://github.com/simonvanlierde/project-templates/blob/main/copier.yml).
Every other file, `DEVELOPMENT.md` included, belongs to the template and is three-way merged
on update.

- **Deleted samples stay deleted:** updates skip sample code and pages (`__init__.py`,
  `tests/test_add.py`, web app components, site pages, Worker scripts). Turning on a feature
  later with `copier update --data` also omits its samples; run `copier copy` into a scratch
  folder to see them. Deleting a project-owned file (`README.md`, `tests/test_benchmarks.py`,
  `docs/og-card.html`) causes the next update to recreate it.
- **Rust binary `Cargo.toml`:** `copier update` can re-add `serde_json` and `jsonschema`
  from the starter template even when you replaced `src/main.rs`. Remove them if your binary
  does not use them.
- **Known Copier 9.19.1 limit:** if you delete any rendered file, a later update may report
  conflicts on owned files under a package directory that is not the repo root, such as
  `web/index.html` with `ts_dir=web` (Copier reads the skip list before loading answers).
  Keep your side.
- **Moving a package directory:** run `copier update` with the new path, then delete the old
  directory yourself.
- **Older projects:** repos from before v0.12.0 move `docs/adr/` to `docs/decisions/`. Docs
  sites from before v0.16.0 receive `docs/assets/docs-tokens.css` but must add
  `"assets/docs-tokens.css"` before `"assets/docs.css"` in `zensical.toml` `extra_css`
  ([Documentation site](usage.md#documentation-site)).
- **Existing docs publisher:** if `docs_site` already manages `.github/workflows/docs.yml`
  and that file publishes your combined site, copy it on your local update branch:
  `cp .github/workflows/docs.yml .github/workflows/publish-docs.yml`. Leave `docs.yml`
  tracked and in place. Copier preserves a deletion if you move it. Give the copy a
  distinct workflow name and reserve the `docs: build` job name for the generated check.
  Commit the copy, then run `copier update --data docs_deploy=false --conflict rej`.
  Resolve any `.rej` files. Before pushing, verify that `docs.yml` still runs `just docs`
  and that only your publishing workflow uses `actions/deploy-pages`.
- **Workflow uv pins:** when an update raises `required-version` under `[tool.uv]` in
  `pyproject.toml`, run `rg -n 'uses: astral-sh/setup-uv@' .github/workflows`.
  Check each matching step in workflows your repo maintains. Raise any `with.version` pin
  below the new minimum. The version after `@` pins the action itself.
- **Lockfiles:** after an update, refresh and commit lockfiles (`uv lock`, `pnpm install`,
  `just go-sync`). For Zensical's separate lockfile, see
  [Documentation site](usage.md#documentation-site).

### Spelling exceptions in existing projects

`copier update` keeps your `_typos.toml`. To allow `PNGs`, add this table if you don't
already have it:

```toml
[default.extend-identifiers]
PNGs = "PNGs"
```

### When an update does not merge

When you and the template edit the same lines, the weekly update opens a draft PR. It keeps
your file and writes the proposed merge to `<file>.rej` (`<file>.<layer>.rej` for a
[layered template](usage.md#layering-another-template)). The weekly run leaves the branch
alone while you resolve the rejects.

> **Warning**
>
> **Do not merge before resolving the rejects.** Copier has already recorded the new version,
> so later updates will not bring back dropped template changes.

1. Open each `.rej` file. Your lines follow `<<<<<<< before updating`; the template's lines
   end at `>>>>>>> after updating`.
2. Copy the lines you need into the project file, delete the `.rej` file, and commit.
3. Run `just check`, then mark the PR ready. The `copier-update-rej` and
   `copier-update-conflict` hooks block leftover `.rej` files and conflict markers.

An update can raise the uv, pnpm or Node version the project asks for
(`tool.uv.required-version`, `packageManager`, `.node-version`). It moves the template's own
workflows to the new version, but not the workflows you added. The `check-tool-pins` hook
names each older pin by file and line. Raise each one to the version it prints. The hook
reads `version:` and `node-version:` in the `with:` of a `setup-uv`, `pnpm/action-setup` or
`setup-node` step. It skips matrix values and `${{ }}` expressions. To keep an older pin on
purpose, such as a library job that tests an older Node, end its line with
`# check-tool-pins: allow`.

If a hunk differs only in a pinned 40-character action SHA and its version comment, the
weekly update keeps your pin and lets your dependency bot update it. Check the hunk only if
CI fails after a major version or input change.

If the update adds any other conflict marker to a text file, one with labels Copier does not
normally write, the weekly run fails and opens no PR. Its log names the files. Run the update
locally.
This also stops a template change that adds a line starting with `<<<<<<<` or `>>>>>>>` on
purpose, as in a doc or test fixture. There is no override: update those files by hand.

Older `copier-update.yml` workflows, and Renovate's Copier manager before 0.20.0, commit
conflict markers directly into project files. If that happens, close the PR, run
`copier update --conflict rej` locally, resolve the rejects, and merge to pick up the new
workflow.

**Local update:** a plain `copier update` writes conflict markers into the project file and
leaves it unmerged (`UU` in `git status`). Edit out the markers, `git add` the file, and run
`just check`. With `copier update --conflict rej` there are no markers: the project file
gets the template's version, and your lines go to a `.rej` file as a diff hunk. That is the
reverse of the weekly PR, so copy your lines back from the `.rej` file.

### Hearing about new releases

`.github/workflows/copier-update.yml` runs weekly and on demand, with either dependency bot,
and opens a PR on `chore/copier-update`. It picks the newest tag that is at least a week old.
The age comes from the tag date, so it catches a careless tag but not a forged one. It updates
every `.copier-answers*.yml` in the same PR, and the PR body links each template's changelog
and diff. Closing the PR unmerged skips that tag until a newer release arrives.

Renovate's own Copier manager is off in the rendered `renovate.json5`: it commits conflict
markers into project files, and it has no setting to stop that.

When `copier-update.yml` opens or updates the PR, with or without the App, it closes the
open update issues it opened before. It skips this when the repo has Issues turned off, and
on a re-run. Issues left open then close on the next run that opens or updates the PR.

Without [the update App](#the-update-app), `copier-update.yml` uses `GITHUB_TOKEN`:

- If an update changes `.github/workflows/`, it opens an issue asking you to update locally
  and closes the issue it opened for an older tag. It leaves any older update PR open. With
  Issues turned off, the run fails every week and says to turn on Issues or set up the App.
- For other updates, enable Settings > Actions > General > **Allow GitHub Actions to create
  and approve pull requests**, then select **Approve workflows to run** on the PR to start
  checks.

#### The update App

Your own GitHub App gives `copier-update.yml` a short-lived token (1 hour, scoped to the
current repo, revoked when the job ends) so it can open PRs that edit workflows and start
checks automatically. One App serves all your repos.

> **Warning**
>
> Enable the App only for templates whose maintainers and releases you trust. Its update PRs
> can modify workflows and run them with access to repository secrets before merge.

1. Create an App at <https://github.com/settings/apps/new> with a name and any homepage
   URL. Untick **Webhook > Active**, set repository permissions **Contents**, **Pull
   requests**, and **Workflows** to **Read and write**, and restrict installation to your
   account.
2. Note the **Client ID** and generate a private key (downloads a `.pem` file).
3. Install the App on each repo that uses the template (**Only select repositories**).
4. In each repo, run `just repo-settings` to create the `copier-update` environment (limited
   to `main`), then store the credentials:

   ```sh
   gh variable set COPIER_UPDATE_CLIENT_ID --env copier-update --body <client-id>
   gh secret set COPIER_UPDATE_PRIVATE_KEY --env copier-update <app.private-key.pem
   ```

Delete the `.pem` file afterwards, or store it in your password manager for future repos.

Private repos on GitHub Free cannot use environment secrets or branch limits. Use
`GITHUB_TOKEN` there, or use one App per repo and omit `--env copier-update` (note that any
branch's workflow can read a repo-level key).

## Dependency updates

`dependency_bot` selects your update bot:

- **Dependabot** (default): built into GitHub; updates dependencies, workflows, and hook
  SHAs with no external app.
- **Renovate:** install the [Renovate GitHub App](https://github.com/apps/renovate), then
  run:

  ```sh
  copier update --data dependency_bot=renovate
  ```

  Disable Dependabot automated security fixes
  (`gh api -X DELETE repos/OWNER/REPO/automated-security-fixes`) while keeping security
  alerts enabled.

## Adopting the template in an existing repo

Each guide renders over the repo on a clean branch with `copier copy --overwrite`, then asks
you to review `git diff` and restore your own files.

### Adopting the template in an existing Python package

1. On a clean branch, render the template:

   ```sh
   copier copy --vcs-ref=<tag> --overwrite gh:simonvanlierde/project-templates "$PWD"
   ```

   Enable `customise`, set `module_name`, and pick `python_layout=flat` if code lives at the
   repo root instead of under `src/`.
2. Check `git diff` for `pyproject.toml`. Restore dependencies, authors, and version, then
   run `just py-sync`.
3. Format with `uv run ruff format`. Record existing lint or type findings as a baseline
   instead of disabling rules globally:
   - Ruff: add existing rule codes to `ignore` in `pyproject.toml` under
     `# NOTE: baseline at adoption`.
   - ty: set existing rules to `"warn"` under `[tool.ty.rules]`.
4. If `uv audit` flags patches under a week old, add temporary exemptions under `[tool.uv]`
   in `pyproject.toml` ([Dependencies](tooling.md#dependencies)).
5. Delete obsolete workflows, run `just check` and `just hooks`, and commit.
6. Make sure `CHANGELOG.md` uses Keep a Changelog `## [X.Y.Z]` headings for release tagging.

### Adopting the template in an existing web app

1. On a clean branch, render over the repo:

   ```sh
   copier copy --vcs-ref=<tag> --overwrite gh:simonvanlierde/project-templates "$PWD"
   ```

   Choose `ts_kind=web-app`, your framework, and your `user_data` setting.
2. Review `git diff`:
   - Remove unused starter components.
   - Wire the legal page routes and links into `src/App.tsx` (or `App.svelte`), add paths to
     `tests/e2e/routes.ts`, and set `LEGAL_LINKED_FROM` to the routes that link them.
   - Restore custom settings in `vite.config.ts` and `vitest.config.ts`, keeping the
     `markdown()` plugin.
   - Restore custom package names in `package.json` and `wrangler.jsonc`.
   - Fill in every TODO in `docs/`.
3. Run `pnpm install`. If a dependency is newer than the one-week cooldown, exempt it in
   `pnpm-workspace.yaml`:

   ```yaml
   minimumReleaseAgeExclude:
     - vite@8.3.5
   ```

4. Move inline scripts out of `index.html` into files under `public/` to satisfy
   `script-src 'self'`.
5. Run `just check` and `just ts-e2e`, remove old workflows replaced by `ts.yml`, and commit.

### Adopting the template in an existing Compose-only repo

1. On a clean branch, render over the repo:

   ```sh
   copier copy --vcs-ref=<tag> --overwrite --data 'stacks=[docker]' gh:simonvanlierde/project-templates "$PWD"
   ```

2. The render keeps your existing `compose.yaml` and `.env.example`, and replaces the
   justfile. `just check` reads `.env.example` instead of `.env`, so give every required
   `${VAR:?}` variable a value there.
3. Move your own recipes into `just/local.just` (updates never touch it). Name extra checks
   `local-check`; `just check` runs it last.
4. `.github/dependabot.yml` checks `compose.yaml` and directories one level below it. Add
   deeper `include:` directories there manually (`copier update` keeps your edit unless the
   same lines change).
5. Run `just check` and `just hooks`. Add project-specific words that `typos` flags to
   `_typos.toml`, then commit.
