# shellcheck shell=bash
# shellcheck disable=SC2030 # independent test subshells set their own environment
# shellcheck disable=SC2154,SC2164 # check-render.sh sets out, repo, copier and set -e
# Template updates: the copier-update workflow, ADRs and sample code across an update.
# Renders adr-check and sample-up, which the install-action sweep at the end covers.

# copier-update pushes with the update App's token when it is set up; GITHUB_TOKEN can't push workflow
# changes, so without it a workflow change becomes an issue, not a failed push.
# Both bots get the workflow: a (Dependabot, example-org) and own-renovate (Renovate, the author's
# own project) run the same harness, each from its own render's steps in $cuh and $cuh/own-renovate.
cu=a/.github/workflows/copier-update.yml
publisher=.github/scripts/publish-copier-update.sh
for r in a d own-renovate; do test -x "$r/$publisher"; done
cmp "a/$publisher" "own-renovate/$publisher"
uv run --no-project python "$repo/scripts/test_copier_push.py" "a/$publisher"
cuh=$out/copier-update
for r in a own-renovate; do
  sd=$cuh
  if [ "$r" = own-renovate ]; then sd=$cuh/own-renovate; fi
  mkdir -p "$sd"
  # Copier dependencies and the push token must run on separate workers.
  uv run --no-project --with pyyaml python - "$r/.github/workflows/copier-update.yml" "$sd/push.sh" <<'PYTEST'
import os, subprocess, sys, yaml
from pathlib import Path
jobs = yaml.safe_load(open(sys.argv[1]))["jobs"]
assert jobs["update"]["permissions"] == {"contents": "read"}
gate = jobs["update"]["steps"][0]
assert gate["name"] == "Require the default branch"
assert gate["env"]["DEFAULT_BRANCH"] == "${{ github.event.repository.default_branch }}"
for ref in ("refs/heads/main", "refs/heads/feature", "refs/tags/main", "refs/heads/Main"):
    result = subprocess.run(["bash", "-e", "-c", gate["run"]], env={"PATH": os.environ["PATH"], "GITHUB_REF": ref, "DEFAULT_BRANCH": "main"})
    assert (result.returncode == 0) == (ref == "refs/heads/main"), ref
assert "COPIER_UPDATE_PRIVATE_KEY" not in str(jobs["update"]) and "environment" not in jobs["update"]
# The App key is an environment secret; repo-settings limits that environment to main.
assert jobs["push"]["environment"] == "copier-update"
app = [s for s in jobs["push"]["steps"] if s.get("uses", "").startswith("actions/create-github-app-token@")]
assert len(app) == 1 and app[0]["if"] == "vars.COPIER_UPDATE_CLIENT_ID != ''", app
assert {k for k in app[0]["with"] if k.startswith("permission-")} == {"permission-contents", "permission-pull-requests", "permission-workflows"}
assert jobs["push"]["needs"] == "update"
for job in ("update", "push"):
    checkout = next(step for step in jobs[job]["steps"] if step.get("uses", "").startswith("actions/checkout@"))
    assert checkout["with"]["ref"] == "${{ github.sha }}"
# Dispatching a feature branch or a tag must never replace the fixed update PR.
assert jobs["push"]["if"] == "needs.update.outputs.latest != '' && github.ref == format('refs/heads/{0}', github.event.repository.default_branch)"
assert any(s.get("uses", "").startswith("actions/download-artifact@") for s in jobs["push"]["steps"])
assert not any("uvx" in s.get("run", "") for s in jobs["push"]["steps"])
publish = next(s for s in jobs["push"]["steps"] if s.get("name") == "Push the update and open the PR")
assert "git show HEAD^:.github/scripts/publish-copier-update.sh" in publish["run"]
Path(sys.argv[2]).write_text(publish["run"])
PYTEST
  awk -v d="$sd" '/^      - /{n++} n{print >(d "/step" n)}' "$r/.github/workflows/copier-update.yml"
  grep -l 'copier@' "$sd"/step* | has -q .
  (! grep -l 'copier@' "$sd"/step* | xargs grep -q COPIER_UPDATE_PRIVATE_KEY)
  # Test the two inline steps and the launch of the standalone publisher.
  for n in copier apply; do
    case $n in copier) name=Update ;; apply) name=Apply ;; esac
    f=$(grep -l "^      - name: $name" "$sd"/step*)
    awk '/^        run: \|-$/{f=1;next} f&&NF&&!/^          /{exit} f{sub(/^          /,"");print}' "$f" >"$sd/$n.sh"
  done
done
# shellcheck disable=SC2016 # literal workflow text, not shell expansions
grep -qF 'GH_TOKEN: ${{ steps.app.outputs.token || github.token }}' "$cu"
# The token never sits in a command line: git asks gh's credential helper for it.
(lacks -q 'x-access-token' "$cu" "a/$publisher")
grep -qx '      issues: write # to ask for a local update when it can.t push one, and close those replaced' "$cu"
# The run below stands in true or false for this expression.
grep -qF "HAS_TOKEN: \${{ steps.app.outputs.token != '' }}" "$cu"
# Run the step's script against a fake gh, a fake uvx that changes one file, a template
# repo with two tags and a bare repo standing in for GitHub. GIT_ALLOW_PROTOCOL=file makes
# a push that misses the rewrite fail instead of reaching github.com.
# The fake gh keeps only the --json fields a list asks for and applies --jq, as gh does,
# so a filter on a field the call does not request finds nothing. gh prints null as an empty line.
cat >"$cuh/gh" <<'FAKE'
#!/usr/bin/env bash
echo "$*" >>"$FAKE_LOG"
# The token that closes older issues, and lists them: the update App's cannot write issues.
case "$1 $2 $*" in "issue close "* | "issue list "*" --state open "*) echo "token $GH_TOKEN" >>"$FAKE_LOG" ;; esac
# As gh does for a repo with Issues turned off.
case "$1 $2" in "issue "*) if [ "${FAKE_HAS_ISSUES:-true}" != true ]; then echo "the repository has disabled issues" >&2 && exit 1; fi ;; esac
case "$1 $2" in
  "issue list")
    case " $* " in
      *" --state open "*)
        # Without the filter the closer would reach issues anyone opened.
        case " $* " in *" --app github-actions "*) ;; *) echo "fake gh: no --app github-actions" >&2 && exit 64 ;; esac
        if [ "${FAKE_LIST_FAILS:-}" = true ]; then exit 1; fi
        rows=${FAKE_OPEN_ISSUES:-[]}
        ;;
      *)
        if [ "${FAKE_ASKED_FAILS:-}" = true ]; then exit 1; fi
        rows=${FAKE_ISSUES:-[]}
        ;;
    esac
    ;;
  "pr list")
    case " $* " in
      *" --state closed "*) rows=${FAKE_CLOSED_PRS:-[]} ;;
      *) rows=${FAKE_OPEN_PRS:-[]} ;;
    esac
    ;;
  # The repo itself: only has_issues is read.
  "api repos/"*) [ "${FAKE_REPO_FAILS:-}" != true ] && printf '%s\n' "${FAKE_HAS_ISSUES:-true}" && exit 0 || exit 1 ;;
  # The authors of the branch's commits since the base, one per line.
  "api "*) printf '%s\n' "${FAKE_AUTHORS:-}" && exit 0 ;;
  *) exit 0 ;;
esac
fields='' filter=.
while [ $# -gt 0 ]; do
  case $1 in --json) fields=$2 ;; --jq) filter=$2 ;; esac
  shift
done
printf '%s\n' "$rows" | jq -c --arg f "$fields" 'map(with_entries(select(.key as $k | $f | split(",") | index($k))))' | jq -r "$filter" | sed "s/^null$//"
FAKE
cat >"$cuh/uvx" <<'FAKE'
#!/usr/bin/env bash
echo "uvx $*" >>"$FAKE_LOG"
mkdir -p "$(dirname "$FAKE_FILE")"
echo "${FAKE_TEXT:-# from the template}" >>"$FAKE_FILE"
if [ "${FAKE_LARGE_UPDATE:-}" = true ]; then
  for ((i = 0; i < 4096; i++)); do
    : >"sample-path-for-large-update-$i.txt"
  done
