# project-templates documentation

Use this [Copier](https://copier.readthedocs.io) template to start a Python,
TypeScript, Rust, Go or Docker repo. Combine stacks as needed. Each repo gets
local checks, CI and a weekly template update PR.

## Start your first project

1. [Choose a project type](choose.md) to get a Copier command, or
   [pick your stacks](usage.md#choosing-your-stacks) yourself.
2. Install the tools in the [quick start](https://github.com/simonvanlierde/project-templates#quick-start)
   and run Copier in an empty repository.
3. Follow the generated DEVELOPMENT.md (or Development in the README on older renders) and run `just check`.

## What every project gets

- **One local check:** `just check` runs the lint, format, type and test steps, and CI runs
  more ([CI checks](ci-baseline.md#what-every-scaffold-gets)).
- **Locked-down CI:** workflows pin actions to digests, start with read-only permissions and
  are audited by zizmor ([CI checks](ci-baseline.md#what-every-scaffold-gets)).
- **A weekly template update PR** that merges template changes and leaves the files you own
  alone ([Updates](updates.md#keeping-your-project-up-to-date)).
- **Signed releases:** packages publish only from a signed version tag, and images from that
  tag and from `main` ([Set up the repo](setup.md#signed-release-tags)).
- **A written threat model** and a list of the workflows that hold publishing tokens
  ([Architecture and security](design.md)).

## Reference

- **Updating?** [Review a template update](updates.md#keeping-your-project-up-to-date) or
  [adopt the template in an existing repo](updates.md#adopting-the-template-in-an-existing-repo).
- **Setting up GitHub?** See [branch protection and publishing](setup.md),
  [hosting](hosting.md) or [repo levels and the OpenSSF badge](levels.md).
- **Working at Leiden University's CML?** Follow the [CML setup guide](cml-golden-path.md) from render to monitoring.
