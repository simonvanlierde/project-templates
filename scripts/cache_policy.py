# ruff: noqa: INP001 -- scripts is an implicit namespace
"""Check the cache writes made by the actions used in this repo and its renders."""

import re
from collections import Counter

DEFAULT_REF = "github.ref == format('refs/heads/{0}', github.event.repository.default_branch)"
OTHER_REF = DEFAULT_REF.replace(" == ", " != ", 1)
OR = "||"
# These events point github.ref at what the job builds. A pull_request_target
# event, for example, can expose the default ref while handling PR input.
REF_EVENTS = {"push", "pull_request", "schedule", "workflow_dispatch"}


def _expression(value: object) -> str:
    if not isinstance(value, str):
        return ""
    return value.strip().removeprefix("${{").removesuffix("}}").strip()


def _disabled(value: object) -> bool:
    return value in (False, "false")


def _guarded(condition: object) -> bool:
    cond = _expression(condition).removeprefix("!cancelled() && ")
    return cond == DEFAULT_REF or (cond.startswith(DEFAULT_REF + " && ") and OR not in cond)


def _literal_on_default(value: object) -> bool:
    # String inputs need an empty string on other refs, not a boolean.
    push = re.escape("github.event_name == 'push' && ")
    return bool(
        re.fullmatch(
            f"(?:{push})?" + re.escape(DEFAULT_REF) + r" && '[^']+' \|\| ''",
            _expression(value),
        )
    )


def _scoped_flag(with_: dict, name: str) -> bool:
    return _disabled(with_.get(name)) or _guarded(with_.get(name))


_SAFE_ACTIONS = {
    "actions/cache": lambda _w: False,
    "actions/cache/save": lambda _w: False,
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
        or _expression(w.get("skip-save-cache")) == OTHER_REF
    ),
    "j178/prek-action": lambda w: _scoped_flag(w, "cache"),
    "pnpm/action-setup": lambda w: not w.get("cache") or _scoped_flag(w, "cache"),
    # The lockfile verification verdict is separately cached regardless of these inputs.
    # save-cache does not disable writes of the pnpm executable when cache is enabled.
    "pnpm/setup": lambda w: not w.get("cache") or _scoped_flag(w, "cache"),
    "swatinem/rust-cache": lambda w: _scoped_flag(w, "save-if"),
}


def audit(workflow: dict) -> tuple[list[tuple[str, str]], Counter[str]]:
    """Return unguarded actions and counts for the known action families."""
    events = workflow.get(True, workflow.get("on", {}))
    events = {events} if isinstance(events, str) else set(events)
    checks: Counter[str] = Counter()
    problems = []
    for job_id, job in workflow["jobs"].items():
        for step in job.get("steps", []):
            uses = step.get("uses", "").split("@")[0].lower()
            check = _SAFE_ACTIONS.get(uses)
            if check is None:
                continue
            checks[uses] += 1
            guarded_ref = _guarded(job.get("if")) or _guarded(step.get("if"))
            inputs = step.get("with") or {}
            # Inputs that disable all writes also pass on a workflow with other events.
            if events <= REF_EVENTS:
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
            if not safe:
                problems.append((job_id, step["uses"]))
    return problems, checks