fi
FAKE
# A git whose -U0 diffs fail, for the marker guard.
mkdir -p "$cuh/git-fails"
printf '#!/usr/bin/env bash\ncase " $* " in *" -U0 "*) echo "fake git: -U0 diff failed" >&2 && exit 1 ;; esac\nexec %q "$@"\n' "$(command -v git)" >"$cuh/git-fails/git"
chmod +x "$cuh/gh" "$cuh/uvx" "$cuh/git-fails/git"
(
  # A subshell drops the ERR trap; set -E would fire it in every (! ...) below.
  trap 'echo "check-render: failed at ${BASH_SOURCE[0]}:$LINENO" >&2' ERR
  # shellcheck disable=SC2031 # a separate subshell sets its own
  export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1 GIT_ALLOW_PROTOCOL=file \
    GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.org GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.org
  git init -q -b main "$cuh/tpl"
  # The tags are a month old: a tag under a week old waits for a later run.
  GIT_COMMITTER_DATE=2020-01-01T00:00:00Z git -C "$cuh/tpl" commit -q --allow-empty -m one
  git -C "$cuh/tpl" tag v0.9.0
  git -C "$cuh/tpl" tag v0.10.0
  # Annotated tags, as releases are: their own date counts, not the commit's. In young the newest tag
  # is 6 days old and waits; in mixed v0.9.0 is 8 days old, so it is the newest that does not.
  for t in young mixed; do
    git init -q -b main "$cuh/tpl-$t"
    GIT_COMMITTER_DATE=2020-01-01T00:00:00Z git -C "$cuh/tpl-$t" commit -q --allow-empty -m one
  done
  GIT_COMMITTER_DATE="@$(($(date +%s) - 30 * 86400)) +0000" git -C "$cuh/tpl-young" tag -a -m t v0.9.0
  GIT_COMMITTER_DATE="@$(($(date +%s) - 6 * 86400)) +0000" git -C "$cuh/tpl-young" tag -a -m t v0.10.0
  GIT_COMMITTER_DATE="@$(($(date +%s) - 40 * 86400)) +0000" git -C "$cuh/tpl-mixed" tag -a -m t v0.8.0
  GIT_COMMITTER_DATE="@$(($(date +%s) - 8 * 86400)) +0000" git -C "$cuh/tpl-mixed" tag -a -m t v0.9.0
  GIT_COMMITTER_DATE="@$(($(date +%s) - 1 * 86400)) +0000" git -C "$cuh/tpl-mixed" tag -a -m t v0.10.0
  pin_a='      - uses: a/b@1111111111111111111111111111111111111111 # v1.2.4'
  pin_b='      - uses: a/b@2222222222222222222222222222222222222222 # v1.2.3'
  # name, HAS_TOKEN, the open PR and the issue the fake gh finds ("-": none), and the
  # file the update changes.
  while read -r name token pr issue file; do
    p=$cuh/$name
    # A name with a space, which CASES cannot hold.
    if [ "$name" = foreign-markers ]; then file='mark ed.md'; fi
    git init -q --bare "$p.git"
    # An open PR has its branch on the remote, on a history the update does not extend.
    if [ "$pr" != - ]; then git -C "$cuh/tpl" push -q "$p.git" HEAD:refs/heads/chore/copier-update; fi
    git init -q -b main "$p"
    src=$cuh/tpl
    commit=v0.9.0
    if [ "$name" = young ]; then src=$cuh/tpl-young; fi
    if [ "$name" = mixed ]; then
      src=$cuh/tpl-mixed
      commit=v0.8.0
    fi
    # org-young is a project of example-org on the author's template, so it waits like any other.
    if [ "$name" = own-young ] || [ "$name" = org-young ]; then src=gh:simonvanlierde/project-templates; fi
    if [ "$name" = own-young-https ]; then src=https://github.com/simonvanlierde/project-templates; fi
    # Another owner whose repo name merely contains simonvanlierde gets no exemption.
    if [ "$name" = lookalike ]; then src=gh:evil/simonvanlierde-templates; fi
    printf '_commit: %s\n_src_path: %s\n' "$commit" "$src" >"$p/.copier-answers.yml"
    # A layered template with its own answers file; this project's own is already current.
    if [ "$name" = layer ]; then
      cp "$p/.copier-answers.yml" "$p/.copier-answers.cml.yml"
      printf '_commit: v0.10.0\n_src_path: %s\n' "$cuh/tpl" >"$p/.copier-answers.yml"
    fi
    # Both answers files behind, and an update that leaves a conflict marker.
    if [ "$name" = both ]; then cp "$p/.copier-answers.yml" "$p/.copier-answers.cml.yml"; fi
    # The file the fake copier changes exists in the project, as it does in a real update.
    mkdir -p "$p/.github/scripts" "$p/$(dirname "${file:-.github/workflows/ci.yml}")"
    cp "$out/a/$publisher" "$p/$publisher"
    if [ "$name" != self-update ]; then echo 'project line' >"$p/${file:-.github/workflows/ci.yml}"; fi
    if [ "$name" = issue ]; then echo 'project issue notes' >"$p/issue.md"; fi
    # A module at the project root that shadows one the resolver imports.
    if [ "$name" = pyroot ]; then echo 'raise SystemExit("imported the project re.py")' >"$p/re.py"; fi
    # A binary the update leaves alone, holding Copier's opening marker line.
    if [ "$name" = unchanged-marker ]; then printf 'x\0\n<<<<<<< before updating\n' >"$p/fixture.bin"; fi
    # A text file the project's .gitattributes diffs as binary.
    case $name in nodiff-foreign) echo 'notes.md -diff' >"$p/.gitattributes" ;; nodiff-copier) echo 'notes.md binary' >"$p/.gitattributes" ;; esac
    git -C "$p" add -A
    git -C "$p" commit -q -m init
    # The privileged job starts from a clean checkout, not the generator's worktree.
    git clone -q "$p" "$p-clean"
    (
      cd "$p"
      # shellcheck disable=SC2030,SC2031 # each fake run sets its own environment
      export PATH="$cuh:$PATH" FAKE_LOG="$p.log" \
        FAKE_FILE="${file:-.github/workflows/ci.yml}" \
        GH_TOKEN=fake ISSUES_TOKEN=fake-issues HAS_TOKEN="$token" REPO=example-org/render-me BASE=main COPIER_VERSION="$copier_pin" \
        RUNNER_TEMP="$p-runner" GITHUB_STEP_SUMMARY="$p.summary" GITHUB_RUN_ATTEMPT=1
      if [ "$name" = issue-large ]; then export FAKE_LARGE_UPDATE=true; fi
      export GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0="url.$p.git.insteadOf" \
        GIT_CONFIG_VALUE_0="https://github.com/$REPO.git"
      # A simonvanlierde template, as gh: names it, is the young template here.
      if [ "$name" = own-young ] || [ "$name" = own-young-https ] || [ "$name" = org-young ]; then
        export GIT_CONFIG_COUNT=2 GIT_CONFIG_KEY_1="url.$cuh/tpl-young.insteadOf" \
          GIT_CONFIG_VALUE_1=https://github.com/simonvanlierde/project-templates
      fi
      if [ "$name" = lookalike ]; then
        export GIT_CONFIG_COUNT=2 GIT_CONFIG_KEY_1="url.$cuh/tpl-young.insteadOf" \
          GIT_CONFIG_VALUE_1=https://github.com/evil/simonvanlierde-templates
      fi
      FAKE_TEXT=''
      conflict() { printf '<<<<<<< before updating\n%s\n=======\n%s\n>>>>>>> after updating' "$1" "$2"; }
      # Hunks that differ only in pinned SHAs and their comments keep the project's pins, whichever
      # side is newer. A changed repo, a change outside the pin, or unequal hunks stay conflicts.
      case $name in
      both | edit-conflict | café | nodiff-copier) FAKE_TEXT=$(conflict 'project edit' 'template edit') ;;
      pin-project | pyroot) FAKE_TEXT=$(conflict "$pin_a" "$pin_b") ;;
      pin-template) FAKE_TEXT=$(conflict "$pin_b" "$pin_a") ;;
      crlf) FAKE_TEXT=$(conflict "$pin_a" "$pin_b" | sed 's/$/\r/') ;;
      frozen) FAKE_TEXT=$(conflict '    rev: 1111111111111111111111111111111111111111 # frozen: v1.1.0' '    rev: 2222222222222222222222222222222222222222 # frozen: v1.2.0') ;;
      repo-swap) FAKE_TEXT=$(conflict '      - uses: a/b@1111111111111111111111111111111111111111 # v1' '      - uses: evil/b@2222222222222222222222222222222222222222 # v2') ;;
      mixed-hunks) FAKE_TEXT="$(conflict "$pin_a" "$pin_b")"$'\nshared line\n'"$(conflict 'project edit' $'template edit\nsecond template line')" ;;
      # Markers with labels the resolver does not know.
      # The line above them reads as a diff header (`+++ x`) in the diff.
      foreign-markers | nodiff-foreign) FAKE_TEXT=$'++ x\n<<<<<<< before\nproject edit\n=======\ntemplate edit\n>>>>>>> after' ;;
      # A marker counts on its own, without a label, and before a CR.
      closing-marker-stop) FAKE_TEXT='>>>>>>> after' ;;
      bare-marker-stop) FAKE_TEXT='<<<<<<<' ;;
      crlf-marker-stop) FAKE_TEXT=$'<<<<<<<\r' ;;
      # Lines that only look like markers: eight characters, indented, or run on into text.
      near-markers) FAKE_TEXT=$'<<<<<<<< x\n>>>>>>>>\n <<<<<<< before\n>>>>>>>after' ;;
      esac
      # The branch's commits so far: the workflow's own, plus someone's in human.
      FAKE_AUTHORS='41898282+github-actions[bot]@users.noreply.github.com'
      if [ "$name" = human ]; then FAKE_AUTHORS+=$'\nada@example.org'; fi
      export FAKE_AUTHORS
      export FAKE_TEXT
      FAKE_OPEN_PRS='[]' FAKE_ISSUES='[]' FAKE_CLOSED_PRS='[]' FAKE_OPEN_ISSUES='[]'
      # Open issues: this workflow's for v0.9.0 and for this run's v0.10.0, and one that only looks like them.
      # shellcheck disable=SC2089 # JSON data, never evaluated as shell code.
      case $name in
      issue-older | push-older | no-issues | issue-no-issues | rerun | list-fails | repo-fails)
        FAKE_OPEN_ISSUES='[{"number":4,"title":"Update from template v0.9.0 by hand"},{"number":5,"title":"Update from template v0.10.0 by hand"},{"number":6,"title":"Update from template notes"}]'
        ;;
      esac
      if [ "$pr" != - ]; then FAKE_OPEN_PRS=$(printf '[{"number":%s,"isCrossRepository":false}]' "$pr"); fi
      if [ "$issue" != - ]; then FAKE_ISSUES=$(printf '[{"number":%s}]' "$issue"); fi
      # shellcheck disable=SC2089 # JSON data, never evaluated as shell code.
      case $name in
      declined*) FAKE_CLOSED_PRS='[{"title":"chore: update from template v0.10.0","mergedAt":null,"isCrossRepository":false}]' ;;
      older-declined) FAKE_CLOSED_PRS='[{"title":"chore: update from template v0.9.0","mergedAt":null,"isCrossRepository":false}]' ;;
      merged) FAKE_CLOSED_PRS='[{"title":"chore: update from template v0.10.0","mergedAt":"2026-11-11T12:00:00Z","isCrossRepository":false}]' ;;
      # A fork can open a PR from its own chore/copier-update branch: gh lists it by
      # branch name too, but closing it declines nothing, and it is never edited or closed.
      fork-declined) FAKE_CLOSED_PRS='[{"title":"chore: update from template v0.10.0","mergedAt":null,"isCrossRepository":true}]' ;;
      fork-open*) FAKE_OPEN_PRS='[{"number":9,"isCrossRepository":true}]' ;;
      esac
      # shellcheck disable=SC2090 # The fake gh prints this JSON verbatim.
      export FAKE_OPEN_PRS FAKE_ISSUES FAKE_CLOSED_PRS FAKE_OPEN_ISSUES
      case $name in
      no-issues | issue-no-issues) export FAKE_HAS_ISSUES=false ;;
      rerun) export GITHUB_RUN_ATTEMPT=2 ;;
      list-fails) export FAKE_LIST_FAILS=true ;;
      repo-fails) export FAKE_REPO_FAILS=true ;;
      asked-fails) export FAKE_ASKED_FAILS=true ;;
      esac
      : >"$p.gho"
      : >"$p.log"
      # The copier step gets neither token variable.
      # The own-* cases run own-renovate's steps: the author's projects, under Renovate.
      sd=$cuh
      case $name in own-*) sd=$cuh/own-renovate ;; esac
      guard_path=$PATH
      if [ "$name" = diff-fails ]; then guard_path=$cuh/git-fails:$PATH; fi
      env -u GH_TOKEN -u ISSUES_TOKEN -u HAS_TOKEN PATH="$guard_path" GITHUB_OUTPUT="$p.gho" bash --noprofile --norc -eo pipefail "$sd/copier.sh" >"$p.out" 2>&1 || {
        # The checks below read why it stopped.
        case $name in foreign-markers | *-marker-stop | diff-fails | nodiff-foreign) : >"$p.failed" && exit 0 ;; esac
        cat "$p.out" >&2
        exit 1
      }
      # shellcheck disable=SC2030 # each fake run reads its own outputs
      LATEST=$(sed -n 's/^latest=//p' "$p.gho") WORKFLOWS=$(sed -n 's/^workflows=//p' "$p.gho")
      CONFLICTS=$(sed -n 's/^conflicts=//p' "$p.gho")
      export LATEST WORKFLOWS CONFLICTS
      if [ -n "$LATEST" ]; then
        cd "$p-clean"
        bash --noprofile --norc -eo pipefail "$sd/apply.sh" >>"$p.out" 2>&1 || {
          cat "$p.out" >&2
          exit 1
        }
        bash --noprofile --norc -eo pipefail "$sd/push.sh" >>"$p.out" 2>&1 || {
          case $name in list-fails | repo-fails | issue-no-issues | asked-fails) : >"$p.failed" && exit 0 ;; esac
          cat "$p.out" >&2
          exit 1
        }
      fi
    )
  done <<'CASES'
