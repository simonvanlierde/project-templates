---
status: accepted
date: 2026-12-11
---

# One template updater for both bots

## Context and Problem Statement

`copier-update.yml` rendered only with Dependabot. Renovate projects got template releases
from Renovate's own Copier manager instead. On a conflict that manager commits Copier's
`<<<<<<< before updating` markers into project files, and it has no setting for Copier's
conflict mode. Its update PRs then fail the `copier-update-conflict` hook and need a hand fix,
in every Renovate project, on every release that conflicts. The Copier rule in
`renovate.json5` also set `minimumReleaseAge: null`, so Renovate projects took a template tag
on the day it was pushed.

## Considered Options

* Keep Renovate's Copier manager and document the hand fix
* Render `copier-update.yml` for both bots and turn Renovate's Copier manager off
* Run Renovate's Copier manager with a post-upgrade task that resolves the markers

## Decision Outcome

Chosen: `copier-update.yml`, `publish-copier-update.sh` and the `copier-update` environment
render for every project, and the rendered `renovate.json5` has
`{ matchManagers: ['copier'], enabled: false }`. Every project gets one updater that
keeps the project's file on a conflict and writes the merge to a `.rej` file, with the pin
resolver, the week-old-tag wait and the update App.

A post-upgrade task would run project code on Renovate's runner with Renovate's token,
which the separate read-only Copier job avoids.

The week-old-tag exemption for templates under `simonvanlierde/` renders only when
`github_user` is `simonvanlierde`, as the bots' own cooldown exemptions do. The same holds
for the data-pipeline's `exclude-newer-package = { sourceledger = false }`. Elsewhere the
template's `sourceledger` floor must be a release at least a week old: CI's data-pipeline
row renders for `example-org` and resolves with `exclude-newer = "1 week"`, so a younger
floor fails the pull request that raises it.

### Consequences

* Good: a conflict lands in a `.rej` file under either bot, and the PR stays a draft until
  someone resolves it.
* Good: Renovate projects get the week's wait on template tags.
* Bad: breaking for existing Renovate projects. The workflow arrives only through one more
  update, which Renovate's manager can no longer open, so each project runs
  `copier update --conflict rej` once by hand.
* Bad: without the update App, a Renovate project's update that changes a workflow becomes
  an issue, as it already did for Dependabot projects.

### Confirmation

`scripts/render/stacks.sh` checks that Renovate renders have the workflow and the disabled
Copier rule. `scripts/render/update.sh` runs its workflow harness against a Dependabot render
of another owner and a Renovate render of the author's own, including a one-day-old tag on
the author's template that waits in the first and is taken in the second.
`scripts/render/repo.sh` checks that `just repo-settings` creates the environment under
Renovate, and `scripts/render/recipes.sh` checks the `sourceledger` exemption by owner.
