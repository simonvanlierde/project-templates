# ruff: noqa: INP001 -- scripts is an implicit namespace
"""Check the cache writes made by the actions used in this repo and its renders."""

import re
from collections import Counter
from typing import TYPE_CHECKING

if TYPE_CHECKING:
    from collections.abc import Iterable

DEFAULT_REF = "github.ref == format('refs/heads/{0}', github.event.repository.default_branch)"
OTHER_REF = DEFAULT_REF.replace(" == ", " != ", 1)
OR = "||"
EQUALS = "=="
PNPM_SETUP = "pnpm/setup"
CLOSED = "closed"
PUSH = "push"
CACHE_RESTORE = "actions/cache/restore"
CACHE_SAVE = "actions/cache/save"
# These events point github.ref at what the job builds. A pull_request_target
# event, for example, can expose the default ref while handling PR input.
REF_EVENTS = {"push", "pull_request", "schedule", "workflow_dispatch"}
# These revisions do not cache the pnpm executable independently of save-cache.
PNPM_STORE_ONLY = {
    "a0881977cd8ea73b1ed212236c99ca10dcc80cf4",  # 3.1.1
    "fa36a5ef7dcdefc3a7cb25655c122e00cf6e636e",  # 3.1.2
}


def _expression(value: object) -> str:
    if not isinstance(value, str):
        return ""
    return value.strip().removeprefix("${{").removesuffix("}}").strip()


def _disabled(value: object) -> bool:
    return value in (False, "false")


def _input_expression(value: object) -> str:
    if isinstance(value, str) and value.strip().startswith("${{") and value.strip().endswith("}}"):
        return _expression(value)
    return ""


def _guarded(condition: object) -> bool:
    cond = _expression(condition).removeprefix("!cancelled() && ")
    return cond == DEFAULT_REF or (cond.startswith(DEFAULT_REF + " && ") and OR not in cond)


def _literal_on_default(value: object) -> bool:
    # String inputs need an empty string on other refs, not a boolean.
    push = re.escape("github.event_name == 'push' && ")
    return bool(
        re.fullmatch(
            f"(?:{push})?" + re.escape(DEFAULT_REF) + r" && '[^']+' \|\| ''",
            _input_expression(value),
        )
    )


def _scoped_flag(with_: dict, name: str) -> bool:
    return _disabled(with_.get(name)) or _guarded(_input_expression(with_.get(name)))


_SAFE_ACTIONS = {
    "actions/cache": lambda _w: False,
    CACHE_SAVE: lambda _w: False,
    "actions/setup-go": lambda w: _scoped_flag(w, "cache"),
    "actions/setup-node": lambda w: (
        _disabled(w.get("package-manager-cache")) and (not w.get("cache") or _literal_on_default(w["cache"]))
    ),
    "actions/setup-python": lambda w: not w.get("cache") or _literal_on_default(w["cache"]),
    "astral-sh/setup-uv": lambda w: _disabled(w.get("enable-cache")) or _scoped_flag(w, "save-cache"),
    "codspeedhq/action": lambda w: _scoped_flag(w, "cache-instruments"),
    "docker/build-push-action": lambda w: not w.get("cache-to") or _literal_on_default(w["cache-to"]),
    "docker/setup-buildx-action": lambda w: _scoped_flag(w, "cache-binary"),
    "golangci/golangci-lint-action": lambda w: (
        w.get("skip-cache") in (True, "true")
        or w.get("skip-save-cache") in (True, "true")
        or _input_expression(w.get("skip-save-cache")) == OTHER_REF
    ),
    "j178/prek-action": lambda w: _scoped_flag(w, "cache"),
    "pnpm/action-setup": lambda w: not w.get("cache") or _scoped_flag(w, "cache"),
    # The lockfile verification verdict is separately cached regardless of these inputs.
    # save-cache does not disable writes of the pnpm executable when cache is enabled.
    PNPM_SETUP: lambda w: not w.get("cache") or _scoped_flag(w, "cache"),
    "withastro/action": lambda _w: False,  # Also caches the package manager with Astro cache disabled.
    "swatinem/rust-cache": lambda w: _scoped_flag(w, "save-if"),
}