issue false 7 -
issue-older false - -
push-older true - -
foreign-markers true - - README.md
closing-marker-stop true - - README.md
bare-marker-stop true - - README.md
crlf-marker-stop true - - README.md
near-markers true - - README.md
no-issues true - -
rerun true - -
list-fails true - -
repo-fails true - -
diff-fails true - - README.md
nodiff-foreign true - - notes.md
nodiff-copier true - - notes.md
issue-no-issues false - -
asked-fails false - -
issue-large false - -
asked false - 3
push true - -
edit true 7 -
plain false - - README.md
self-update true - - .github/scripts/publish-copier-update.sh
layer true - - README.md
both true - - README.md
pin-project true - - README.md
pin-template true - - README.md
crlf true - - README.md
frozen true - - README.md
repo-swap true - - README.md
mixed-hunks true - - README.md
pyroot true - - README.md
café true - - café.md
unchanged-marker true - - README.md
edit-conflict true 7 - README.md
human true 7 -
declined true - -
declined-no-token false - -
declined-plain false - - README.md
older-declined true - -
merged true - -
fork-declined true - -
fork-open true - -
fork-open-no-token false - -
young true - -
mixed true - -
own-young true - -
own-young-https true - -
org-young true - -
lookalike true - -
CASES
  cd "$cuh"
  # An update to the publisher itself is committed, while this run uses the checkout's copy.
  cmp "$out/a/$publisher" "self-update-runner/publish-copier-update.sh"
  git -C self-update.git show "chore/copier-update:$publisher" | has -qxF '# from the template'
  # Newest tag by version, not by name.
  grep -qx "uvx --exclude-newer 1 week copier@$copier_pin update --answers-file .copier-answers.yml --defaults --vcs-ref v0.10.0" issue.log
  # Each answers file updates on its own, and the PR names the layer that moved.
  grep -qx "uvx --exclude-newer 1 week copier@$copier_pin update --answers-file .copier-answers.cml.yml --defaults --vcs-ref v0.10.0" layer.log
  (lacks -q 'answers-file .copier-answers.yml' layer.log)
  grep -q '^pr create --head chore/copier-update --base main --title chore: update from template cml v0.10.0 ' layer.log
  git -C layer.git show chore/copier-update:README.md | has -qx '# from the template'
  # Two templates that both moved share one title, and a conflict marker is named in the body.
  grep -q '^pr create --head chore/copier-update --base main --title chore: update from template v0.10.0, cml v0.10.0 ' both.log
  # A conflict leaves the project's file as it was, with no marker, and the merge next to it in a .rej
  # file, one per layer, that the body names. The PR is a draft until someone resolves them.
  # shellcheck disable=SC2016 # the backticks are Markdown
  for rej in README.md.rej README.md.cml.rej; do
    grep -qxF -- "- \`\` $rej \`\`" both-runner/copier-update/body.md
    git -C both.git show "chore/copier-update:$rej" | has -qx '<<<<<<< before updating'
    git -C both.git show "chore/copier-update:$rej" | has -qx 'template edit'
  done
  grep -q 'did not merge' both-runner/copier-update/body.md
  # The second layer's scan skips the first layer's .rej file.
  (! git -C both.git cat-file -e chore/copier-update:README.md.rej.rej 2>/dev/null)
  git -C both.git show chore/copier-update:README.md >both.readme
  test "$(cat both.readme)" = 'project line'
  grep -q '^pr create .* --draft$' both.log
  (lacks -q -- '--draft\|^pr ready' push.log edit.log)
  # An open PR the update adds conflicts to goes back to draft.
  grep -qx 'pr ready 7 --undo' edit-conflict.log
  # Only files the update changed are resolved: an unchanged one keeps its marker line and gets no .rej.
  git -C unchanged-marker.git show chore/copier-update:fixture.bin >unchanged-marker.bin
  grep -aqx '<<<<<<< before updating' unchanged-marker.bin
  (! git -C unchanged-marker.git cat-file -e chore/copier-update:fixture.bin.rej 2>/dev/null)
  (lacks -q -- '--draft' unchanged-marker.log)
  # A non-ASCII name reaches the resolver unquoted.
  git -C café.git show 'chore/copier-update:café.md' | has -qx 'project line'
  git -C café.git show 'chore/copier-update:café.md.rej' | has -qx 'template edit'
  # Pins resolve with no .rej and no body note; CRLF lines keep their CR.
  for r in pin-project pin-template crlf frozen pyroot; do
    git -C "$r.git" show chore/copier-update:README.md >"$r.readme"
    (lacks -q '<<<<<<<' "$r.readme")
    (lacks -q 'did not merge' "$r-runner/copier-update/body.md")
    (lacks -q -- '--draft' "$r.log")
    (! git -C "$r.git" cat-file -e chore/copier-update:README.md.rej 2>/dev/null)
  done
  grep -qxF "$pin_b" pin-template.readme
  (lacks -q 1111111111 pin-template.readme)
  (lacks -q 2222222222 pin-project.readme crlf.readme frozen.readme pyroot.readme)
  grep -qxF "$pin_a" pin-project.readme
  grep -qxF "$pin_a"$'\r' crlf.readme
  grep -qxF '    rev: 1111111111111111111111111111111111111111 # frozen: v1.1.0' frozen.readme
  grep -qxF "$pin_a" pyroot.readme
  # A changed repo and a hunk with a real change stay conflicts. In mixed-hunks the .rej keeps only
  # the real one marked, its pin hunk already resolved.
  for r in repo-swap mixed-hunks; do
    git -C "$r.git" show chore/copier-update:README.md | has -qx 'project line'
    git -C "$r.git" show chore/copier-update:README.md.rej >"$r.rej"
  done
  grep -q 'evil/b@' repo-swap.rej
  grep -c '^<<<<<<< before updating$' mixed-hunks.rej | has -qx 1
  grep -qxF "$pin_a" mixed-hunks.rej
  grep -qx 'second template line' mixed-hunks.rej
  (lacks -q 'did not merge' layer-runner/copier-update/body.md)
  # A branch with someone else's commits is not force-pushed or edited.
  (lacks -q '^pr edit\|^pr create' human.log)
  grep -q 'someone other than this workflow' human.out
  grep -q 'someone other than this workflow' human.summary
  # No token and a workflow change: one issue, the older PR stays open, no push.
  # Only the issue this workflow opened counts: it runs with GITHUB_TOKEN there.
  grep -qxF 'issue list --state all --author app/github-actions --search "Update from template v0.10.0 by hand" in:title --json number --jq .[0].number' issue.log
  grep -c '^issue create --title Update from template v0.10.0 by hand ' issue.log | has -qx 1
  grep -qF -- "--body-file $cuh/issue-runner/copier-update-issue.md" issue.log
  # shellcheck disable=SC2016 # Markdown backticks
  grep -qF 'Run `copier update --answers-file <file> --vcs-ref <tag> --conflict rej`' issue-runner/copier-update-issue.md
  grep -qxF 'project issue notes' issue-clean/issue.md
  (lacks -q '^pr close' issue.log)
  grep -q 'Pull request #7 is still open for an older template version' issue.out
  (! git -C issue.git cat-file -e chore/copier-update:.github/workflows/ci.yml 2>/dev/null)
  # A large patch still takes the manual-update path if it touches a workflow.
  grep -qx 'workflows=true' issue-large.gho
  grep -q '^issue create ' issue-large.log
  (! git -C issue-large.git rev-parse --verify refs/heads/chore/copier-update 2>/dev/null)
  # A new issue, or the update PR, closes the open issues this workflow opened for older tags, and
  # only those, with GITHUB_TOKEN.
  grep -c '^issue create' issue-older.log | has -qx 1
  for r in issue-older push-older; do
    grep -qxF 'issue list --state open --app github-actions --search "Update from template" in:title --json number,title --jq .[] | select(.title | startswith("Update from template ") and endswith(" by hand")) | select(.title != env.KEEP) | .number' "$r.log"
    grep -qx 'issue close 4 --reason not planned --comment Replaced by the update to template v0.10.0.' "$r.log"
    (lacks -q '^issue close 6 ' "$r.log")
    grep -qx 'token fake-issues' "$r.log"
    (lacks -qx 'token fake' "$r.log")
  done
  (lacks -q '^issue close 5 ' issue-older.log)
  grep -qx 'issue close 5 --reason not planned --comment Replaced by the update to template v0.10.0.' push-older.log
  grep -q '^pr create --head chore/copier-update --base main ' push-older.log
  # With Issues turned off, or on a re-run, the PR still opens and no issue is listed or closed.
  for r in no-issues rerun; do
    grep -q '^pr create --head chore/copier-update --base main ' "$r.log"
    (lacks -q '^issue ' "$r.log")
    test ! -e "$r.failed"
  done
  # A failed listing fails the job after the PR, and closes nothing.
  test -e list-fails.failed
  grep -q '^pr create --head chore/copier-update --base main ' list-fails.log
  (lacks -q '^issue close' list-fails.log)
  # A failed has_issues read fails the job before it pushes anything.
  test -e repo-fails.failed
  (lacks -q '^auth setup-git\|^pr create\|^issue ' repo-fails.log)
  # A failed diff in the marker guard stops the update, not reads as no markers.
  test -e diff-fails.failed
  grep -qx 'fake git: -U0 diff failed' diff-fails.out
  (! git -C diff-fails.git rev-parse --verify refs/heads/chore/copier-update 2>/dev/null)
  # A marker the resolver does not know stops the update before it is committed or pushed.
  test -e foreign-markers.failed
  grep -qxF '::error::.copier-answers.yml: the update adds conflict markers to mark ed.md' foreign-markers.out
  (lacks -q '^pr \|^auth setup-git' foreign-markers.log)
  (! git -C foreign-markers.git rev-parse --verify refs/heads/chore/copier-update 2>/dev/null)
  # So does one in a file the project diffs as binary.
  test -e nodiff-foreign.failed
  grep -qxF '::error::.copier-answers.yml: the update adds conflict markers to notes.md' nodiff-foreign.out
  (! git -C nodiff-foreign.git rev-parse --verify refs/heads/chore/copier-update 2>/dev/null)
  # Copier's own markers in such a file go to its .rej file, as in any other.
  git -C nodiff-copier.git show chore/copier-update:notes.md | has -qx 'project line'
  git -C nodiff-copier.git show chore/copier-update:notes.md.rej | has -qx '<<<<<<< before updating'
  # The update also stops on half a marker pair, one with no label, and one before a CR.
  for r in closing-marker-stop bare-marker-stop crlf-marker-stop; do
    test -e "$r.failed"
    grep -qxF '::error::.copier-answers.yml: the update adds conflict markers to README.md' "$r.out"
    (! git -C "$r.git" rev-parse --verify refs/heads/chore/copier-update 2>/dev/null)
  done
  # Lines that only look like markers do not stop it.
  git -C near-markers.git show chore/copier-update:README.md | has -qxF '<<<<<<<< x'
  # With Issues turned off and no App, a workflow change fails the run with both remedies named,
  # in the log and the step summary: no issue, no push.
  test -e issue-no-issues.failed
  msg="Update from template v0.10.0 by hand: GITHUB_TOKEN can't push workflow changes and Issues are turned off, so this update can't be delivered. This is a repository setting, not a bug: turn on Issues, or set up the update App (https://simonvanlierde.com/project-templates/updates/#the-update-app)."
  grep -qxF "::error::$msg" issue-no-issues.out
  grep -qxF -- "- $msg" issue-no-issues.summary
  (lacks -q '^issue \|^pr create\|^pr edit\|^auth setup-git' issue-no-issues.log)
  # A failed listing of the issues already asked fails the job, and opens none.
  test -e asked-fails.failed
  (lacks -q '^issue create' asked-fails.log)
  # An issue that exists, open or closed, is not asked again.
  (lacks -q '^issue create' asked.log)
  # A token pushes the branch with the workflow change, over the open PR's, then opens or
  # updates the PR. So does no token with no workflow change.
  for r in push:.github/workflows/ci.yml edit:.github/workflows/ci.yml plain:README.md; do
    git -C "${r%%:*}.git" show "chore/copier-update:${r#*:}" >"${r%%:*}.updated"
    grep -qx '# from the template' "${r%%:*}.updated"
    grep -qx 'project line' "${r%%:*}.updated"
    (lacks -q '^issue create\|^issue close' "${r%%:*}.log")
  done
  grep -q '^pr create --head chore/copier-update --base main ' push.log
  # gh becomes git's credential helper before the push.
  for r in push edit plain; do grep -qx 'auth setup-git' "$r.log"; done
  grep -q '^pr create --head chore/copier-update --base main ' plain.log
  (lacks -q '^workflows=' plain.gho)
  grep -qF 'Select **Approve workflows to run**' plain-runner/copier-update/body.md
  grep -q '^pr edit 7 ' edit.log
  (lacks -q '^pr create' edit.log)
  # Declining a tag suppresses both pushes and manual-update issues for that tag.
  for r in declined declined-no-token declined-plain; do
    (lacks -q '^auth setup-git\|^pr create\|^pr edit\|^issue ' "$r.log")
    (! git -C "$r.git" rev-parse --verify refs/heads/chore/copier-update 2>/dev/null)
  done
  # A tag under a week old is not applied: no copier run, no push, no pull request, no issue.
  (lacks -q '^uvx\|^pr create\|^pr edit\|^issue \|^auth setup-git' young.log)
  grep -q 'under a week old' young.out
  grep -q 'under a week old' young.summary
  # A lookalike owner waits like any other: the exemption is for simonvanlierde/ itself.
  (lacks -q '^uvx\|^pr create\|^pr edit' lookalike.log)
  grep -q 'under a week old' lookalike.out
  # The newest tag that is a week old is the one it updates to, not none.
  grep -qx "uvx --exclude-newer 1 week copier@$copier_pin update --answers-file .copier-answers.yml --defaults --vcs-ref v0.9.0" mixed.log
  # In the author's own projects his template is not held back; in anyone else's it waits.
  for r in own-young own-young-https; do
    grep -q '^pr create --head chore/copier-update --base main ' "$r.log"
    (lacks -q 'under a week old' "$r.out")
  done
  (lacks -q '^uvx\|^pr create\|^pr edit' org-young.log)
  grep -q 'under a week old' org-young.out
  # A github.com source links the changelog at the new tag and the diff from the old one.
  # shellcheck disable=SC2016 # Markdown backticks
  grep -qxF -- '- This template: `v0.9.0` to `v0.10.0` ([changelog](https://github.com/simonvanlierde/project-templates/blob/v0.10.0/CHANGELOG.md), [diff](https://github.com/simonvanlierde/project-templates/compare/v0.9.0...v0.10.0))' own-young-runner/copier-update/body.md
  # shellcheck disable=SC2016 # Markdown backticks
  grep -qxF -- '- This template: `v0.9.0` to `v0.10.0`' push-runner/copier-update/body.md
  # The no-App issue links the App's setup in full.
  grep -qF 'https://simonvanlierde.com/project-templates/updates/#the-update-app' issue-runner/copier-update-issue.md
  # An older declined tag or a merged PR does not suppress a newer update.
  for r in older-declined merged fork-declined fork-open; do
    grep -q '^pr create --head chore/copier-update --base main ' "$r.log"
  done
  (lacks -q '^pr edit\|^pr close' fork-open.log)
  grep -q '^issue create' fork-open-no-token.log
  (lacks -q '^pr close' fork-open-no-token.log)
  # Patch data must never replace Git configuration, and artifact symlinks are refused.
  git clone -q "$cuh/tpl" "$cuh/reject-checkout"
  mkdir -p "$cuh/reject/copier-update"
  echo body >"$cuh/reject/copier-update/body.md"
  cat >"$cuh/reject/copier-update/update.patch" <<'PATCH'
