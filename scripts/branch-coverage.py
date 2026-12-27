#!/usr/bin/env -S uv run --script
# /// script
# requires-python = ">=3.11"
# ///
"""List the Jinja branches in template/ and includes/ that no stored answers set renders.

Run by hand after a cases run, from the repo root:

    scripts/check-render.sh OUT cases
    scripts/branch-coverage.py OUT [OUT...]

A probe copy of the template gets a marker after each {% if %}, {% elif %} and {% else %}
tag, Copier renders it once per `OUT/*/.copier-answers.yml`, and every marker missing from
all renders is a branch no case takes. scripts/render/coverage.sh is the per-file floor;
this is the per-branch report, too slow for every run. Exit 1 when a branch is never taken
and not listed in UNREACHABLE below, or when a listed one is taken after all.
"""

import os
import re
import subprocess
import sys
import tempfile
from collections import Counter
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

# Branches no answers set can take, by `file:line:column` of the tag, each with its reason.
UNREACHABLE: dict[str, str] = {}

root = Path(__file__).resolve().parent.parent
# Raw blocks and comments are output or dropped as they are, so a tag inside one is no branch.
SKIP = re.compile(r"\{%-?\s*raw\s*-?%\}.*?\{%-?\s*endraw\s*-?%\}|\{#.*?#\}", re.DOTALL)
BRANCH = re.compile(r"\{%-?\s*(?:if|elif|else)\b.*?%\}", re.DOTALL)
MARK = re.compile(r"@@branch-(\d+)@@")


def instrument(text: str, rel: str, sites: list[str]) -> str:
    """Return text with a marker after each branch tag, appending each tag's `rel:line:column` to sites."""
    out, pos = [], 0
    skipped = [m.span() for m in SKIP.finditer(text)]
    for m in BRANCH.finditer(text):
        if any(a <= m.start() < b for a, b in skipped):
            continue
        out.append(text[pos : m.end()])
        out.append(f"@@branch-{len(sites)}@@")
        line_start = text.rfind("\n", 0, m.start()) + 1
        sites.append(f"{rel}:{text.count(chr(10), 0, m.start()) + 1}:{m.start() - line_start + 1}")
        pos = m.end()
    out.append(text[pos:])
    return "".join(out)


def main() -> int:
    if len(sys.argv) < 2:
        print("usage: branch-coverage.py OUT [OUT...]", file=sys.stderr)
        return 2
    answers = sorted(a for d in sys.argv[1:] for a in Path(d).glob("*/.copier-answers.yml"))
    if not answers:
        print("branch-coverage: no */.copier-answers.yml under the given directories", file=sys.stderr)
        return 2
    ci = (root / ".github/workflows/ci.yml").read_text()
    pin = re.search(r"^ *COPIER_VERSION: *(\S+)", ci, re.MULTILINE)
    if not pin:
        print("branch-coverage: ci.yml pins no COPIER_VERSION", file=sys.stderr)
        return 2
    copier_version = pin[1]
    env = os.environ | {"COPIER_SETTINGS_PATH": str(root / ".github/ci-copier-settings.yml")}
    sites: list[str] = []
    with tempfile.TemporaryDirectory() as tmp:
        probe = Path(tmp) / "probe"
        probe.mkdir()
        (probe / "copier.yml").write_text((root / "copier.yml").read_text())
        for top in ("template", "includes"):
            for src in sorted((root / top).rglob("*")):
                if not src.is_file():
                    continue
                rel = src.relative_to(root).as_posix()
                dst = probe / rel
                dst.parent.mkdir(parents=True, exist_ok=True)
                # Only .jinja files render; dir.jinja is read by copier.yml's validators, where
                # a marker would read as an error message.
                if src.suffix == ".jinja" and rel != "includes/dir.jinja":
                    dst.write_text(instrument(src.read_text(), rel, sites))
                else:
                    dst.write_bytes(src.read_bytes())

        def render(a: Path) -> set[int]:
            dest = Path(tmp) / "out" / a.parent.name
            cmd = ["uvx", "--exclude-newer", "1 week", f"copier@{copier_version}"]
            cmd += ["copy", "--defaults", "--overwrite", "--quiet"]
            cmd += ["--data-file", str(a), str(probe), str(dest)]
            run = subprocess.run(cmd, env=env, capture_output=True, text=True, check=False)
            if run.returncode:
                raise RuntimeError(f"render of {a} failed:\n{run.stderr}")
            seen = set()
            for f in dest.rglob("*"):
                if f.is_file():
                    seen.update(int(i) for i in MARK.findall(f.read_text(errors="replace")))
            return seen

        with ThreadPoolExecutor(os.cpu_count()) as pool:
            taken = Counter(i for seen in pool.map(render, answers) for i in seen)
    never = [s for i, s in enumerate(sites) if not taken[i]]
    once = sum(1 for i in range(len(sites)) if taken[i] == 1)
    print(f"{len(sites)} branches, {len(answers)} answers sets: {len(never)} never taken, {once} taken by one set")
    unlisted = [s for s in never if s not in UNREACHABLE]
    stale = [s for s in UNREACHABLE if s not in never]
    for s in never:
        print(f"never: {s}" + (f"  (unreachable: {UNREACHABLE[s]})" if s in UNREACHABLE else ""))
    for s in stale:
        print(f"listed as unreachable but taken, or moved: {s}")
    return 1 if unlisted or stale else 0


if __name__ == "__main__":
    sys.exit(main())
