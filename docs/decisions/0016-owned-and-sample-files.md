---
status: accepted
date: 2026-12-11
---

# Owned and sample files

## Context and Problem Statement

After the first render, some files belong to the project: a README it rewrote, a CHANGELOG
with its releases, a `CITATION.cff` with its DOI. Others are samples that the project
replaces or deletes, such as `tests/test_add.py` or the web app's `App.tsx`. A plain
`copier update` three-way merges every rendered file, so it conflicts on an owned file the
project rewrote, and brings back a sample the project deleted. Each generated project
depends on how the template sorts its files into these groups, so moving a file between
them changes what every project's next update does.

## Considered Options

* Merge every file on update, and let the project resolve conflicts
* Skip owned files on update, and let deleted samples come back
* Owned files in `_skip_if_exists`; samples in `_skip_if_exists` and an update-only `_exclude`

## Decision Outcome

Chosen: two groups in `copier.yml:4-112`, with the reasons in its comments.

* **Owned** files are in `_skip_if_exists` only. Copier writes one once and then leaves it
  alone. An update re-creates an owned file the project deleted, so a release can add a new
  owned file to existing projects. A few files that a recipe or workflow needs, such as
  `tests/test_benchmarks.py` and `docs/og-card.html`, are owned for that reason.
* **Samples** are in `_skip_if_exists` and in `_exclude` behind
  `{% if _copier_operation == 'update' %}`. A copy renders them once, and an update never
  touches them, so a deleted sample stays deleted.

Every other rendered file is the template's and is three-way merged on update.

The sample paths are written twice. Copier 9.19 reads each `_skip_if_exists` entry as one
pattern, and cannot read the list from `_exclude`. Each entry starts with `/`, because Copier
matches these like `.gitignore` lines: a bare `README.md` would also skip `data/README.md`.
Each entry also renders without answers (each `*_dir` falls back to `.`), because Copier
9.19.1 renders both lists before it loads the answers when a project deleted a rendered file.

`docs/updates.md` lists the owned files and the samples for project maintainers.

### Consequences

* Good: an update never conflicts on a file the project owns, and never brings back a sample
  it deleted.
* Good: a release can add an owned file to existing projects.
* Bad: a template change to an owned file or a sample never reaches existing projects. A
  change they need goes in the release notes as a step to make by hand.
* Bad: the sample list is written twice, and an entry under a nested `*_dir` still misses in
  a project that deleted a rendered file (`copier.yml:4-10`, `docs/updates.md:27-30`).

### Confirmation

`scripts/render/update.sh:465-484` checks that every sample in `_skip_if_exists` has its
update-only `_exclude` entry, and that no other `_exclude` entry reads the operation.
`update.sh:486-500` checks that every entry renders without answers to a pattern that matches
the path it names. `update.sh:502-573` updates projects across a template change to those
files, and checks that deleted samples stay deleted and deleted owned files come back.
`scripts/render/cases.sh:268-270` refuses an entry without a leading `/`.