diff --git a/.git/config b/.git/config
new file mode 100644
--- /dev/null
+++ b/.git/config
@@ -0,0 +1 @@
+unsafe config
PATCH
  (
    cd "$cuh/reject-checkout"
    # shellcheck disable=SC2031 # the rejection check sets its own environment
    export RUNNER_TEMP="$cuh/reject" LATEST=v0.10.0
    if bash --noprofile --norc -eo pipefail "$cuh/apply.sh" >"$cuh/rejected.log" 2>&1; then
      echo "accepted a patch to Git configuration" >&2
      exit 1
    fi
    grep -qF ".git/config:" "$cuh/rejected.log"
    mv "$RUNNER_TEMP/copier-update/update.patch" "$RUNNER_TEMP/config.patch"
    ln -s "$RUNNER_TEMP/config.patch" "$RUNNER_TEMP/copier-update/update.patch"
    if bash --noprofile --norc -eo pipefail "$cuh/apply.sh" >"$cuh/rejected.log" 2>&1; then
      echo "accepted a symlink artifact" >&2
      exit 1
    fi
    # The symlink fails before Git gets to parse its invalid patch.
    (lacks -qF '.git/config' "$cuh/rejected.log")
  )
)

# rumdl's MD012 rewrites Markdown with two blank lines in a row on its first commit.
for f in a/README.md c/README.md x/DEVELOPMENT.md y/DEVELOPMENT.md; do
  if ! awk '/^$/ { if (++n == 2) exit 1; next } { n = 0 }' "$out/$f"; then
    echo "check-render: $f has two blank lines in a row" >&2
    exit 1
  fi
