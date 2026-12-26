#!/usr/bin/env -S uv run --script
# /// script
# requires-python = ">=3.11"
# dependencies = ["pyyaml"]
# ///
"""Fail when the docs drift from copier.yml or from each other.

- Every question Copier can ask has a row in a docs/usage.md questions table.
- README.md and docs/choose.md create the project directory with the same lines.
- DEVELOPMENT.md's "Set up" names every tool `just check` needs.
- ARCHITECTURE.md names every render area, and every repo path it gives exists.
"""

import re
import sys
from pathlib import Path

import yaml

root = Path(__file__).resolve().parent.parent
errors = []

questions = yaml.safe_load((root / "copier.yml").read_text())
usage = (root / "docs/usage.md").read_text()
section = usage.split("\n## The questions\n", 1)[1].split("\n## ", 1)[0]
cells = "\n".join(line for line in section.splitlines() if line.startswith("|"))
for key, spec in questions.items():
    # `when: false` computes an answer; `ask: false` never prompts for it.
    if key.startswith("_") or not isinstance(spec, dict) or spec.get("when") is False or spec.get("ask") is False:
        continue
    if f"`{key}`" not in cells:
        errors.append(f"docs/usage.md: the question `{key}` has no row in the questions tables")

readme = (root / "README.md").read_text()
create = re.search(r"^mkdir \S+\ncd \S+\ngit init -b main$", readme, re.M)
if not create:
    errors.append("README.md: no mkdir, cd, git init -b main lines")
elif create.group(0) not in (root / "docs/choose.md").read_text().replace("<pre><code>", ""):
    errors.append(f"docs/choose.md: lacks README.md's create lines:\n{create.group(0)}")

setup = (root / "DEVELOPMENT.md").read_text().split("\n## Set up\n", 1)[1].split("\n## ", 1)[0]
# The tools the justfile, the render areas and their generated projects call.
for tool in ("uv", "just", "git", "jq", "prek", "Node", "pnpm", "Playwright", "cargo", "Docker", "setsid", "fuser", "flock"):
    if not re.search(rf"\b{tool}\b", setup):
        errors.append(f"DEVELOPMENT.md: \"Set up\" does not name {tool}")

architecture = (root / "ARCHITECTURE.md").read_text()
areas = re.search(r"^all_areas=\((.*)\)$", (root / "scripts/check-render.sh").read_text(), re.M).group(1).split()
errors += [f"ARCHITECTURE.md: the render area `{a}` is not named" for a in areas if f"`{a}`" not in architecture]
tops = {p.name for p in root.iterdir()}
for span in re.findall(r"`([^`\n]+)`", architecture):
    path = re.sub(r":[0-9-]+$", "", span).rstrip("/")
    # A command or placeholder has a space outside a Jinja tag, or a <...> part.
    if path.split("/")[0] not in tops or "<" in path or " " in re.sub(r"\{%.*?%\}", "", path):
        continue
    if not (root / path).exists():
        errors.append(f"ARCHITECTURE.md: `{span}` does not exist")

if errors:
    sys.exit("\n".join(errors))
