---
status: accepted
date: 2026-12-11
---

# Old answers are read in defaults

## Context and Problem Statement

Every generated project stores its answers in `.copier-answers.yml`, and its weekly
`copier-update.yml` runs `copier update` against the next release. When a release renames
or replaces a question, the old answer must still reach the new one, or the update quietly
changes what the project renders.

Copier offers `_migrations` and `_tasks` for this. Both run commands from the template, so
Copier refuses them unless the update passes `--trust`. Every project's update workflow
would then trust the template to run code on its runner, on every update.

Until now the template kept old answers working without saying how, or for how long. Five
places in `copier.yml` carry that weight:

* `has_previous_answers` (`copier.yml:179-186`) tells an update from a copy. Copier leaves
  `_copier_operation` unset while defaults render, so the defaults below use this instead.
* `python_kind` reads the `kind` answer from before 0.15.0 (`copier.yml:235-247`).
* `level` reads the `openssf_badge` answer from before 0.15.0 (`copier.yml:591-606`).
* `extras` reads the per-feature booleans and `test_extras` from before 0.15.0, and maps
  `python_windows` from before 0.18.0 to `platforms` (`copier.yml:615-653`).
* `docs_engine` keeps a docs site from before 0.16.0 on Zensical (`copier.yml:704-722`).

## Considered Options

* `_migrations` that rewrite old answers, with `--trust` in every project's update workflow
* Defaults that read the old answers, kept forever
* Defaults that read the old answers, kept for a fixed window of releases

## Decision Outcome

Chosen: defaults that read the old answers, kept for a window of three minor releases.

The template has no `_migrations` and no `_tasks`. A renamed or replaced answer is read in
the new question's `default`, from the stored answer Copier passes in or from
`_copier_answers`. The comment above each shim names the release whose answers files it
reads ("Answers files from before 0.15.0 ...").

The window: a release reads the answers files of the three minor versions before it. So
0.20.0 updates a project from any 0.17, 0.18 or 0.19 release in one step. A shim that only
older answers files need may go. Its removal is marked **Breaking** in `CHANGELOG.md`, names
the oldest release that still reads those answers, and tells an older project to update to
that release first (`copier update --vcs-ref vX.Y.Z`), then to the new one. The shim's
regression in `scripts/render/update.sh` goes in the same change.

### Consequences

* Good: the weekly update never needs `--trust`, so a template release cannot run code on a
  project's runner.
* Good: a project that skips a few releases still updates in one step.
* Good: each shim and its regression can go once its window ends, so `copier.yml` does not
  only grow.
* Bad: a default that reads old answers is harder to read than a migration script. The
  comment above it carries the reason and the release.
* Bad: a project older than the window needs two updates by hand. The weekly workflow
  updates only to the latest release.

### Confirmation

`scripts/render/update.sh` renders projects from released tags and updates them to the
working tree: v0.14.0 and v0.12.0 answers through the move to `extras`, `kind` and
`openssf_badge` (`update.sh:599-741`), a v0.17.1 `extras` list that names `python_windows`
(`update.sh:748-782`), and v0.15.0 docs sites that must stay on Zensical
(`update.sh:784-821`). No check enforces the window itself: nothing fails when a shim
outlives it, and nothing fails when one goes early without its **Breaking** line.

## Pros and Cons of the Options

### `_migrations` with `--trust`

* Good: each rename is a short script that runs once, and `copier.yml` stays plain.
* Bad: every project's update workflow trusts the template to run code, on every update.
* Bad: hard to undo. Once projects pass `--trust`, taking it away breaks any migration that
  is still in the window.

### Shims kept forever

* Good: a project of any age updates in one step.
* Bad: every rename adds a branch to a default for good, and its regression to `update.sh`.