done

# Rendering over a repo with docs/adr leaves ADRs intact, and usage docs guide migration:
adr_dir=$out/adr-check
mkdir -p "$adr_dir/docs/adr"
echo "# 1. Record" >"$adr_dir/docs/adr/0001-x.md"
"${copier[@]}" --vcs-ref=HEAD \
  --data project_name=adr-check --data 'stacks=[python]' \
  --data python_kind=library "$repo" "$adr_dir"
test -f "$adr_dir/docs/adr/0001-x.md"
test ! -e "$adr_dir/docs/decisions"
grep -q 'docs/adr' "$repo/docs/updates.md"

# Each sample in _skip_if_exists (the entries after its `# Samples:` comment) has an
# update-only _exclude entry with the same path, and no other _exclude entry reads the
# operation. copier.yml says why the list cannot live in one place.
uv run --no-project --with pyyaml python - "$repo/copier.yml" <<'PY'
import sys, yaml
text = open(sys.argv[1]).read()
conf = yaml.safe_load(text)
samples = []
for line in text[text.index("\n  # Samples:") + 1:].splitlines():
    if line.startswith("  #"):
        continue
    if not line.startswith("  - "):
        break
    samples += yaml.safe_load(line.strip())
assert samples and set(samples) <= set(conf["_skip_if_exists"]), samples
want = {"{% if _copier_operation == 'update' %}" + s + "{% endif %}" for s in samples}
have = {e for e in conf["_exclude"] if "_copier_operation" in e}
assert not want - have, f"samples not excluded on update: {sorted(want - have)}"
assert not have - want, f"update-only excludes outside the samples group: {sorted(have - want)}"
PY

# In a project that deleted any rendered file, copier 9.19.1 renders both lists before the
# answers load (copier.yml says more). Rendered with no answers, every entry must still match
# the path it names for a project at the root, or that update patches the project's own file.
uv run --no-project --with pyyaml --with jinja2 python - "$repo/copier.yml" <<'PY'
import fnmatch, sys, yaml
from jinja2 import Environment
conf = yaml.safe_load(open(sys.argv[1]))
env = Environment()
root = dict(python_dir=".", ts_dir=".", rust_dir=".", go_dir=".", python_layout="src",
            module_name="sample_me", slug="sample-me", compose_only=True)
for entry in conf["_skip_if_exists"] + conf["_exclude"]:
    t = env.from_string(entry)
    named, bare = t.render(_copier_operation="update", **root), t.render(_copier_operation="update")
    assert named == bare or fnmatch.fnmatchcase(named, bare), f"{entry!r}: {bare!r} without answers, {named!r} with them"
PY

# A sample the project deleted stays deleted on copier update; an owned file it deleted comes
# back. The update must cross a template commit that changes those files: from an unchanged
# template, copier keeps a project's own deletions even without the skip and exclude rules. A
# throwaway template repo holds the working tree, so uncommitted edits are tested too.
sample_tpl=$out/sample-tpl
sample_up=$out/sample-up
mkdir -p "$sample_tpl"
cp -R "$repo/copier.yml" "$repo/includes" "$repo/template" "$sample_tpl/"
# The renders below predate the Starlight 404 page, which the second commit adds.
starlight_404=("$sample_tpl"/template/*docs-site*/src/pages/404.astro)
mv "${starlight_404[0]}" "$out/starlight-404.astro"
# These throwaway repos have no remote, and a host commit hook can read such a repo as public: --no-verify.
git_t=(git -C "$sample_tpl")
"${git_t[@]}" init -q
"${git_t[@]}" add -A
"${git_t[@]}" commit -q --no-verify -m base
"${copier[@]}" --vcs-ref=HEAD \
  --data project_name=sample-me --data 'stacks=[python,ts]' --data python_kind=library \
  --data ts_dir=web --data ts_kind=web-app --data user_data=nothing --data worker=true \
  --data site=astro --data site_host=cloudflare --data decision_records=true --data 'extras=[docs_site]' \
  --data robots_txt=true --data docs_deploy=false \
  "$sample_tpl" "$sample_up" >/dev/null
# Every sample this render has: a missing one fails here, before the update can pass on it.
samples=(src/sample_me/__init__.py tests/test_add.py
  web/src/App.tsx web/src/App.test.tsx web/src/main.tsx web/src/app.css
  web/worker/index.ts web/worker/index.test.ts
  site/src/pages/index.astro site/src/pages/about.md site/worker/index.mjs site/worker/index.test.mjs)
owned=(docs/decisions/0001-start-from-project-templates.md docs/og-card.html docs/assets/docs-tokens.css)
(cd "$sample_up" && rm "${samples[@]}" "${owned[@]}")
sed -i.bak 's|^Sitemap: .*|Sitemap: https://example.org/docs/sitemap.xml|' "$sample_up/docs/robots.txt"
rm "$sample_up/docs/robots.txt.bak"
git -C "$sample_up" init -q
git -C "$sample_up" add -A
git -C "$sample_up" commit -q --no-verify -m "replace the samples"
# The Starlight docs' owned files come back the same way.
"${copier[@]}" --vcs-ref=HEAD --data project_name=sample-docs --data 'stacks=[rust]' --data 'extras=[docs_site]' \
  --data robots_txt=true --data docs_deploy=false "$sample_tpl" "$sample_up-docs" >/dev/null
