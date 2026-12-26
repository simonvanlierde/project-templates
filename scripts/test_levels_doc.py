"""Tests for levels_doc.py: the validator that guards the generated Levels table."""

import datetime as dt
import importlib.util
import sys
from pathlib import Path

import pytest

HERE = Path(__file__).resolve().parent
spec = importlib.util.spec_from_file_location("levels_doc", HERE / "levels_doc.py")
assert spec
assert spec.loader
levels_doc = importlib.util.module_from_spec(spec)
sys.modules["levels_doc"] = levels_doc
spec.loader.exec_module(levels_doc)

GOOD = {
    "area": "Docs",
    "level": "standard",
    "traits": ["cli"],
    "text": "Keep a changelog.",
    "source": "Keep a Changelog",
    "verify": "automated",
    "since": dt.date(2027, 1, 1),
}


def test_a_complete_requirement_has_no_problems():
    assert levels_doc.problems("changelog", GOOD) == []


@pytest.mark.parametrize(
    ("change", "message"),
    [
        ({"level": "gold"}, "level 'gold'"),
        ({"traits": ["mobile"]}, "traits ['mobile'] unknown"),
        ({"verify": "guess"}, "verify 'guess'"),
        ({"since": "2027-01-01"}, "since is not a date"),
        ({"since": dt.datetime(2027, 1, 1, 9, tzinfo=dt.UTC)}, "since is a datetime"),
        ({"text": "a | b"}, "text must be one line"),
        ({"source": "a\nb"}, "source must be one line"),
        ({"extra": "x"}, "unknown"),
    ],
)
def test_each_defect_is_named(change: dict, message: str):
    found = levels_doc.problems("changelog", GOOD | change)
    assert any(message in p and p.startswith("levels.toml: requirement.changelog:") for p in found), found


def test_the_table_sorts_by_level_and_rejects_bad_records():
    data = {"version": "1.2.3", "requirement": {"b": GOOD | {"level": "community"}, "a": GOOD | {"level": "minimal"}}}
    rows = [line for line in levels_doc.table(data).splitlines() if line.startswith("| `")]
    assert [r.split("`")[1] for r in rows] == ["a", "b"]
    assert "Levels version 1.2.3" in levels_doc.table(data)
    with pytest.raises(SystemExit, match="level 'gold'"):
        levels_doc.table({"version": "1", "requirement": {"a": GOOD | {"level": "gold"}}})
