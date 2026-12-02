# The CML golden path

Set up a repo in `CMLPlatform`, the GitHub organisation for Leiden University's
Institute of Environmental Sciences (CML). Render the shared template first, then add
the CML settings. Stop after the checks unless you need to publish or deploy.

## The route

1. **Render.** Run `copier copy` from a pushed release tag, with the command [Help me choose](choose.md) prints or your own answers. A research package or data pipeline picks the `research` or `data-pipeline` [kind](python-kinds.md); a service picks `web-service`. Run `just check`, push to `CMLPlatform`, and run `just repo-settings` to protect `main` and `v*` tags.
2. **Layer the CML overlay.** Contacts, org defaults, and monitoring-hub spoke config live in CML's own overlay template (ask a `CMLPlatform` maintainer for its repo URL and access), applied after this template with `.copier-answers.cml.yml` ([Layering another template](usage.md#layering-another-template)). This template stays free of any one organisation's setup. The weekly `copier-update` PR updates both answers files ([Updates](updates.md#keeping-your-project-up-to-date)).
3. **CI.** Every render gets the CI workflows and git hooks in [CI checks](ci-baseline.md#what-every-scaffold-gets): pinned actions, least-privilege permissions, lint, types, tests and dependency audits for each stack. There is no cross-repo reusable workflow: each repo has its own copy and `copier update` keeps the copies current.
4. **Citation.** A licensed library, research package or data pipeline renders `CITATION.cff` and `codemeta.json`, kept consistent by `citesync` ([Public repositories and citation](ci-baseline.md#public-repositories-and-citation)).
5. **Signed release.** Add your SSH signing key to `.github/allowed_signers`. Run `just release X.Y.Z` to update `CHANGELOG.md`, review the release, run `just review-stamp` to hash the reviewed files, and merge both commits. Then run `just release X.Y.Z` again on `main` to sign and push the `vX.Y.Z` tag. The tag ruleset controls who can publish a tag. CI checks the signature and attaches Sigstore provenance where the workflow supports it ([Publishing](setup.md#publishing), [Signed release tags](setup.md#signed-release-tags), [First release](setup.md#first-release)).
6. **Container.** The `docker` stack builds a Python image, scanned with Trivy, and with `publish_to_ghcr` pushes it to GitHub Container Registry with an attestation ([Choosing your stacks](usage.md#choosing-your-stacks), [CI checks](ci-baseline.md)).
7. **Deploy.** For backend containers, pull the GHCR image in a [Compose-only repo](usage.md#compose-only-repos) (`--data 'stacks=[docker]'`). For frontends and static sites, deploy from `main` to Cloudflare Workers or GitHub Pages as [Hosting](hosting.md) describes.
8. **Telemetry.** A `web-service` exports traces and request-duration histograms over OTLP when `OTEL_EXPORTER_OTLP_ENDPOINT` is set. Point it at the CML monitoring hub (URL and auth headers live in the CML monitoring hub repo) and set `OTEL_RESOURCE_ATTRIBUTES` to `project=<slug>,env=production`, the two keys the hub uses to tell projects and environments apart ([web-service telemetry](python-kinds.md#web-service)). The hub's Alloy spoke config comes from the same CML overlay in step 2.

## Adoption count

[Issue #221](https://github.com/simonvanlierde/project-templates/issues/221) tracks the
quarterly count. On 2026-09-27, 5 of 19 repos had CI and one had `CITATION.cff`.
[Decision 0008](decisions/0008-three-audiences-in-order.md) sets the adoption target:
three CML repos render from the template and update through their weekly PR.