owned_docs=(docs-site/astro.config.mjs docs-site/public/favicon.svg)
(cd "$sample_up-docs" && rm "${owned_docs[@]}")
sed -i.bak 's|^Sitemap: .*|Sitemap: https://example.org/docs/sitemap-index.xml|' "$sample_up-docs/docs-site/public/robots.txt"
rm "$sample_up-docs/docs-site/public/robots.txt.bak"
git -C "$sample_up-docs" init -q
git -C "$sample_up-docs" add -A
git -C "$sample_up-docs" commit -q --no-verify -m "delete the owned docs files"
# A Rust binary with its own main.rs keeps it, and the update says to drop the starter's dependencies.
"${copier[@]}" --vcs-ref=HEAD --data project_name=sample-bin --data 'stacks=[rust]' --data rust_kind=binary \
  "$sample_tpl" "$sample_up-bin" >/dev/null
echo 'fn main() {}' >"$sample_up-bin/src/main.rs"
git -C "$sample_up-bin" init -q
git -C "$sample_up-bin" add -A
git -C "$sample_up-bin" commit -q --no-verify -m "own main.rs"
find "$sample_tpl/template" -type f \( -name '*test_add.py*' -o -name '__init__.py.jinja' \
  -o -name '*App.tsx*' -o -name '*App.test.tsx*' -o -name '*main.tsx*' -o -name '*app.css*' \
  -o -path '*worker*/index.ts' -o -path '*worker*/index.test.ts' -o -path '*worker*/index.mjs' \
  -o -path '*worker*/index.test.mjs' -o -name 'index.astro.jinja' -o -name 'about.md' \
  -o -name '0001-start-from-project-templates.md.jinja' \) -exec sh -c 'echo "// changed upstream" >>"$1"' _ {} \;
mv "$out/starlight-404.astro" "${starlight_404[0]}"
"${git_t[@]}" add -A
"${git_t[@]}" commit -q --no-verify -m "change the samples, add the Starlight 404 page"
# shellcheck disable=SC2031 # COPIER_VERSION is set at file top
uvx --exclude-newer "1 week" "copier${COPIER_VERSION:+@$COPIER_VERSION}" update --defaults --vcs-ref=HEAD "$sample_up" >"$out/sample-up.log" 2>&1
grep -q 'Updating to template version' "$out/sample-up.log"
back=$(cd "$sample_up" && for f in "${samples[@]}"; do if [ -e "$f" ]; then echo "$f"; fi; done)
test -z "$back" || {
  echo "check-render: copier update brought back deleted samples: $back" >&2
  exit 1
}
for f in "${owned[@]}"; do test -f "$sample_up/$f"; done
# shellcheck disable=SC2031 # COPIER_VERSION is set at file top
uvx --exclude-newer "1 week" "copier${COPIER_VERSION:+@$COPIER_VERSION}" update --defaults --vcs-ref=HEAD "$sample_up-docs" >"$out/sample-up-docs.log" 2>&1
for f in "${owned_docs[@]}"; do test -f "$sample_up-docs/$f"; done
# A site made before the 404 page does not get it: its own astro.config.mjs keeps Starlight's
# 404 route, which the page would collide with.
test ! -e "$sample_up-docs/docs-site/src/pages/404.astro"
grep -qxF 'Sitemap: https://example.org/docs/sitemap.xml' "$sample_up/docs/robots.txt"
grep -qxF 'Sitemap: https://example.org/docs/sitemap-index.xml' "$sample_up-docs/docs-site/public/robots.txt"
# shellcheck disable=SC2031 # COPIER_VERSION is set at file top
uvx --exclude-newer "1 week" "copier${COPIER_VERSION:+@$COPIER_VERSION}" update --defaults --vcs-ref=HEAD "$sample_up-bin" >"$out/sample-up-bin.log" 2>&1
grep -qx 'fn main() {}' "$sample_up-bin/src/main.rs"
grep -qxF 'If src/main.rs is your own, remove serde_json and jsonschema from Cargo.toml unless it uses them.' "$out/sample-up-bin.log"

# One walk over the steps of every rendered workflow, with two checks:
# - install-action falls back to cargo-binstall for a tool past its manifest, which installs an
#   unchecked binary: every step says fallback: none, but cargo-codspeed, which the manifest does
#   not list.
# - every setup-uv step installs the uv that copier.yml pins: CI runs `uv audit`, a preview
#   command that can change in any release, and a step without a version takes the newest.
# The walk counts the steps of each kind it saw, so a changed `uses:` spelling cannot pass it by
# matching nothing, and each fixture below must fail it.
uv run --no-project --with pyyaml python - "$(pin uv_version)" <<'PYTEST'
import sys
import textwrap
from pathlib import Path

import yaml

pin = sys.argv[1]


def check(name, text):
    """Return the problems in one workflow and its counts of install-action and setup-uv steps."""
    problems, install, uv = [], 0, 0
    try:
        for job in yaml.safe_load(text)["jobs"].values():
            for step in job.get("steps") or []:
                uses, args = str(step.get("uses", "")).lower(), step.get("with") or {}
                if uses.startswith("taiki-e/install-action@"):
                    install += 1
                    # install-action reads `tool` as a whitespace- or comma-separated list.
                    tools = str(args.get("tool") or "").replace(",", " ").split()
                    codspeed = bool(tools) and all(t.startswith("cargo-codspeed@") for t in tools)
                    if args.get("fallback") != "none" and not codspeed:
                        problems.append(f"{name}: install-action without fallback: none")
                if uses.startswith("astral-sh/setup-uv@"):
                    uv += 1
                    if str(args.get("version")) != pin:
                        problems.append(f'{name}: setup-uv installs uv "{args.get("version")}", not {pin}')
    except (yaml.YAMLError, AttributeError, TypeError, KeyError) as e:
        return [f"{name}: not a workflow: {e}"], 0, 0
    return problems, install, uv


# Each job body must fail: a line-based reader skipped or misread these shapes.
fixtures = {
    "no version": "steps:\n- uses: astral-sh/setup-uv@v7",
    "version under env": "steps:\n- uses: astral-sh/setup-uv@v7\n  env:\n    version: PIN",
    "version in a sibling key": "steps:\n- uses: astral-sh/setup-uv@v7\noutputs:\n  version: PIN",
    "flow-style step": "steps:\n- {uses: astral-sh/setup-uv@v7, with: {version: 0.0.1}}",
    "flow steps list": "steps: [{uses: astral-sh/setup-uv@v7}]",
    "anchored steps": "steps: &s\n- uses: astral-sh/setup-uv@v7",
    "quoted key": 'steps:\n- "uses": astral-sh/setup-uv@v7\n  with:\n    version: 0.0.1',
    "mixed-case owner": "steps:\n- uses: Astral-sh/setup-uv@v7\n  with:\n    version: 0.0.1",
    "install-action, 4 spaces": "steps:\n- uses: taiki-e/install-action@v2\n  with:\n    tool: just",
    "install-action, fallback under env": (
        "steps:\n- uses: taiki-e/install-action@v2\n  with:\n    tool: just\n  env:\n    fallback: none"
    ),
    "install-action, codspeed beside another tool": (
        "steps:\n- uses: taiki-e/install-action@v2\n  with:\n    tool: just@1.40.0,cargo-codspeed@6.0.0"
    ),
    "install-action, codspeed then another tool, space-separated": (
        "steps:\n- uses: taiki-e/install-action@v2\n  with:\n    tool: cargo-codspeed@6.0.0 just"
    ),
    "not YAML": "steps: [",
    "step is a string": "steps:\n- astral-sh/setup-uv@v7",
}
for label, job in fixtures.items():
    found = check(label, "jobs:\n  a:\n" + textwrap.indent(job.replace("PIN", pin), "    "))[0]
    assert found and ("not a workflow" in found[0]) == (label in ("not YAML", "step is a string")), (label, found)

problems, install, uv = [], 0, 0
# Two trees under the renders hold files that are not workflows: coverage.sh's probe renders
# (coverage/out/, each file holds its line number) and the copier-update test projects
# (copier-update/, a one-line stub). Every other parse failure fails the sweep.
paths = (p for ext in ("yml", "yaml") for p in Path().glob(f"**/.github/workflows/*.{ext}"))
for path in sorted(p for p in paths if p.parts[0] not in ("coverage", "copier-update")):
    found, i, u = check(path, path.read_text())
    problems, install, uv = problems + found, install + i, uv + u
if not install:
    problems.append("no install-action step found")
if not uv:
    problems.append("no setup-uv step found")
sys.exit("\n".join(problems) or None)
PYTEST

