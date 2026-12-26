# shellcheck shell=bash
# shellcheck disable=SC2154 # check-render.sh sets out, repo, cases_entries and set -e
# Workflow and config linters over every cases render. check-render.sh audits the
# workflows of the renders other areas add. Scaffolds get zizmor and jactionlint as git
# hooks too.

renders=()
while IFS= read -r r; do
  [ -f "$r/.copier-answers.yml" ] && renders+=("$r")
done <<<"$cases_entries"
[ "${#renders[@]}" -ge 50 ] || {
  echo "audit: only ${#renders[@]} cases renders" >&2
  exit 1
}
# Online audits need a token. No other tool here gets it.
audit_workflows "${renders[@]}"
unset GH_TOKEN

# The same schemas the rendered hooks validate against. GitHub ignores an issue form that
# breaks its schema and shows a blank issue instead.
jsonschema=(uvx --from "check-jsonschema==${CHECK_JSONSCHEMA_VERSION:-$(ci_pin CHECK_JSONSCHEMA_VERSION)}" check-jsonschema)
citations=() forms=() configs=() renovate=()
for r in "${renders[@]}"; do
  # cases.sh replaces k's with a comment line, to see a re-render keep the project's own.
  [ ! -f "$r/CITATION.cff" ] || [ "$r" = k ] || citations+=("$r/CITATION.cff")
  for f in "$r"/.github/ISSUE_TEMPLATE/*.yml; do
    case $f in
    */config.yml) configs+=("$f") ;;
    *'*.yml') ;;
    *) forms+=("$f") ;;
    esac
  done
  [ ! -f "$r/renovate.json5" ] || renovate+=("$r")
done
# Floors, so a render change that drops the files is seen rather than checked over nothing.
# One test per line: set -e ignores a failure before the last && of a list.
[ "${#citations[@]}" -ge 30 ]
[ "${#forms[@]}" -ge 100 ]
[ "${#configs[@]}" -ge 50 ]
[ "${#renovate[@]}" -ge 6 ]
quiet "${jsonschema[@]}" --builtin-schema vendor.citation-file-format "${citations[@]}"
quiet "${jsonschema[@]}" --builtin-schema vendor.github-issue-forms "${forms[@]}"
quiet "${jsonschema[@]}" --builtin-schema vendor.github-issue-config "${configs[@]}"

# The renovate job checks only this repo's own config.
if command -v npx >/dev/null; then
  for r in "${renovate[@]}"; do
    (cd "$r" && npm_config_ignore_scripts=true quiet npx -y --package "renovate@${RENOVATEBOT_VERSION:-$(ci_pin RENOVATEBOT_VERSION)}" -- renovate-config-validator --strict) || {
      echo "audit: renovate-config-validator failed in the $r render" >&2
      exit 1
    }
  done
else
  missing renovate-config-validator
fi
