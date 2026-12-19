#!/usr/bin/env bash
# Whether pull request PR is still open and not a draft, as the step output "open" (true or
# false). A closed or draft pull request skips the preview with a notice.
# GH_TOKEN, REPO and PR come from the step.
set -euo pipefail

state=$(gh api "repos/$REPO/pulls/$PR" --jq '.state + " " + (.draft|tostring)')
if [ "$state" != "open false" ]; then
  echo "::notice::Preview skipped: pull request $PR is no longer open and ready ($state)."
  echo "open=false" >>"$GITHUB_OUTPUT"
else
  echo "open=true" >>"$GITHUB_OUTPUT"
fi