# v0.14.0 optional answers survive the move to extras, including explicit false
# values at standard, the old `kind` answer survives its rename to python_kind, and
# the old openssf_badge answer becomes level.
# An untagged scratch history keeps updates local.
# shellcheck disable=SC2030,SC2031 # each test subshell sets its own environment
(
  while IFS= read -r git_var; do unset "$git_var"; done < <(git rev-parse --local-env-vars)
  export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
  extras_tpl=$out/extras-tpl
  mkdir -p "$extras_tpl"
  git -C "$repo" archive v0.14.0 copier.yml includes template | tar -x -C "$extras_tpl"
  git_extras=(git -C "$extras_tpl" -c core.hooksPath=/dev/null)
  "${git_extras[@]}" init -q
  "${git_extras[@]}" add copier.yml includes template
  "${git_extras[@]}" commit -qm old
  for selection in all some none; do
    flags=()
    for feature in codecov codspeed profiling cold_install python_windows docs_site; do
      enabled=false
      if [ "$selection" = all ] || { [ "$selection" = some ] && [ "$feature" = python_windows ]; }; then
        enabled=true
      fi
      flags+=(--data "$feature=$enabled")
    done
    if [ "$selection" = all ]; then flags+=(--data 'test_extras=[property,mutation]'); fi
    # The old `kind` answer becomes python_kind; research keeps its notebooks/.
    if [ "$selection" = some ]; then flags+=(--data kind=research); fi
    "${copier[@]}" --vcs-ref=HEAD --quiet --data project_name=extras-check \
      --data 'stacks=[python,ts,rust,go]' "${flags[@]}" "$extras_tpl" "$out/extras-$selection"
    git -C "$out/extras-$selection" -c core.hooksPath=/dev/null init -q
    git -C "$out/extras-$selection" add .
    git -C "$out/extras-$selection" -c core.hooksPath=/dev/null commit -qm old
  done
  # The old openssf_badge answer becomes level: silver keeps its governance documents.
  for badge in silver none; do
    "${copier[@]}" --vcs-ref=HEAD --quiet --data project_name=level-check \
      --data "openssf_badge=$badge" "$extras_tpl" "$out/level-$badge"
    if [ "$badge" = silver ]; then echo "Edited by the project." >>"$out/level-$badge/GOVERNANCE.md"; fi
    git -C "$out/level-$badge" -c core.hooksPath=/dev/null init -q
    git -C "$out/level-$badge" add .
    git -C "$out/level-$badge" -c core.hooksPath=/dev/null commit -qm old
  done
  # v0.14.0 asked python_windows only for a python stack: a public Rust CLI that never
  # answered it does not gain platforms on update.
  "${copier[@]}" --vcs-ref=HEAD --quiet --data project_name=rust-check --data 'stacks=[rust]' \
    --data rust_kind=binary --data openssf_badge=passing "$extras_tpl" "$out/extras-rust"
  git -C "$out/extras-rust" -c core.hooksPath=/dev/null init -q
  git -C "$out/extras-rust" add .
  git -C "$out/extras-rust" -c core.hooksPath=/dev/null commit -qm old
  cp "$repo/copier.yml" "$extras_tpl/copier.yml"
  cp -R "$repo/includes/." "$extras_tpl/includes/"
  cp -R "$repo/template/." "$extras_tpl/template/"
  "${git_extras[@]}" add copier.yml includes template
  "${git_extras[@]}" commit -qm extras
  # shellcheck disable=SC2329 # bg runs it.
  update_in() { cd "$1" && uvx --exclude-newer "1 week" "copier${COPIER_VERSION:+@$COPIER_VERSION}" update --vcs-ref=HEAD --defaults --quiet; }
  for selection in extras-all extras-some extras-none extras-rust level-silver level-none; do bg update_in "$out/$selection"; done
  bg_wait
  uv run --no-project --with pyyaml python - "$out" <<'PYTEST'
from pathlib import Path
import sys, yaml
root = Path(sys.argv[1])
old_features = {'codecov', 'codspeed', 'profiling', 'cold_install', 'python_windows', 'docs_site'}
# python_windows became platforms after v0.17.1.
features = old_features - {'python_windows'} | {'platforms'}
for selection, expected in [('all', features | {'property', 'mutation'}),
                            ('some', {'platforms'}), ('none', set())]:
    project = root / f'extras-{selection}'
    answers = yaml.safe_load((project / '.copier-answers.yml').read_text())
    assert set(answers['extras']) == expected, (selection, answers)
    assert not (old_features | features | {'test_extras'}) & answers.keys(), answers
    assert answers['python_kind'] == ('research' if selection == 'some' else 'library'), answers
    assert 'kind' not in answers, answers
    assert (project / 'notebooks').is_dir() == (selection == 'some'), selection
    for path, feature in [('codecov.yml', 'codecov'), ('zensical.toml', 'docs_site'),
                          ('.github/workflows/cold-install.yml', 'cold_install'),
                          ('.github/workflows/platforms.yml', 'platforms'),
                          ('.github/workflows/benchmarks.yml', 'codspeed'),
                          ('.github/workflows/property.yml', 'property'),
                          ('.github/workflows/mutation.yml', 'mutation')]:
        # cold-install.yml also needs a publish_to_* answer, which a v0.14.0 project lacks.
        assert (project / path).exists() == (feature in expected and feature != 'cold_install'), (selection, path)
    workflow = (project / '.github/workflows/python.yml').read_text()
    assert 'windows-latest' not in workflow, selection
    assert not list(project.rglob('*.rej')), selection
    # The kept zensical.toml does not list the new tokens file, so docs.css falls back to its values.
    if 'docs_site' in expected:
        assert (project / 'docs/assets/docs-tokens.css').is_file(), selection
        assert 'docs-tokens' not in (project / 'zensical.toml').read_text(), selection
        assert 'var(--docs-paper, #ffffff)' in (project / 'docs/assets/docs.css').read_text(), selection
    # publish_to_crates is new since v0.14.0: an update keeps the crate unpublishable.
    assert answers['publish_to_crates'] is False, answers
    assert 'publish = false' in (project / 'Cargo.toml').read_text(), selection
    assert not (project / '.github/workflows/rust-release.yml').exists(), selection
PYTEST
  grep -qx 'level: standard' "$out/extras-rust/.copier-answers.yml"
  (lacks -q platforms "$out/extras-rust/.copier-answers.yml")
  test ! -e "$out/extras-rust/.github/workflows/platforms.yml"
  # Older answers have none of the later optional questions. They still mark an
  # update, even when the update overrides a stored version.
  early_tpl=$out/extras-early-tpl
  early_rust=$out/extras-early-rust
  mkdir -p "$early_tpl"
  git -C "$repo" archive v0.12.0 copier.yml includes template | tar -x -C "$early_tpl"
  git_early=(git -C "$early_tpl" -c core.hooksPath=/dev/null)
  "${git_early[@]}" init -q
  "${git_early[@]}" add .
  "${git_early[@]}" commit -qm old
  "${copier[@]}" --vcs-ref=HEAD --quiet --data project_name=early-rust --data 'stacks=[rust]' \
    --data rust_kind=binary --data openssf_badge=passing "$early_tpl" "$early_rust"
  (lacks -E '^(cold_install|docs_site|decision_records|python_windows):' "$early_rust/.copier-answers.yml")
  git -C "$early_rust" -c core.hooksPath=/dev/null init -q
  git -C "$early_rust" add .
  git -C "$early_rust" -c core.hooksPath=/dev/null commit -qm old
  rm -rf "$early_tpl/includes" "$early_tpl/template"
  cp -R "$repo/copier.yml" "$repo/includes" "$repo/template" "$early_tpl/"
  "${git_early[@]}" add -A
  "${git_early[@]}" commit -qm extras
  (cd "$early_rust" && uvx --exclude-newer "1 week" "copier${COPIER_VERSION:+@$COPIER_VERSION}" update --vcs-ref=HEAD --defaults --quiet --data rust_version=1.96.0)
  grep -qx 'level: standard' "$early_rust/.copier-answers.yml"
  (lacks -q platforms "$early_rust/.copier-answers.yml")
  test ! -e "$early_rust/.github/workflows/platforms.yml"
  # A new project with the same explicit version still gets the new-project default.
  "${copier[@]}" --vcs-ref=HEAD --quiet --data project_name=fresh-rust --data 'stacks=[rust]' \
    --data rust_kind=binary --data rust_version=1.96.0 "$early_tpl" "$out/extras-fresh-rust"
  grep -qxF -- '- platforms' "$out/extras-fresh-rust/.copier-answers.yml"
  test -f "$out/extras-fresh-rust/.github/workflows/platforms.yml"
  grep -qx 'level: community' "$out/level-silver/.copier-answers.yml"
  grep -qx 'level: minimal' "$out/level-none/.copier-answers.yml"
  for f in GOVERNANCE.md docs/roadmap.md docs/assurance-case.md; do test -f "$out/level-silver/$f"; done
  grep -qx 'Edited by the project.' "$out/level-silver/GOVERNANCE.md"
  (lacks openssf_badge "$out/level-silver/.copier-answers.yml")
  # A later edit replaces the full selection rather than reviving legacy answers.
  git -C "$out/extras-all" add .
  git -C "$out/extras-all" -c core.hooksPath=/dev/null commit -qm migrated
  (
    cd "$out/extras-all"
    uvx --exclude-newer "1 week" "copier${COPIER_VERSION:+@$COPIER_VERSION}" update --vcs-ref=HEAD --defaults --quiet --data 'extras=[]'
  )
  grep -qx 'extras: \[\]' "$out/extras-all/.copier-answers.yml"
  test ! -e "$out/extras-all/.github/workflows/cold-install.yml"
  test ! -e "$out/extras-all/zensical.toml"
)

