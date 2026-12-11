# The CML golden path

Set up a repo in `CMLPlatform`, the GitHub organisation for Leiden University's
Institute of Environmental Sciences (CML). Render the shared template first, then add
the CML settings. Stop after the checks unless you need to publish or deploy.

## The route

1. **Render.** Run `copier copy` from a pushed release tag, with the command [Help me choose](choose.md) prints or your own answers. A research package or data pipeline picks the `research` or `data-pipeline` [kind](python-kinds.md); a service picks `web-service`. Run `just check`, push to `CMLPlatform`, and run `just repo-settings` to protect `main` and `v*` tags.
2. **Layer the CML overlay.** After the first commit, copy the project layer of CML's overlay
   template, [`CMLPlatform/monitoring`](https://github.com/CMLPlatform/monitoring), into the repo:

   ```sh
   copier copy gh:CMLPlatform/monitoring .
   ```

   Copier takes the newest tag and asks for the layer (the default, `project`), the `project` and
   `env` labels, the hub's endpoint and an optional contact address. It saves the answers in
   `.copier-answers.cml.yml` ([Layering another template](usage.md#layering-another-template)).
   The layer writes `telemetry.env.example` and a wrapper for scheduled jobs: commit them. The
   repo that owns the server also takes the host layer, with `layer=host` and
   `--answers-file .copier-answers.cml-host.yml`. The overlay's
   [onboarding steps](https://github.com/CMLPlatform/monitoring/blob/main/templates/README.md)
   cover both layers. This template stays free of any one organisation's setup. The weekly
   `copier-update` PR updates every answers file ([Updates](updates.md#keeping-your-project-up-to-date)).
3. **CI.** Every render gets the CI workflows and git hooks in [CI checks](ci-baseline.md#what-every-scaffold-gets): pinned actions, least-privilege permissions, lint, types, tests and dependency audits for each stack. There is no cross-repo reusable workflow: each repo has its own copy and `copier update` keeps the copies current.
4. **Citation.** A licensed library, research package or data pipeline renders `CITATION.cff` and `codemeta.json`, kept consistent by `citesync` ([Public repositories and citation](ci-baseline.md#public-repositories-and-citation)).
5. **Signed release.** Add your SSH signing key to `.github/allowed_signers`. Run `just release X.Y.Z` to update `CHANGELOG.md`, review the release, run `just review-stamp` to hash the reviewed files, and merge both commits. Then run `just release X.Y.Z` again on `main` to sign and push the `vX.Y.Z` tag. The tag ruleset controls who can publish a tag. CI checks the signature and attaches Sigstore provenance where the workflow supports it ([Publishing](setup.md#publishing), [Signed release tags](setup.md#signed-release-tags), [First release](setup.md#first-release)).
6. **Container.** The `docker` stack builds a Python image, scanned with Trivy, and with `publish_to_ghcr` pushes it to GitHub Container Registry with an attestation ([Choosing your stacks](usage.md#choosing-your-stacks), [CI checks](ci-baseline.md)).
7. **Deploy.** Frontends and static sites deploy from `main` to Cloudflare Workers or GitHub
   Pages, as [Hosting](hosting.md) describes. A backend container runs on a server from a
   [Compose-only repo](usage.md#compose-only-repos):

   ```sh
   mkdir myproject-deploy
   cd myproject-deploy
   git init -b main
   copier copy --data 'stacks=[docker]' gh:simonvanlierde/project-templates "$PWD"
   ```

   Replace the example service in its `compose.yaml` with the image from step 6, pinned by
   digest. `<slug>` is the service repo's name in lower case, and `<port>` its `app_port`
   (8000 by default):

   ```yaml
   services:
     app:
       image: ghcr.io/cmlplatform/<slug>@sha256:<digest>
       ports:
         - "127.0.0.1:<port>:<port>"
       environment:
         OTEL_SERVICE_NAME: <slug>
         OTEL_EXPORTER_OTLP_ENDPOINT: ${OTEL_EXPORTER_OTLP_ENDPOINT:?required}
         OTEL_EXPORTER_OTLP_PROTOCOL: ${OTEL_EXPORTER_OTLP_PROTOCOL:?required}
         OTEL_EXPORTER_OTLP_HEADERS: ${OTEL_EXPORTER_OTLP_HEADERS:?required}
         OTEL_RESOURCE_ATTRIBUTES: ${OTEL_RESOURCE_ATTRIBUTES:?required}
         OTEL_SEMCONV_STABILITY_OPT_IN: ${OTEL_SEMCONV_STABILITY_OPT_IN:-http}
       restart: unless-stopped
       security_opt:
         - no-new-privileges:true
       cap_drop: [ALL]
   ```

   Copy the lines of the overlay's `telemetry.env.example` (step 2) into `.env.example`, so
   `just check` can resolve them. Keep the token empty there. Run `just check` and commit.

   The server needs a clone of the deploy repo, read access to the image, and a `.env` beside
   `compose.yaml` with the same lines and the hub's ingest token in `OTLP_AUTH_TOKEN`. Git
   ignores `.env`. Start the service on the server, then check that it answers:

   ```sh
   docker compose pull && docker compose up -d --wait
   curl -fsS http://127.0.0.1:<port>/health
   ```

   To roll out a new image, change the digest in `compose.yaml`, merge, pull the deploy repo on
   the server, and run the same two commands.
8. **Telemetry.** A `web-service` exports traces and request-duration histograms over OTLP when
   `OTEL_EXPORTER_OTLP_ENDPOINT` is set ([web-service telemetry](python-kinds.md#web-service)).
   The `.env` from step 7 points it at the CML monitoring hub and sets `OTEL_RESOURCE_ATTRIBUTES`
   to `project=<project>,env=<env>`, the two labels the hub uses to tell projects and
   environments apart. The overlay supplies the hub's endpoint. The ingest token and the
   dashboards stay with the hub's maintainers. The overlay's onboarding steps end with the
   queries that show the hub receives the data.

## Adoption count

[Issue #221](https://github.com/simonvanlierde/project-templates/issues/221) tracks the
quarterly count. On 2026-09-27, 5 of 19 repos had CI and one had `CITATION.cff`.
[Decision 0008](decisions/0008-three-audiences-in-order.md) sets the adoption target:
three CML repos render from the template and update through their weekly PR.
