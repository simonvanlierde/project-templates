# AGENTS.md

Notes for coding agents working on this Copier template. `just` lists the commands.

- Edit files under `template/`, not a rendered copy. `*.jinja` files render, the others
  copy as they are. The questions and validators are in `copier.yml`.
- Test a change by rendering it: `just check` runs the git hooks and
  `scripts/check-render.sh`, which renders every answer set with `--vcs-ref=HEAD`
  (uncommitted edits included). A new question, answer or file adds a render to
  `scripts/render/cases.sh` and its checks to that area's file in `scripts/render/`.
  The files run in the order check-render.sh sources them, and later checks read
  state that earlier ones leave, so add to a file rather than reorder. CI runs cases.sh
  once, then the other areas in the `render-checks` groups in ci.yml, each on its own copy
  of the renders. A check that reads a render, file or variable another area makes goes in
  that area's group, and a cases.sh variable a later area reads goes into `.cases-vars`.
- The cases area tags HEAD only in a private clone under OUT, so cases runs share no ref:
  they can overlap in one worktree or many, and a `git fetch` cannot break them.
- A render from an untagged commit records your local path as `_src_path`. Render a
  real project from a pushed tag.
- Every change that projects should receive goes in `CHANGELOG.md` under `[Unreleased]`,
  and breaking ones are marked **Breaking**. `DEVELOPMENT.md` has the setup, checks and release steps.
- Commits are Conventional Commits and have a DCO sign-off (`git commit -s`). The
  commit-msg hooks refuse the rest. Main is protected: open a pull request.
- Read `docs/decisions/README.md` before you change the template's structure. A choice
  that is costly to reverse gets a record there.
- Keep the template's own standards in step with what it renders. A hook, workflow or
  file a generated project gets is worth having here too.
