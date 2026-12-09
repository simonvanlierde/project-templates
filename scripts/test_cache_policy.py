# ruff: noqa: PT009 -- use the standard-library test runner within render checks
"""Regression cases for automatic and explicit GitHub Actions cache writers."""

import unittest

from scripts.cache_policy import DEFAULT_REF, audit


class CachePolicyTests(unittest.TestCase):
    def check(
        self,
        action: str,
        settings: dict | None = None,
        *,
        step_if: str = "",
        job_if: str = "",
        events: list[str] | None = None,
    ) -> bool:
        on = ["pull_request", "schedule", "workflow_dispatch"] if events is None else events
        step = {"uses": action + "@pin", "with": settings or {}, "if": step_if}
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
        self.assertFalse(self.check("astral-sh/setup-uv", {"save-cache": DEFAULT_REF + " && matrix.shard == '1/4'"}))

    def test_pnpm_store_is_distinct_from_the_verdict(self):
        for action in ("pnpm/setup", "pnpm/action-setup"):
            with self.subTest(action=action):
                self.assertFalse(self.check(action))
                self.assertTrue(self.check(action, {"cache": True}))
        self.assertTrue(self.check("pnpm/setup", {"cache": True, "save-cache": False}))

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