# Where rulesets fail for the plan, repo-settings also says the update App's key is readable
# from any branch, under either bot.
grep -qF 'cannot limit branches either' "$out/a/justfile"
grep -qF 'cannot limit branches either' "$out/d/justfile"

# A v0.17.1 extras list that names python_windows fails validation on update, so copier
# falls back to the extras default, which keeps the rest and maps python_windows to platforms.
# The per-push Windows job and its required check go with it.
# shellcheck disable=SC2030,SC2031 # each test subshell sets its own environment
(
  while IFS= read -r git_var; do unset "$git_var"; done < <(git rev-parse --local-env-vars)
  export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
  win_tpl=$out/windows-tpl
  p=$out/windows-update
  mkdir -p "$win_tpl"
  git -C "$repo" archive v0.17.1 copier.yml includes template | tar -x -C "$win_tpl"
  git_win=(git -C "$win_tpl" -c core.hooksPath=/dev/null)
  "${git_win[@]}" init -q
  "${git_win[@]}" add copier.yml includes template
  "${git_win[@]}" commit -qm old
  "${copier[@]}" --vcs-ref=HEAD --quiet --data project_name=windows-check --data 'stacks=[python]' \
    --data 'extras=[cold_install,python_windows]' "$win_tpl" "$p"
  grep -q 'python: tests (windows)' "$p/.github/rulesets/main-checks.json"
  git -C "$p" -c core.hooksPath=/dev/null init -q
  git -C "$p" add .
  git -C "$p" -c core.hooksPath=/dev/null commit -qm old
  rm -rf "$win_tpl/includes" "$win_tpl/template"
  cp "$repo/copier.yml" "$win_tpl/copier.yml"
  cp -R "$repo/includes" "$repo/template" "$win_tpl/"
  "${git_win[@]}" add -A copier.yml includes template
  "${git_win[@]}" commit -qm platforms
  (cd "$p" && uvx --exclude-newer "1 week" "copier${COPIER_VERSION:+@$COPIER_VERSION}" update --vcs-ref=HEAD --defaults --quiet)
  sed -n '/^extras:/,/^[a-z_]*:/p' "$p/.copier-answers.yml" | has -qx -- '- cold_install'
  sed -n '/^extras:/,/^[a-z_]*:/p' "$p/.copier-answers.yml" | has -qx -- '- platforms'
  (lacks -q python_windows "$p/.copier-answers.yml")
  test -f "$p/.github/workflows/platforms.yml"
  test ! -e "$p/.github/workflows/cold-install.yml"
  (lacks -q windows "$p/.github/workflows/python.yml" "$p/.github/rulesets/main-checks.json")
  test -z "$(find "$p" -name '*.rej')"
)

# A v0.15.0 docs site in a Rust or TypeScript repo stored no docs_engine. The new default would
# be Starlight; the update keeps it on Zensical and stores that answer.
# shellcheck disable=SC2030,SC2031 # each test subshell sets its own environment
(
  while IFS= read -r git_var; do unset "$git_var"; done < <(git rev-parse --local-env-vars)
  export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
  engine_tpl=$out/engine-tpl
  mkdir -p "$engine_tpl"
  git -C "$repo" archive v0.15.0 copier.yml includes template | tar -x -C "$engine_tpl"
  git_engine=(git -C "$engine_tpl" -c core.hooksPath=/dev/null)
  "${git_engine[@]}" init -q
  "${git_engine[@]}" add copier.yml includes template
  "${git_engine[@]}" commit -qm old
  for stack in rust ts; do
    p=$out/engine-$stack
    "${copier[@]}" --vcs-ref=HEAD --quiet --data project_name=engine-check \
      --data "stacks=[$stack]" --data 'extras=[docs_site]' "$engine_tpl" "$p"
    (lacks -q docs_engine "$p/.copier-answers.yml")
    git -C "$p" -c core.hooksPath=/dev/null init -q
    git -C "$p" add .
    git -C "$p" -c core.hooksPath=/dev/null commit -qm old
  done
  rm -rf "$engine_tpl/includes" "$engine_tpl/template"
  cp "$repo/copier.yml" "$engine_tpl/copier.yml"
  cp -R "$repo/includes" "$repo/template" "$engine_tpl/"
  "${git_engine[@]}" add -A copier.yml includes template
  "${git_engine[@]}" commit -qm engine
  for stack in rust ts; do
    p=$out/engine-$stack
    (cd "$p" && uvx --exclude-newer "1 week" "copier${COPIER_VERSION:+@$COPIER_VERSION}" update --vcs-ref=HEAD --defaults --quiet)
    grep -qx 'docs_engine: zensical' "$p/.copier-answers.yml"
    test -f "$p/zensical.toml"
    test -f "$p/docs/assets/docs.css"
    test -f "$p/docs-site/pyproject.toml"
    test ! -e "$p/docs-site/package.json"
  done
)

# The same, end to end: a project that deleted an unrelated rendered file keeps the compose
# file and Python tests it owns across an update that changes them; ctl deleted nothing. A
# TypeScript project that adds docs_site by update gets Starlight, as a copy would.
# shellcheck disable=SC2030,SC2031 # each test subshell sets its own environment
(
  while IFS= read -r git_var; do unset "$git_var"; done < <(git rev-parse --local-env-vars)
  export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
  skip_tpl=$out/skip-tpl
  mkdir -p "$skip_tpl"
  cp -R "$repo/copier.yml" "$repo/includes" "$repo/template" "$skip_tpl/"
  git_skip=(git -C "$skip_tpl" -c core.hooksPath=/dev/null)
  "${git_skip[@]}" init -q
  "${git_skip[@]}" add -A
  "${git_skip[@]}" commit -qm base
  for p in compose-ctl compose-del py-del ts-docs; do
    case $p in
    compose-*) flags=(--data 'stacks=[docker]') ;;
    py-*) flags=(--data 'stacks=[python]' --data python_kind=library --data 'extras=[codspeed]') ;;
    ts-*) flags=(--data 'stacks=[ts]') ;;
    esac
    "${copier[@]}" --vcs-ref=HEAD --quiet --data "project_name=$p" "${flags[@]}" "$skip_tpl" "$out/$p"
    case $p in
    compose-*)
      sed -i.bak -e 's/^  example:$/  mine:/' -e 's/nginx:[^ ]*/httpd:2.4/' "$out/$p/compose.yaml"
      rm "$out/$p/compose.yaml.bak"
      ;;
    py-*) for f in test_add test_benchmarks; do echo '# Edited by the project.' >>"$out/$p/tests/$f.py"; done ;;
    esac
    case $p in *-del) rm "$out/$p/.editorconfig" ;; esac
    git -C "$out/$p" -c core.hooksPath=/dev/null init -q
    git -C "$out/$p" add -A
    git -C "$out/$p" -c core.hooksPath=/dev/null commit -qm own
  done
  grep -qx '  mine:' "$out/compose-del/compose.yaml"
  sed -i.bak 's/      interval: 30s/      interval: 20s/' "$skip_tpl/template/{% if 'docker' in stacks %}compose.yaml{% endif %}.jinja"
  rm "$skip_tpl/template/{% if 'docker' in stacks %}compose.yaml{% endif %}.jinja.bak"
  find "$skip_tpl/template" -type f \( -name '*test_add.py*' -o -name '*test_benchmarks.py*' \) -exec sh -c 'echo "# changed upstream" >>"$1"' _ {} \;
  "${git_skip[@]}" commit -qam change
  for p in compose-ctl compose-del py-del ts-docs; do
    flags=(--conflict rej)
    if [ "$p" = ts-docs ]; then flags+=(--data 'extras=[docs_site]'); fi
    (cd "$out/$p" && uvx --exclude-newer "1 week" "copier${COPIER_VERSION:+@$COPIER_VERSION}" update --vcs-ref=HEAD --defaults --quiet "${flags[@]}")
    (! git -C "$out/$p" diff --quiet -- .copier-answers.yml)
    rej=$(find "$out/$p" -name '*.rej')
    test -z "$rej" || {
      echo "check-render: copier update patched files the project owns: $rej" >&2
      exit 1
    }
  done
  git -C "$out/compose-ctl" diff --quiet -- compose.yaml .env.example
  git -C "$out/compose-del" diff --quiet -- compose.yaml .env.example
  git -C "$out/py-del" diff --quiet -- tests/test_add.py tests/test_benchmarks.py
  grep -qx 'docs_engine: starlight' "$out/ts-docs/.copier-answers.yml"
  test -f "$out/ts-docs/docs-site/package.json"
  test ! -e "$out/ts-docs/docs-site/pyproject.toml"
)
