# ruff: noqa: PT009 -- use the standard-library test runner within render checks
"""Regression cases for automatic and explicit GitHub Actions cache writers."""

import unittest

from scripts.cache_policy import DEFAULT_REF, audit, unseeded_restores


class CachePolicyTests(unittest.TestCase):
    def check(
        self,
        action: str,
        settings: dict | None = None,
        *,
        step_if: str = "",
        job_if: str = "",
        events: list[str] | dict | None = None,
        pin: str = "pin",
    ) -> bool:
        on = ["pull_request", "schedule", "workflow_dispatch"] if events is None else events
        step = {"uses": f"{action}@{pin}", "with": settings or {}, "if": step_if}
        workflow = {True: on, "jobs": {"check": {"if": job_if, "steps": [step]}}}
        problems, _ = audit(workflow)
        return bool(problems)

    def test_explicit_save_requires_default_branch(self):
        for condition, refused in (
            ("github.event_name != 'pull_request'", True),
            (DEFAULT_REF + " || steps.cache.outputs.cache-hit != 'true'", True),
            ("contains('" + DEFAULT_REF.replace("'", "''") + "', github.ref)", True),
            (DEFAULT_REF + " && steps.cache.outputs.cache-hit != 'true'", False),
            ("!cancelled() && " + DEFAULT_REF + " && steps.cache.outputs.cache-hit != 'true'", False),
        ):
            with self.subTest(condition=condition):
                self.assertEqual(self.check("actions/cache/save", step_if=condition), refused)
        self.assertFalse(self.check("actions/cache/restore"))

    def test_default_ref_does_not_authorize_an_untrusted_event(self):
        for event in ("pull_request_target", "workflow_run", "issue_comment"):
            with self.subTest(event=event):
                self.assertTrue(self.check("actions/cache/save", job_if=DEFAULT_REF, events=[event]))
                self.assertTrue(
                    self.check(
                        "docker/build-push-action",
                        {"cache-to": "${{ " + DEFAULT_REF + " && 'type=gha' || '' }}"},
                        events=[event],
                    )
                )

    def test_closed_pull_request_can_have_the_default_ref(self):
        on = {"pull_request": {"types": ["closed"]}, "workflow_dispatch": None}
        self.assertTrue(self.check("actions/cache/save", step_if=DEFAULT_REF, events=on))
        self.assertFalse(self.check("actions/cache/restore", events=on))

    def test_implicit_writers_and_their_controls(self):
        ref_input = "${{ " + DEFAULT_REF + " }}"
        for action, settings in (
            ("j178/prek-action", {"cache": False}),
            ("astral-sh/setup-uv", {"save-cache": ref_input}),
            ("Swatinem/rust-cache", {"save-if": ref_input}),
            ("actions/setup-node", {"package-manager-cache": False}),
            ("actions/setup-go", {"cache": ref_input}),
            ("golangci/golangci-lint-action", {"skip-cache": True}),
            ("docker/setup-buildx-action", {"cache-binary": ref_input}),
            ("CodSpeedHQ/action", {"cache-instruments": ref_input}),
        ):
            with self.subTest(action=action):
                self.assertTrue(self.check(action))
                self.assertFalse(self.check(action, settings))
        value = "${{ " + DEFAULT_REF + " && matrix.shard == '1/4' }}"
        self.assertFalse(self.check("astral-sh/setup-uv", {"save-cache": value}))
        self.assertTrue(self.check("astral-sh/setup-uv", {"save-cache": DEFAULT_REF}))
        self.assertTrue(
            self.check("golangci/golangci-lint-action", {"skip-save-cache": DEFAULT_REF.replace(" == ", " != ")})
        )
        self.assertTrue(self.check("docker/build-push-action", {"cache-to": DEFAULT_REF + " && 'type=gha' || ''"}))

    def test_disable_astro_cache_does_not_disable_dependency_cache(self):
        self.assertTrue(self.check("withastro/action", {"cache": False}))
        self.assertFalse(self.check("withastro/action", {"cache": False}, job_if=DEFAULT_REF))

    def test_pnpm_store_is_distinct_from_the_verdict(self):
        for action in ("pnpm/setup", "pnpm/action-setup"):
            with self.subTest(action=action):
                self.assertFalse(self.check(action))
                self.assertTrue(self.check(action, {"cache": True}))
        self.assertTrue(self.check("pnpm/setup", {"cache": True, "save-cache": False}))
        flags = {"cache": True, "save-cache": "${{ " + DEFAULT_REF + " }}"}
        store_only = "fa36a5ef7dcdefc3a7cb25655c122e00cf6e636e"
        binary = "731dfb6463bbd11c11fd0ee11fe00ed0e36d48a1"
        self.assertFalse(self.check("pnpm/setup", flags, pin=store_only))
        self.assertTrue(self.check("pnpm/setup", flags, pin=binary))
        self.assertTrue(self.check("pnpm/setup", flags, pin=store_only, events=["pull_request_target"]))

    def test_a_cache_value_is_not_a_boolean_flag(self):
        ref_input = "${{ " + DEFAULT_REF + " }}"
        self.assertTrue(self.check("actions/setup-node", {"cache": ref_input, "package-manager-cache": False}))
        self.assertFalse(
            self.check(
                "actions/setup-node",
                {"cache": "${{ " + DEFAULT_REF + " && 'pnpm' || '' }}", "package-manager-cache": False},
            )
        )
        self.assertTrue(self.check("docker/build-push-action", {"cache-to": "type=gha"}))
        self.assertFalse(
            self.check("docker/build-push-action", {"cache-to": "${{ " + DEFAULT_REF + " && 'type=gha' || '' }}"})
        )

        self.assertFalse(
            self.check(
                "docker/build-push-action",
                {
                    "cache-to": "${{ github.event_name == 'push' && " + DEFAULT_REF + " && 'type=gha' || '' }}",
                },
            )
        )

    def test_restore_needs_a_reachable_default_branch_writer(self):
        restore = {"id": "store", "uses": "actions/cache/restore@pin", "with": {"key": "pnpm", "path": "store"}}
        save = {
            "uses": "actions/cache/save@pin",
            "if": DEFAULT_REF,
            "with": {"key": "${{ steps.store.outputs.cache-primary-key }}", "path": "store"},
        }
        for events, job_if, steps, seeded in (
            ("pull_request", "", [restore, save], False),
            ({"push": {"tags": ["v*"]}}, "", [restore, save], False),
            (["push", "pull_request"], "github.event_name == 'pull_request'", [restore, save], False),
            ("workflow_dispatch", False, [restore, save], False),
            ("schedule", "", [save, restore], False),
            (["push", "workflow_dispatch"], "github.event_name == 'schedule'", [restore, save], False),
            (
                ["push", "pull_request"],
                "",
                [restore, {**save, "if": DEFAULT_REF + " && github.event_name == 'pull_request'"}],
                False,
            ),
            (
                ["schedule", "workflow_dispatch"],
                "",
                [
                    {**restore, "if": "github.event_name == 'schedule'"},
                    {**save, "if": DEFAULT_REF + " && github.event_name == 'workflow_dispatch'"},
                ],
                False,
            ),
            ("schedule", "", [restore, save], True),
            ({"push": {"branches": ["main"], "tags": ["v*"]}}, "", [restore, save], True),
        ):
            with self.subTest(events=events, job_if=job_if, steps=steps):
                workflow = {"on": events, "jobs": {"check": {"if": job_if, "steps": steps}}}
                self.assertEqual(not unseeded_restores([("ci.yml", workflow)]), seeded)

    def test_restore_needs_the_same_store_and_execution_environment(self):
        def workflow(container: str, path: str, *, seed: bool) -> dict:
            steps = [{"id": "store", "uses": "actions/cache/restore@pin", "with": {"key": "pnpm", "path": path}}]
            if seed:
                steps.append(
                    {
                        "uses": "actions/cache/save@pin",
                        "with": {"key": "${{ steps.store.outputs.cache-primary-key }}", "path": path},
                    }
                )
            return {
                "on": "push",
                "jobs": {"check": {"runs-on": "ubuntu-latest", "container": container, "steps": steps}},
            }

        main = workflow("", "/home/runner/store", seed=True)
        for container, path, misses in (
            ("", "/home/runner/store", 0),
            ("playwright:v1", "/home/runner/store", 1),
            ("", "/__w/store", 1),
        ):
            with self.subTest(container=container, path=path):
                pr = workflow(container, path, seed=False)
                self.assertEqual(len(unseeded_restores([("main.yml", main), ("pr.yml", pr)])), misses)
