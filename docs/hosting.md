# Hosting

Where web apps (`ts_kind=web-app`, [TypeScript kinds](usage.md#typescript-kinds)) and static
sites (`site`) deploy. A web app always deploys to a Cloudflare Worker. A static site deploys
to GitHub Pages, or to a Worker with `site_host=cloudflare`. Both get per-PR previews on
Cloudflare Workers.

Builds write `version.txt` under the published base path and show the revision in starter
footers (`git describe --tags --always --dirty` locally, or `unknown` without Git):

- **Existing web app:** read `import.meta.env.VITE_BUILD_REVISION`.
- **Existing Astro layout:** import `buildRevision` from `../revision.mjs`.
- **Plain site:** add `<p>Revision: unknown</p>` on its own line for `just site` to fill in.

## Crawler policy

Sites on a Worker and web apps at an origin root ship `robots.txt` allowing search and answer
bots while disallowing named AI training crawlers.

GitHub Pages sites, docs sites, and web apps under a path ship `robots.txt` only when
`robots_txt` is enabled (under `customise`). Crawlers read only the origin's `/robots.txt`
([RFC 9309](https://www.rfc-editor.org/rfc/rfc9309.html#section-2.3)), so a file at
`/<repo>/robots.txt` does not control crawling there. Ask the host owner to merge the rules
into the origin's `/robots.txt`, scoped to your path, without dropping rules for other
projects.

## Search inside a site

Use the [docs site's search](usage.md#documentation-site) to find documentation.
It is separate from looking up products, datasets, or other app records.
The template does not add a search service to a web app or a static demo.

- For a small list, match exact names and identifiers first, then rank
  keywords over the records the visitor can already see.
- For a separate static content site, [Pagefind](https://pagefind.app/docs/)
  can index the built HTML without a search server. Check that the index and
  result links load from the deployed base path.
- For dynamic or restricted records, query the application's data source.
  Apply the same permissions and facets as the rest of the app.
- If a site adds remote semantic search, keep keyword search available
  when it fails. Document where queries go and measure cold latency and
  download or request cost before enabling it by default.

Before changing the ranker, write a few expected matches for exact names,
topic queries, and plausible queries that should return nothing. Test the
results the visitor actually sees, including retries, keyboard use and
clearing the query without clearing filters.

## Static site

Set `site` (under `customise`) to add a static page beside your code, such as a playground,
demo, or report. It deploys from `main` to GitHub Pages (or a Worker with
`site_host=cloudflare`), with PR previews on Workers.

| Choice | Files in `site/` | Build (`just site`) |
| --- | --- | --- |
| `site=plain` | `index.html`, `style.css`, `main.mjs` ([tool page](#the-plain-tool-page)) | Copies `site/` to `_site/` and stamps the revision. Replace the recipe for a custom build (e.g. `uv run site/build.py --out _site`) and add its setup before `just site` in `site.yml` |
| `site=astro` | Astro project (`package.json`, `src/layouts/Base.astro`, `src/pages/index.astro`, `about.md`) | Run `just site-sync` once and commit `site/pnpm-lock.yaml`. `just site` installs from the lockfile and builds into `site/dist/` (CI sets up Node and pnpm even without the `ts` stack). On Pages, `astro.config.mjs` sets `base: "/<repo>"`; on a Worker, it serves from `/` |

`just site-serve` serves either choice at `http://localhost:4321/` (under `/<repo>/` for
Astro on Pages). Starter files are yours after the first render; an Astro site's
`package.json` stays managed by the template and updated by Dependabot or Renovate.

Both choices also render:

- **`.github/workflows/site.yml`:** builds on every PR and push to `main`, then deploys on
  pushes to `main` (GitHub Pages with `pages: write`, or a Worker with
  `site_host=cloudflare`).
- **`.github/scripts/page-weight.mjs` (`just site-page-weight`):** fails the build if a
  page's first visit exceeds 200 kB gzipped (HTML, CSS, scripts, static imports, preloads,
  icons, and local images; inline `<script>` imports are not counted). Raise
  `DEFAULT_BUDGET_KB` or add an entry to `OVERRIDES` with the reason in the commit. Needs
  only Node.
- **PR previews:** `preview` job in `site.yml`, `wrangler.site.jsonc`,
  `.github/scripts/deploy-worker.sh`, `preview-retire.yml`, and `preview-retire.sh`
  ([Pull request previews](#pull-request-previews)).

GitHub Pages sites are public even for private repos (which also need a paid GitHub plan).
Until Pages is enabled, `deploy` skips with a notice and `just repo-settings` warns and
continues. See [Cloudflare setup](#cloudflare-setup) for one-time setup.

### The plain tool page

`site=plain` starts as a working JSON formatter you adapt to your own tool:

1. **Header:** project name, `project_description`, and a Docs link to the README (with a
   TODO if no description was set).
2. **Workspace:** input with **Open a file**, and result beside it with **Copy result**
   (side by side at 48rem+, stacked on mobile). Updates 250 ms after typing stops with a
   state label (`Sample`, `Empty`, `Needs a fix`, `Ready`). Errors show under the input, and
   **Copy result** stays disabled until input is valid.
3. **Disclosures:** **Settings** (indent choice) and **Use it elsewhere** (TODO for CLI/CI
   usage).
4. **Footer:** privacy line, license, source, and issue tracker (no repo links in private
   repos).

To adapt it, edit `convert()` in `main.mjs`, the labels in `index.html`, and the colors in
`style.css`. `convert()` returns the result text or throws an error displayed under the
input.

The page's CSP omits `connect-src`, so the browser blocks network requests and the privacy
line ("input never leaves the page") stays enforced. If you call an API (such as a `worker`
route), add its origin to `connect-src` and update the privacy line.

The starter page includes a skip link, labeled controls, visible focus ring, 44 px minimum
targets, live-region announcements, dark mode, reduced motion, and forced-colors support.

## Hosting on a Worker

Web apps and `site_host=cloudflare` sites deploy to a Worker on every push to `main`:

- **Web app:** `production` job in `ts.yml` deploys the checked build to Worker `<slug>` at
  `https://<slug>.<subdomain>.workers.dev` using pinned wrangler.
- **Static site:** `deploy` job in `site.yml` deploys the build artifact to `<slug>-site`
  using `wrangler.site.jsonc`. If a repo has both a web app and a site, `site_url` belongs to
  the web app and the site stays on `workers.dev`.

Both jobs use the `production` GitHub environment (limited to `main` by `just repo-settings`)
and skip with a notice if `CLOUDFLARE_API_TOKEN` or `CLOUDFLARE_ACCOUNT_ID` is missing.
Static-asset requests are free and unlimited on the Workers Free plan.

> **Note**
>
> If preview and production share one Cloudflare token, a preview job can deploy over
> production. See [Cloudflare setup](#cloudflare-setup).

When moving a live site from Pages to a Worker, expect a brief gap while the custom domain
moves from Pages to the Worker. For an existing Astro site, update `site` and remove `base`
in `astro.config.mjs` (updates do not touch it).

### Custom domains

`site_url` sets the public URL of a Worker deployment. Give a static site a host only; a web
app can also include a path ([An app under a path](#an-app-under-a-path)).

If the host is not `*.workers.dev`, the production job runs `wrangler deploy --domain <host>`
to attach the custom domain and create its DNS record:

- The domain needs a zone in the same Cloudflare account with no existing CNAME for that
  host.
- The production token needs **Zone > Workers Routes: Edit** for that zone.
- The domain stays out of `wrangler.jsonc` so PR previews never claim it.
- `just repo-about` sets `site_url` as the GitHub repo homepage.

### An app under a path

A web app's `site_url` can end in a folder path such as `https://example.org/app` (`.html` is
refused) when another service owns the rest of the host:

- **Routing:** production runs `wrangler deploy --route example.org/app --route "example.org/app/*"`
  instead of `--domain`. The zone must live in the same Cloudflare account, the production
  token needs **Zone > Workers Routes: Edit**, and the host needs a proxied (orange-cloud)
  DNS record (`--route` does not create one). Routes stay out of `wrangler.jsonc` so previews
  never claim them.
- **Build layout:** Vite builds with `base: "/app/"` into `dist/app/` so Worker asset lookups
  match the request path (avoiding `assets.base_path`, which fails with error `100343` on
  accounts without that flag). A build step copies `index.html` and `_headers` to the root of
  `dist/`, where Cloudflare reads `_headers` and falls back for SPA routes; previews work at
  both `/` and `/app/`. Files in `public/` (including `robots.txt`, `og.png`, and a harmless
  copy of `_headers`) are served under `/app/`.
- **Links:** starter code and e2e tests read `import.meta.env.BASE_URL` and
  `tests/e2e/base.ts`. Build new links the same way.
- **Limits:** `workers.dev` addresses, static sites, and `worker` scripts (which handle
  `/api/*` at the host root) cannot use a path.

### Worker script

`worker` adds a Worker script in front of static assets for server routes like `/api/*`.
`wrangler.jsonc` points `main` at the script, exposes `ASSETS`, and sets
`run_worker_first: ["/api/*"]`. Static asset requests bypass the script and stay free; only
script-handled requests count against your Workers plan. The starter answers `/api/health`,
returns 404 for other `/api/` paths, and passes everything else to `ASSETS`.

- **Web app:** adds `worker/index.ts`, `worker/tsconfig.json` (`@cloudflare/workers-types`),
  and `worker/index.test.ts` (run by Vitest with a stub `ASSETS`). `pnpm run typecheck`
  checks both configs. Use `pnpm dev` for Vite alone, or `pnpm exec wrangler dev` for the
  last build plus the script.
- **Static site:** adds `site/worker/index.mjs` and `site/worker/index.test.mjs` (plain JS,
  run by `just site` via `node --test`; `worker/` is excluded from the plain site copy).
  Wrangler bundles the script on every preview and production deploy.

Plain sites on a Worker also get `site/_headers` (CSP with `frame-ancestors 'none'`,
`X-Content-Type-Options: nosniff`, HSTS). Keep the header CSP in sync with the page's meta
tag (`frame-ancestors` works only in headers; GitHub Pages cannot send custom headers).

The script and test are yours after the first render. Before adding bindings beyond `ASSETS`
(KV, D1, secrets), read
[decision 0001](decisions/0001-pr-previews-use-the-production-cloudflare-account.md):
bindings also reach every PR preview.

### Interface and public data

`public_data` (under `customise`, for a web app or plain site on a Worker) adds CORS headers
for `/data/*` to `_headers` (under the app's base path if set). Enable it later with
`copier update --data public_data=true` and keep both sides if `_headers` conflicts. Data in
R2 or another bucket needs its own CORS rule there.

### Moving an app off Cloudflare Pages

Before starting, confirm your Cloudflare account has no Worker named `<slug>` (the first
deploy overwrites it). Expect a short gap while moving a custom domain.

1. Remove any `public/_redirects` rule with status `200!` (Workers rejects it with error
   `100324`). Merge the `copier update`, run `just repo-settings`, and add both Cloudflare
   secrets to the `production` environment.
2. Deploy from `main` and check the app at its `workers.dev` URL. Use that URL as
   `site_url` for the first deploy if a custom domain is still attached to Pages.
3. If you have a custom domain, prepare a change that sets `site_url` to that domain.
   Remove the domain from Pages, then merge the change to `main` to deploy and attach it
   to the Worker.
4. Verify the app at its public URL. Delete the old Pages project only after the Worker
   serves the app there.

Without a custom domain, update `site_url` to the new address:
`copier update --data site_url=https://<slug>.<subdomain>.workers.dev`.

## Pull request previews

Open, non-draft, non-bot PRs (excluding `chore/copier-update`) get a preview Worker:

- **Web app:** `preview` job in `ts.yml` deploys `<slug>-pr-<number>` at
  `https://<slug>-pr-<number>.<subdomain>.workers.dev`.
- **Static site:** `preview` job in `site.yml` deploys the build artifact as
  `<slug>-site-pr-<number>`. Pages sites serve under `/<repo>/` (with a redirect from `/`);
  Worker sites serve from `/`.

Bot pushes do not trigger previews; the previous preview stays live until a human pushes.

A separate comment job posts (and later edits) a PR comment with the preview link ("Preview"
or "Site preview"), plus the job summary and GitHub deployment. That job is the only one with
PR write permission and runs only `preview-comment.sh`, isolating it from untrusted PR code.
Previews are public and send `X-Robots-Tag: noindex`. (With a custom domain, production sends
`noindex` only on its duplicate `workers.dev` host.)

`preview-retire.yml` deletes preview Workers when a PR closes or turns draft, plus a daily
sweep for missed events. You can also run it manually with PR numbers, or empty to trigger a
sweep. Because the sweep matches Workers by name, avoid having both a repo `foo` with a site
and a repo `foo-site` with a web app in the same Cloudflare account.

Fork PRs and repos without `CLOUDFLARE_API_TOKEN` or `CLOUDFLARE_ACCOUNT_ID` skip previews
with a notice.

### Cloudflare setup

> **Warning**
>
> The `preview` job runs PR code with `preview`'s Cloudflare token. If `preview` and
> `production` share an account-wide token, anyone who can push a branch can deploy over
> production. Use a token from a second Cloudflare account for `preview`
> ([details](design.md#security-assessment)).

1. Run `just repo-settings`. For a web app or Worker site, it creates the `preview` and
   `production` GitHub environments (`production` limited to `main`). For a Pages site, it
   creates `preview` and sets GitHub Pages to deploy from Actions.
2. Create a custom Cloudflare API token with **Account > Workers Scripts: Edit**. Add it as
   `CLOUDFLARE_API_TOKEN` and your account ID as `CLOUDFLARE_ACCOUNT_ID` in each environment.

The first deploy creates each Worker automatically; the account only needs a `workers.dev`
subdomain. Web apps pin `wrangler` as an exact `devDependency`
([decision 0002](decisions/0002-wrangler-is-an-exact-dev-dependency.md)), updated by your
dependency bot.

## Social card

Web apps, static sites, and docs sites render `docs/og-card.html` (a 1200x630 poster with the
project name, description, and URL) and `<meta>` Open Graph / Twitter tags pointing to it.
`docs/og-card.html` is yours after the first render.

Run `just og-card` to render the PNG and stamp its 8-char SHA-256 hash (`og.png?v=<hash>`)
into the page head or config (busting social preview caches), then commit both the PNG and
updated page/config:

| Target | Rendered PNG | Where `og:image` is set |
| --- | --- | --- |
| Web app | `public/og.png` | `index.html` (Playwright from `devDependencies`; run `pnpm exec playwright install chromium` once) |
| Plain site | `site/og.png` | `site/index.html` (runs `pnpm dlx playwright@<version>`) |
| Astro site | `site/public/og.png` | `site/src/layouts/Base.astro` (runs `pnpm dlx playwright@<version>`) |
| Zensical docs | `docs/assets/og.png` | `og_image` in `zensical.toml`, read by `docs-overrides/main.html` |
| Starlight docs | `docs-site/public/og.png` | `OG` in `docs-site/astro.config.mjs` |

The two site rows use the Playwright of the Starlight docs, or of a root `package.json` that
lists it in `devDependencies` and sets `packageManager` to pnpm, when the project has either.

Sites and docs sites need Node and pnpm installed for `just og-card`, even in a Python-only
repo. If a repo has multiple targets, `just og-card` renders `docs/og-card.html` into each
one.

For an existing web app or site whose page predates the tags, add them to `<head>` manually
(for Zensical, see [Documentation site](usage.md#documentation-site)):

```html
<meta property="og:image" content="https://example.org/og.png" />
<meta property="og:image:width" content="1200" />
<meta property="og:image:height" content="630" />
<meta property="og:image:alt" content="Project name: what it does" />
<meta name="twitter:card" content="summary_large_image" />
```

Before committing your customized card:

- Check it at **300 px wide**: the name and one-line summary must still be readable (keep
  text at 36 px+ at 1200 px wide).
- Check a **center 630x630 crop**: LinkedIn, X `summary`, and WhatsApp crop to a square, so
  the name and logo must fit inside it (keep the summary and URL at least 60 px from edges).
- Avoid app screenshots (illegible at preview size), stick to one idea, and keep the summary
  and URL on the card even though meta tags repeat them (X and LinkedIn often hide the text).
