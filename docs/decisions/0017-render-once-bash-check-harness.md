---
status: accepted
date: 2026-12-11
---

# Render once, check in bash areas

## Context and Problem Statement

The template's own checks read what Copier renders: which files each answer set produces,
what they contain, and whether the generated hooks, recipes and workflows pass. There are
about 55 answer sets, and each Copier render takes seconds of CPU. The checks are about 7,100
lines of bash in `scripts/check-render.sh` and `scripts/render/`. Porting them to pytest or
bats, or giving each check its own renders, comes up in reviews, and either would touch every
check the template has.

## Considered Options

* Each check renders the answer sets it needs
* Port the checks to pytest or bats
* Render every answer set once, then run read-only bash areas over the renders

## Decision Outcome

Chosen: render once, then check in bash areas.

* `scripts/render/cases.sh` renders every answer set once, in parallel, and holds only the
  checks that must see a render before a later one changes it.
* Every other area (`check-render.sh:86`) reads the cases renders and runs alone, or
  again on the same output. Each run first deletes what an earlier area left
  beside the renders (`check-render.sh:149-156`), and refuses renders older than the template
  files (`check-render.sh:126-148`).
* An assertion is a plain `test` or `grep`. The ERR trap prints the failing `file:line`
  (`check-render.sh:9`). `lacks`, `has`, `quiet` and `pin` (`check-render.sh:11-36`) cover
  a missing file, a pipe under `pipefail`, noisy tools and the version pins in `copier.yml`.
* The cases render that needs a tag tags a private clone, never the repo
  (`scripts/render/cases.sh:272-278`), so a `git fetch` cannot prune it and two runs cannot
  share it.
* CI runs cases once, uploads the renders, and runs the other areas in groups, each on its own
  copy (`.github/workflows/ci.yml:431-449`). The groups only spread the wall time. One run
  takes its areas in the `all_areas` order, so `coverage` still comes before `update`, which
  adds renders of its own.

What not to change without a record that supersedes this one:

* bash and the `grep`/`test` assertion style. Each failure already names its line, and a
  pytest or bats port costs days and prevents no failure seen so far.
* the render-once model, and the split of cases from the other areas in CI.
* `scripts/render/coverage.sh`, which fails when a template file lands in no render, the
  stale-render guard and the private-clone tag.
* lazy rendering per area. Five areas (`parse`, `ci`, `web`, `repo` and `recipes`) loop over
  every render, so per-area cases would save nothing.

### Consequences

* Good: an area author learns one interface (a directory of renders and four helpers) and
  gets every render for free.
* Good: a failed run keeps its renders, and `scripts/check-render.sh <out> <area>` reruns one
  area against them in seconds to minutes.
* Bad: bash at this size needs care: `set -e` skips a bare `! cmd`, and `grep -q` in a pipe
  can fail on SIGPIPE. The helpers and comments in `check-render.sh` hold these rules.
* Bad: a full local run renders every answer set and uses every core.

### Confirmation

`scripts/test-render-inputs.sh`, run by `scripts/render/refusals.sh:5`, drives the real
`check-render.sh` on a scratch repo. It checks that no tag lands in the repo, that a rerun
removes what an earlier one left, that a changed template refuses old renders, and that
`ci.yml` runs every area in `all_areas` exactly once. `check-render.sh:173-180` fails an area
that leaves an absolute link in a case render. No check stops a new area from writing into
the shared renders.