def audit(workflow: dict) -> tuple[list[tuple[str, str]], Counter[str]]:
    """Return unguarded actions and counts for the known action families."""
    events = workflow.get(True, workflow.get("on", {}))
    pr = events.get("pull_request") if isinstance(events, dict) else None
    has_closed_pr = isinstance(pr, dict) and CLOSED in pr.get("types", ())
    events = {events} if isinstance(events, str) else set(events)
    # A merged pull_request: closed run can expose the base branch as github.ref.
    ref_is_safe = events <= REF_EVENTS and not has_closed_pr
    checks: Counter[str] = Counter()
    problems = []
    for job_id, job in workflow["jobs"].items():
        for step in job.get("steps", []):
            uses, _, pin = step.get("uses", "").lower().partition("@")
            check = _SAFE_ACTIONS.get(uses)
            if check is None:
                continue
            checks[uses] += 1
            guarded_ref = _guarded(job.get("if")) or _guarded(step.get("if"))
            inputs = step.get("with") or {}
            # Inputs that disable all writes also pass on a workflow with other events.
            if ref_is_safe:
                safe = guarded_ref or check(inputs)
            else:
                # A nonempty input can still enable writes. Keep it nonempty while
                # making the conditional ref no longer count as a safe guard.
                safe = check(
                    {
                        key: value.replace(DEFAULT_REF, "?").replace(OTHER_REF, "?")
                        if isinstance(value, str)
                        else value
                        for key, value in inputs.items()
                    }
                )
            if uses == PNPM_SETUP and pin in PNPM_STORE_ONLY:
                # This old store save gate does not suppress the small verdict record.
                save = inputs.get("save-cache")
                safe |= _disabled(save) or (ref_is_safe and _guarded(_input_expression(save)))
            if not safe:
                problems.append((job_id, step["uses"]))
    return problems, checks


CacheIdentity = tuple[str, str, str, str]


def _seed_events(workflow: dict) -> set[str]:
    events = workflow.get(True, workflow.get("on", {}))
    if isinstance(events, str):
        events = [events]
    possible = {"schedule", "workflow_dispatch", PUSH}.intersection(events)
    push = events.get(PUSH) if isinstance(events, dict) else None
    # Specifying only tag filters disables branch pushes.
    if (
        isinstance(push, dict)
        and push.keys() & {"tags", "tags-ignore"}
        and not push.keys() & {"branches", "branches-ignore"}
    ):
        possible.discard(PUSH)
    return possible


def _on_default_events(events: set[str], condition: object) -> set[str]:
    expr = _expression(condition)
    if _disabled(condition):
        return set()
    if OR in expr:
        return events
    # Recognize simple conjuncts without attempting to evaluate arbitrary expressions.
    for term in expr.split(" && "):
        if term in {"false", OTHER_REF}:
            return set()
        match = re.fullmatch(r"github\.event_name (==|!=) '([a-z_]+)'", term)
        if match:
            operation, name = match.groups()
            events = events & {name} if operation == EQUALS else events - {name}
    return events


def unseeded_restores(workflows: Iterable[tuple[str, dict]]) -> list[tuple[str, CacheIdentity]]:
    """Find explicit restores without a matching, reachable writer in the same project."""
    restores: list[tuple[str, CacheIdentity]] = []
    saved: set[CacheIdentity] = set()
    for name, workflow in workflows:
        events = _seed_events(workflow)
        for job in workflow["jobs"].values():
            job_events = _on_default_events(events, job.get("if"))
            context = (str(job.get("runs-on")), str(job.get("container")))
            primary_keys: dict[str, tuple[str, set[str]]] = {}
            for step in job.get("steps", []):
                action = step.get("uses", "").lower().partition("@")[0]
                if action not in {CACHE_RESTORE, CACHE_SAVE}:
                    continue
                step_events = _on_default_events(job_events, step.get("if"))
                if action == CACHE_RESTORE:
                    settings = step["with"]
                    cache = (settings["key"], settings["path"], *context)
                    restores.append((name, cache))
                    if step.get("id"):
                        primary_keys[f"${{{{ steps.{step['id']}.outputs.cache-primary-key }}}}"] = (
                            cache[0],
                            step_events,
                        )
                elif step_events:
                    settings = step["with"]
                    key = settings["key"]
                    if key.startswith("${{ steps."):
                        linked = primary_keys.get(key)
                        if linked is None or not step_events & linked[1]:
                            continue
                        key = linked[0]
                    saved.add((key, settings["path"], *context))
    return [(name, cache) for name, cache in restores if cache not in saved]
