# shellcheck shell=bash
# shellcheck disable=SC2154,SC2164 # check-render.sh sets out, repo, copier and set -e
# Commit rules and git hooks, run for real in copies of the renders.

# the pr-title workflow, in every render. The bots write titles that pass it.
grep -qx 'default_install_hook_types: \[pre-commit, commit-msg, pre-push\]' a/.pre-commit-config.yaml
grep -qx 'default_stages: \[pre-commit\]' a/.pre-commit-config.yaml
# The hooks that compile the project run before a push, so checks.yml's commit stage skips them.
for hook in cargo-clippy golangci-lint; do
  grep -A6 -x "      - id: $hook" a/.pre-commit-config.yaml | has -qx '        stages: \[pre-push\]'
done
# The web app's test runner compiles and runs the project, so it waits for the push too.
grep -A6 -x '      - id: vitest' d/.pre-commit-config.yaml | has -qx '        stages: \[pre-push\]'
for r in a b c d; do
  grep -qx 'style = "conventional"' "$r/committed.toml"
  grep -qx '      - id: committed' "$r/.pre-commit-config.yaml"
  grep -q 'uvx --exclude-newer "1 week" committed@[0-9.]* --config committed.toml --commit-file -' "$r/.github/workflows/pr-title.yml"
  committed=$(sed -n 's/.*uvx --exclude-newer "1 week" committed@\([0-9.]*\) .*/\1/p' "$r/.github/workflows/pr-title.yml")
  for msg in 'chore: update from template v1.0.0' 'chore(deps): bump x from 1 to 2' 'feat!: drop x' 'revert: feat: add x'; do
    printf '%s\n' "$msg" | quiet uvx -q "committed@$committed" --config "$r/committed.toml" --commit-file -
  done
  for msg in 'Add x' 'Revert "feat: add x"' 'feat: add x.'; do
    (! printf '%s\n' "$msg" | uvx -q "committed@$committed" --config "$r/committed.toml" --commit-file - >/dev/null 2>&1)
  done
done
# Every render keeps its secret scan, workflow audits, spelling and commit checks, and the
# sign-off hook wherever the dco workflow checks sign-offs. prek ignores a SKIP id with no
# hook, so every id checks.yml skips must be a hook too.
uv run --no-project --with pyyaml python - <<'PY'
import pathlib, yaml

renders = sorted(answers.parent for answers in pathlib.Path(".").glob("*/.copier-answers.yml"))
for render in renders:
    config = yaml.safe_load((render / ".pre-commit-config.yaml").read_text())
    ids = {hook["id"] for repo in config["repos"] for hook in repo["hooks"]}
    always = {"betterleaks", "zizmor", "jactionlint", "typos", "committed"}
    if (render / ".github/workflows/dco.yml").exists():
        always.add("dco-signoff")
    assert always <= ids, f"{render}: no {sorted(always - ids)} hook"
    checks = (render / ".github/workflows/checks.yml").read_text()
    skip = [line.split("SKIP:", 1)[1].strip() for line in checks.splitlines() if "SKIP:" in line]
    assert len(skip) == 1, f"{render}: {len(skip)} SKIP lines in checks.yml"
    assert set(skip[0].split(",")) <= ids, f"{render}: checks.yml skips {sorted(set(skip[0].split(',')) - ids)}, no hook"
assert len(renders) >= 50, len(renders)
PY
# Spelling and links: a fresh render passes both hooks, and fails them on a misspelt
# word and on a relative link to a missing file. prek needs a git repo, so each check
# runs in a copy. lychee runs offline in the hook; links.yml checks the web weekly.
prek=(uvx -q "prek${PREK_VERSION:+@$PREK_VERSION}" run --all-files)
# yamlfmt leaves a fresh render's workflows as they are, or the project's own first
# `prek run --all-files` fails: dp ends python.yml on a `run: |` that yamlfmt would turn
# into `|-`, and preview-retire.yml's matrix (d both entries, s a web app, x a site) is
# written the way yamlfmt spaces flow mappings.
# prek installs a hook's environment on first use. The first render of each loop runs
# alone, so the others, which run in parallel, find the environments installed.
prek_yaml() {
  rm -rf "$1-yaml"
  cp -R "$1" "$1-yaml"
  git -C "$1-yaml" init -q
  git -C "$1-yaml" add -A
  (cd "$1-yaml" && quiet "${prek[@]}" yamlfmt) || {
    echo "yamlfmt hook failed in the $1 render" >&2
    return 1
  }
  rm -rf "$1-yaml"
}
prek_yaml dp
for r in d s x; do bg prek_yaml "$r"; done
prek_hooks() {
  rm -rf "$1-hooks"
  cp -R "$1" "$1-hooks"
  git -C "$1-hooks" init -q
  git -C "$1-hooks" add -A
  # An update keeps a project's own _typos.toml, so the template's files pass typos with an
  # empty one: their words belong in .github/typos-template.toml, which an update replaces.
  mv "$1-hooks/_typos.toml" "$1-own-typos.toml"
  : >"$1-hooks/_typos.toml"
  (cd "$1-hooks" && quiet "${prek[@]}" typos) || {
    echo "typos failed in the $1 render without its own _typos.toml words" >&2
    return 1
  }
  mv "$1-own-typos.toml" "$1-hooks/_typos.toml"
  # The workflow linters too, which the audit area also runs over every render. zizmor runs
  # offline, as it does in a project with no GH_TOKEN.
  (cd "$1-hooks" && ZIZMOR_OFFLINE=true quiet "${prek[@]}" typos lychee jsonvet zizmor jactionlint) || {
    echo "typos, lychee, jsonvet, zizmor or jactionlint failed in the $1 render" >&2
    return 1
  }
  # b is private with no license, so it has no reuse hook.
  [ "$1" = b ] || (cd "$1-hooks" && quiet "${prek[@]}" reuse) || {
    echo "reuse failed in the $1 render" >&2
    return 1
  }
}
prek_hooks a
# m adds a render with the mutation patterns script; a, b, d and h have none.
for r in b d h m; do bg prek_hooks "$r"; done
bg_wait
# A fresh render passes every hook its checks.yml runs, or the project's first push fails the
# required git hooks check. SKIP comes from that checks.yml, so the two cannot drift.
# x and d have site and docs URLs in the README, t and cb other stacks, and b's name ends in "!".
prek_all() {
  local skip
  skip=$(sed -n 's/^ *SKIP: //p' "$1/.github/workflows/checks.yml")
  [ -n "$skip" ] || {
    echo "no SKIP in the $1 render's checks.yml" >&2
    return 1
  }
  rm -rf "$1-all"
  cp -R "$1" "$1-all"
  git -C "$1-all" init -q -b main
  git -C "$1-all" add -A
  (cd "$1-all" && quiet env SKIP="$skip" "${prek[@]}") || {
    echo "prek run --all-files with SKIP=$skip failed in the $1 render" >&2
    return 1
  }
  rm -rf "$1-all"
}
# The first commit the docs give, on a machine with no git defaults of its own: the repo
# is on main, and the commit passes the commit hooks, which refuse a subject not in the imperative.
first_commit='git commit -s -m "chore: add project scaffold"'
first_commit_check() {
  rm -rf x-first
  cp -R x x-first
  printf '[user]\n\tname = Ada Lovelace\n\temail = ada@example.com\n' >x-first.gitconfig
  (
    # A background job drops the ERR trap, so this one sets its own to name a failing line.
    trap 'echo "check-render: failed at ${BASH_SOURCE[0]}:$LINENO" >&2' ERR
    cd x-first
    export GIT_CONFIG_GLOBAL=$out/x-first.gitconfig GIT_CONFIG_NOSYSTEM=1
    quiet git init -b main
    quiet uv sync
    quiet uvx -q "prek${PREK_VERSION:+@$PREK_VERSION}" install
    git add -A
    quiet eval "$first_commit"
    test "$(git branch --show-current)" = main
    # The hooks ran: the commit-msg stage refuses this subject.
    (! git commit -q --allow-empty -s -m 'chore: initial commit' >/dev/null 2>&1)
  )
  rm -rf x-first x-first.gitconfig
}
prek_all x
# The commit runs every hook, so it starts once prek_all x has installed them. It is the
# longest check here: it runs on beside the checks below and is waited for with repo-review.
first_commit_check &
first_commit_pid=$!
# A failed check below exits before the wait: stop the job rather than leave it writing to OUT.
trap 'kill "$first_commit_pid" 2>/dev/null || true' EXIT
for r in d t cb b; do bg prek_all "$r"; done
bg_wait
for f in "$repo/README.md" "$repo/docs/choose.md" x/DEVELOPMENT.md x-copy.log; do
  grep -qF "$first_commit" "$f" || {
    echo "$f lacks the first commit command: $first_commit" >&2
    exit 1
  }
  grep -q 'the-update-app' "$f"
  grep -qF 'gh repo create --source . --push --' "$f"
done
for f in "$repo/README.md" "$repo/docs/choose.md" x/DEVELOPMENT.md; do grep -qF 'git init -b main' "$f"; done
# DEVELOPMENT.md sets up with the sync recipes the after-copy message names.
syncs=$(grep -oE 'just [a-z]+-sync' x-copy.log)
test -n "$syncs"
while read -r sync; do grep -q "^$sync" x/DEVELOPMENT.md; done <<<"$syncs"
# The after-copy message starts the release note on its own line.
grep -qx ' *Set the version first in every manifest' x-copy.log
# citesync passes on each fresh citable render: root (a), nested (c, d, m), one stack (h, r, t).
# In a, m, r and t, adding a release to CITATION.cff leaves codemeta.json stale, which fails
# the hook until the manual-stage writer fixes it. The writer re-indents codemeta.json, so a
# second pass of the hooks over the citation files must leave nothing to change. biome is
# skipped: it runs through pnpm, which CI's render job doesn't install.
write=(uvx -q "prek${PREK_VERSION:+@$PREK_VERSION}" run citesync-write --hook-stage manual --all-files)
cite_files=(env SKIP=biome uvx -q "prek${PREK_VERSION:+@$PREK_VERSION}" run --files CITATION.cff codemeta.json)
cite_check() {
  # A background job drops the ERR trap, so this one sets its own to name a failing line.
  trap 'echo "check-render: failed at ${BASH_SOURCE[0]}:$LINENO" >&2' ERR
  rm -rf "$1-cite"
  cp -R "$1" "$1-cite"
  git -C "$1-cite" init -q
  git -C "$1-cite" add -A
  (cd "$1-cite" && quiet "${prek[@]}" citesync)
  case $1 in c | d | h)
    rm -rf "$1-cite"
    return
    ;;
  esac
  printf 'version: "0.1.0"\ndate-released: 2026-10-29\ndoi: 10.5281/zenodo.1234\n' >>"$1-cite/CITATION.cff"
  sed -i.bak 's/^  "@type": "SoftwareSourceCode",$/&\n  "version": "0.0.9",/' "$1-cite/codemeta.json"
  rm "$1-cite/codemeta.json.bak"
  git -C "$1-cite" add -A
  (cd "$1-cite" && ! "${prek[@]}" citesync >"../$1-cite.err" 2>&1)
  grep -q "version-mismatch.*'0.0.9'" "$1-cite.err"
  (cd "$1-cite" && "${write[@]}" >/dev/null || true)
  (cd "$1-cite" && quiet "${prek[@]}" citesync)
  grep -q '"version": "0.1.0"' "$1-cite/codemeta.json"
  git -C "$1-cite" add -A
  (cd "$1-cite" && "${cite_files[@]}" >/dev/null || true)
  git -C "$1-cite" add -A
  (cd "$1-cite" && quiet "${cite_files[@]}")
  git -C "$1-cite" diff --quiet
  rm -rf "$1-cite" "$1-cite.err"
}
# Every Python render passes Scientific Python's repo-review, bar the checks its
# pyproject.toml ignores with a reason. Those depend on the answers: the bot, the
# license and a nested package each change the list.
repo_review() {
  rm -rf "rr-$1"
  cp -R "$1" "rr-$1"
  git -C "rr-$1" init -q
  git -C "rr-$1" add -A
  (cd "rr-$1" && quiet "${prek[@]}" sp-repo-review)
}
rr_runs=0
for cfg in */.pre-commit-config.yaml; do
  r=${cfg%%/*}
  case $r in *-hooks | *-first | rr-*) continue ;; esac
  grep -q 'id: sp-repo-review$' "$cfg" || continue
  bg repo_review "$r"
  rr_runs=$((rr_runs + 1))
done
# After the loop above, which would take these copies for renders.
for r in a c d h m r t; do bg cite_check "$r"; done
bg_wait
wait "$first_commit_pid"
trap - EXIT
[ "$rr_runs" -ge 10 ]
# The hook is Python-only, and a nested package points it at its own directory.
(lacks -q 'sp-repo-review' h/.pre-commit-config.yaml compose/.pre-commit-config.yaml)
grep -qxF '        args: [--show=err, --package-dir=api]' c/.pre-commit-config.yaml
(lacks -q 'package-dir' w/.pre-commit-config.yaml)
# The ignore list follows the answers: the bot, the license and the package path.
grep -q '^GH212 = ' w/pyproject.toml
(lacks -q '^GH200 = ' w/pyproject.toml)
grep -q '^GH200 = ' d/pipe/pyproject.toml
(lacks -q '^GH212 = ' d/pipe/pyproject.toml)
grep -q '^PY003 = "no license yet' b/svc/pyproject.toml
# A published nested package has its own LICENSE; an unpublished one cannot reach the root's.
(lacks -q '^PY003 = ' c/api/pyproject.toml)
grep -q '^PY003 = "LICENSE sits at the repo root' m/py/pyproject.toml
grep -q '^PY004 = ' c/api/pyproject.toml
(lacks -qE '^PY00[34] = ' w/pyproject.toml)
grep -qx 'strict = true' w/pyproject.toml
# The first-release checklist holds only the steps the answers need. w is an app, not
# citable: at level standard its checklist has only the badge, and no archive badge or save link.
fr=.github/first-release.md
grep -q 'Zenodo' "a/$fr"
grep -qF '.github/allowed_signers' "a/$fr"
grep -q 'archive.softwareheritage.org/save/' "a/$fr"
grep -q 'research-software-directory.org' "a/$fr"
(lacks -q 'PyPI' "a/$fr")
grep -q 'OpenSSF' "a/$fr"
(lacks -q 'OpenSSF' "c/$fr")
grep -q 'PyPI trusted publishing' "c/$fr"
grep -q 'passing first, then silver' "h/$fr"
grep -q 'OpenSSF' "m/$fr"
(lacks -q 'then silver' "m/$fr")
grep -q 'OpenSSF' "w/$fr"
(lacks -qE 'Zenodo|PyPI' "w/$fr")
test ! -e "b/$fr"
grep -qF -- "--body-file $fr" a/justfile
grep -qF -- "--body-file $fr" w/justfile
grep -qF '(https://archive.softwareheritage.org/browse/origin/?origin_url=https://github.com/example-org/render-me)' a/README.md
grep -q 'Archive it in Software Heritage' a/justfile
(lacks -q 'softwareheritage' w/README.md w/justfile b/README.md b/justfile)
# The web apps track the shots spec and ignore only the screenshots `just ts-shots` writes.
rm -rf s-git
cp -R s s-git
git -C s-git init -q
git -C s-git add -A
git -C s-git ls-files --error-unmatch tests/shots/shots.spec.ts >/dev/null
git -C s-git check-ignore -q shots/index-390-light.png
# A rumdl cache an older rumdl wrote has no ignore file of its own, and Biome formats its JSON.
git -C s-git check-ignore -q .rumdl_cache/0.3.1/entry.json
git -C d-hooks ls-files --error-unmatch web/tests/shots/shots.spec.ts >/dev/null
# Only the rendered .gitignore counts: a global excludes file would hide a missing rule.
git -C d-hooks config core.excludesFile /dev/null
git -C d-hooks check-ignore -q web/shots/index-390-light.png
git -C d-hooks check-ignore -q web/.dev.vars
git -C d-hooks check-ignore -q deploy.pem
git -C d-hooks check-ignore -q tls.key
git -C d-hooks check-ignore -q web/.npmrc
git -C d-hooks check-ignore -q web/.dev.vars.production
# Local env files stay out of git; the committed example does not.
git -C d-hooks check-ignore -q .env
git -C d-hooks check-ignore -q web/.env.production.local
# check-ignore exits 1 when no rule ignores the path and 128 on an error, so test for 1.
rc=0
git -C d-hooks check-ignore --no-index -q .env.example || rc=$?
test "$rc" = 1
# h's commit-msg hook takes a sign-off with an email, and refuses one without.
dco_hook=(uvx -q "prek${PREK_VERSION:+@$PREK_VERSION}" run --hook-stage commit-msg --commit-msg-filename msg dco-signoff)
printf 'feat: x\n\nSigned-off-by: Ada Lovelace <ada@example.com>\n' >h-hooks/msg
(cd h-hooks && quiet "${dco_hook[@]}")
printf 'feat: x\n\nSigned-off-by: Ada Lovelace\n' >h-hooks/msg
(cd h-hooks && ! "${dco_hook[@]}" >/dev/null 2>&1)
# A copier update that left a .rej file or conflict markers fails its pull request's hooks, CRLF
# markers too. Each hook passes or skips a file without its problem, so the failures are the hooks' own.
cu_hook=(uvx -q "prek${PREK_VERSION:+@$PREK_VERSION}" run)
printf 'x\n<<<<<<< before updating\ny\n=======\nz\n>>>>>>> after updating\n' >h-hooks/marked.md
# A .rej file holds markers: only the .rej hook reports it.
cp h-hooks/marked.md h-hooks/left.md.rej
printf 'x\r\n<<<<<<< before updating\r\ny\r\n=======\r\nz\r\n>>>>>>> after updating\r\n' >h-hooks/crlf.md
for t in copier-update-rej:left.md.rej copier-update-conflict:marked.md copier-update-conflict:crlf.md; do
  (cd h-hooks && ! "${cu_hook[@]}" "${t%%:*}" --files "${t#*:}" >../cu-hook.out 2>&1)
  grep -q "copier update left .*Failed" cu-hook.out
  grep -qF "${t#*:}" cu-hook.out
done
(cd h-hooks && quiet "${cu_hook[@]}" copier-update-rej --files marked.md)
(cd h-hooks && quiet "${cu_hook[@]}" copier-update-conflict --files left.md.rej .pre-commit-config.yaml)
rm cu-hook.out h-hooks/crlf.md
rm h-hooks/left.md.rej h-hooks/marked.md
# Every render's own workflows pin uv, pnpm and Node at the floors it asks for. The script
# lists files with git: a scratch git dir and index keep the renders as other areas expect them.
rm -rf pins.git
git init -q --bare pins.git
for r in */.copier-answers.yml; do
  r=$PWD/${r%/*}
  rm -f pins.git/index
  (cd "$r" && export GIT_DIR=$OLDPWD/pins.git GIT_WORK_TREE=. && quiet git add -A && sh .github/scripts/check-tool-pins.sh) || {
    echo "the ${r##*/} render's workflows pin a tool below its own floor" >&2
    exit 1
  }
done
rm -rf pins.git
# Workflows the project added fail the hook on each pin below a floor, by file and line, in
# every form a step's `with:` takes. A matrix value is not a pin, nor is a line marked allow.
# A tracked file missing from the work tree is skipped.
rm -rf x-pins
cp -R x x-pins
git -C x-pins init -q
git -C x-pins add -A
uv_floor=$(sed -n 's/^required-version = ">=\(.*\)"/\1/p' x/pyproject.toml)
node_floor=$(cat x/.node-version)
cat >x-pins/.github/workflows/own.yml <<'YML'
on: push
jobs:
  a:
    runs-on: ubuntu-latest
    steps:
      - uses: astral-sh/setup-uv@v1
        with:
          version: "0.0.1" # pinned
      - uses: "actions/setup-node@v4"
        with:
          node-version: 18
      - uses: actions/setup-node@v4
        with: { cache: pnpm, node-version: 18.x }
      - uses: actions/setup-node@v4
        with:
          node-version: 18.x
      - uses: actions/setup-node@v4
        with:
          node-version: 18 # check-tool-pins: allow
  b:
    runs-on: ubuntu-latest
    strategy:
      matrix:
        node-version: 20
    steps:
      - run: echo
YML
git -C x-pins add .github/workflows/own.yml
rm x-pins/.github/workflows/copier-update.yml
(cd x-pins && ! "${cu_hook[@]}" check-tool-pins --all-files >../pins-hook.out 2>&1)
grep -qF ".github/workflows/own.yml:8: pins uv 0.0.1, below the $uv_floor that pyproject.toml asks for. Raise it to $uv_floor or newer, lower the floor in pyproject.toml, or end the line with # check-tool-pins: allow to keep an older pin on purpose." pins-hook.out
for line in 11 13 16; do grep -qF ".github/workflows/own.yml:$line: pins node 18, below the $node_floor that .node-version asks for." pins-hook.out; done
test "$(grep -c ': pins ' pins-hook.out)" = 4
(lacks -q 'cannot open' pins-hook.out)
git -C x-pins rm -q -f .github/workflows/own.yml
(cd x-pins && quiet "${cu_hook[@]}" check-tool-pins --all-files)
rm -rf x-pins pins-hook.out
# Copier writes the template's commit id into the answers file, and a hex id can spell a
# word typos rejects, so typos skips that file.
printf '# definately\n' >>a-hooks/.copier-answers.yml
git -C a-hooks add .copier-answers.yml
(cd a-hooks && quiet "${prek[@]}" typos)
printf 'This is definately wrong.\n' >a-hooks/docs/typo.md
printf 'See [the guide](missing.md).\n' >a-hooks/docs/dead.md
git -C a-hooks add docs/typo.md docs/dead.md
(cd a-hooks && ! "${prek[@]}" typos >typos.log 2>&1)
# Report-only: typos names the word and leaves the file as written.
grep -q 'definately' a-hooks/typos.log
grep -qx 'This is definately wrong.' a-hooks/docs/typo.md
printf 'This is definitely wrong.\n' >a-hooks/docs/typo.md
git -C a-hooks add docs/typo.md
# NumPy spells the flag `writeable`; typos must not rewrite the API to `writable`.
printf 'a.flags.writeable = False\nb = a.flags["WRITEABLE"]\n' >a-hooks/docs/flags.py
cp a-hooks/docs/flags.py flags.py.orig
git -C a-hooks add docs/flags.py
(cd a-hooks && quiet "${prek[@]}" typos)
cmp a-hooks/docs/flags.py flags.py.orig
rm -f flags.py.orig
# typos knows English only, so it leaves translation catalogs alone: gettext .po files and
# whatever sits in a locales/ directory. The English typo above still fails.
mkdir -p a-hooks/po a-hooks/src/locales
printf 'msgid "Settings"\nmsgstr "Une ressource et une adresse"\n' >a-hooks/po/fr.po
printf '{"settings": "Un exemple de langage"}\n' >a-hooks/src/locales/fr.json
cp a-hooks/po/fr.po fr.po.orig
cp a-hooks/src/locales/fr.json fr.json.orig
git -C a-hooks add po/fr.po src/locales/fr.json
(cd a-hooks && quiet "${prek[@]}" typos)
cmp a-hooks/po/fr.po fr.po.orig
cmp a-hooks/src/locales/fr.json fr.json.orig
rm -f fr.po.orig fr.json.orig
(cd a-hooks && ! "${prek[@]}" lychee >lychee.log 2>&1)
grep -q 'docs/missing.md.*File not found' a-hooks/lychee.log
# A web app's root-relative links resolve in public/, where Vite serves them from, and
# links.yml reads the same lychee.toml. A missing asset still fails.
sed -i 's|</head>|<link rel="icon" href="/favicon.svg" /></head>|' d-hooks/web/index.html
touch d-hooks/web/public/favicon.svg
git -C d-hooks add web/index.html web/public/favicon.svg
(cd d-hooks && quiet "${prek[@]}" lychee)
git -C d-hooks rm -qf web/public/favicon.svg
(cd d-hooks && ! "${prek[@]}" lychee >lychee.log 2>&1)
grep -q 'web/public/favicon.svg.*File not found' d-hooks/lychee.log
# Jinja in an HTML template is no link: the hook and links.yml, private-repo exclude
# included, both skip it through lychee.toml. A dead relative link next to it still fails.
mkdir -p b-hooks/app/templates
printf '<a href="{{ url_for(%s) }}">a</a> <a href="{%% url %s %%}">b</a>\n' "'home'" "'home'" >b-hooks/app/templates/page.html
git -C b-hooks add app/templates/page.html
(cd b-hooks && quiet "${prek[@]}" lychee)
lychee_bin=$(sed -n 's/.*\[lychee-bin==\(.*\)\]/\1/p' b/.pre-commit-config.yaml)
# Encoded JSON in a real link is not Jinja: that link stays checked. --dump lists it without
# a request, and lychee always skips example.org.
echo '<a href="https://img.shields.io/badge/dynamic/json?query=%7B%22a%22%7D">d</a>' >b-hooks/badge.html
(cd b-hooks && uvx -q --from "lychee-bin==$lychee_bin" lychee --dump badge.html) | has -qF 'https://img.shields.io/badge/dynamic/json?query=%7B%22a%22%7D'
rm b-hooks/badge.html
links_exclude=$(sed -n "s/^ *--no-progress --exclude '\([^']*\)'\$/\1/p" b/.github/workflows/links.yml)
test -n "$links_exclude"
(cd b-hooks && quiet uvx -q --from "lychee-bin==$lychee_bin" lychee --offline --no-progress --exclude "$links_exclude" './**/*.md' './**/*.html')
echo '<a href="missing.html">c</a>' >>b-hooks/app/templates/page.html
git -C b-hooks add app/templates/page.html
(cd b-hooks && ! "${prek[@]}" lychee >lychee.log 2>&1)
grep -q 'app/templates/missing.html.*File not found' b-hooks/lychee.log
# yamlfmt ignores a nested pnpm-lock.yaml passed by prek
mkdir -p a-hooks/ui
cat >a-hooks/ui/pnpm-lock.yaml <<'LOCK'
lockfileVersion: '9.0'

settings:
  autoInstallPeers: true
  excludeLinksFromLockfile: false
LOCK
git -C a-hooks add ui/pnpm-lock.yaml
(cd a-hooks && quiet "${prek[@]}" yamlfmt)
git -C a-hooks diff --quiet ui/pnpm-lock.yaml
# Canonical licence bytes and image-format identifiers survive commit and push hooks.
# Include a final blank line: upstream licence texts need not end at one newline.
for r in a b h; do
  mkdir -p "$r-hooks/LICENSES"
  cp a/LICENSES/CC-BY-SA-4.0.txt "$r-hooks/LICENSES/CC-BY-SA-4.0.txt"
  printf '\n' >>"$r-hooks/LICENSES/CC-BY-SA-4.0.txt"
  cp "$r-hooks/LICENSES/CC-BY-SA-4.0.txt" license.orig
  printf 'definately \r\n\r\n' >"$r-hooks/LICENSES/verbatim.txt"
  cp "$r-hooks/LICENSES/verbatim.txt" verbatim.orig
  printf '# Save PNGs\n' >"$r-hooks/Snakefile"
  cp "$r-hooks/Snakefile" Snakefile.orig
  git -C "$r-hooks" add LICENSES/CC-BY-SA-4.0.txt LICENSES/verbatim.txt Snakefile
  for stage in pre-commit pre-push; do
    # default_stages keeps a hook that declares no stage of its own, such as
    # mixed-line-ending, off a push: there it passes and leaves the CR in place.
    hooks=(end-of-file-fixer trailing-whitespace typos)
    cr=$'\r'
    if [ "$stage" = pre-commit ]; then
      hooks+=(mixed-line-ending)
      cr=
    fi
    (cd "$r-hooks" && quiet "${prek[@]}" "${hooks[@]}" --hook-stage "$stage")
    cmp "$r-hooks/LICENSES/CC-BY-SA-4.0.txt" license.orig
    cmp "$r-hooks/LICENSES/verbatim.txt" verbatim.orig
    cmp "$r-hooks/Snakefile" Snakefile.orig
    printf '# definately \r\n# ordinary\n\n' >"$r-hooks/ordinary.py"
    git -C "$r-hooks" add ordinary.py
    for hook in "${hooks[@]}"; do
      (cd "$r-hooks" && ! "${prek[@]}" "$hook" --hook-stage "$stage" >"$hook.log" 2>&1)
      # typos reports the word and fails; the others fix the file.
      if [ "$hook" = typos ]; then want=definately; else want='files were modified by this hook'; fi
      grep -q "$want" "$r-hooks/$hook.log"
    done
    (cd "$r-hooks" && quiet "${prek[@]}" mixed-line-ending --hook-stage "$stage")
    printf '# definately%s\n# ordinary\n' "$cr" >ordinary.orig
    cmp "$r-hooks/ordinary.py" ordinary.orig
    # Its typo stays, so the next stage's full run starts without it.
    git -C "$r-hooks" rm -qf ordinary.py
  done
done
rm -f license.orig verbatim.orig Snakefile.orig ordinary.orig
# end-of-file-fixer leaves tests/fixtures/ untouched
mkdir -p a-hooks/tests/fixtures
printf 'fixture content' >a-hooks/tests/fixtures/fixture.txt
git -C a-hooks add tests/fixtures/fixture.txt
(cd a-hooks && quiet "${prek[@]}" end-of-file-fixer)
test "$(cat a-hooks/tests/fixtures/fixture.txt)" = 'fixture content'
rm -rf a-hooks b-hooks d-hooks h-hooks
for r in a b; do
  grep -qx '      - id: typos' "$r/.pre-commit-config.yaml"
  grep -qx '      - id: rumdl-check' "$r/.pre-commit-config.yaml"
  grep -qx '        entry: lychee --no-progress --offline' "$r/.pre-commit-config.yaml"
  grep -q 'lycheeverse/lychee-action@' "$r/.github/workflows/links.yml"
  grep -q 'cron:' "$r/.github/workflows/links.yml"
done
# A private repo's own pages need a sign-in, so its link check skips them.
(lacks -q -- '--exclude' a/.github/workflows/links.yml)
grep -qF -- "--exclude '^https://github\\.com/example-org/odd-name--co([/#?]|\$)'" b/.github/workflows/links.yml
test "$(grep -c 'commit-message: {prefix: chore, include: scope}' a/.github/dependabot.yml)" -eq 5
grep -q "extends: \['config:best-practices', ':semanticCommits'\]" d/renovate.json5
grep -q "ignorePresets: \[':pinDevDependencies', 'security:minimumReleaseAgeNpm'\]" d/renovate.json5
grep -qx 'playwright-report/' d/.gitignore
# Outside CI, reusing a server on the preview port would test whichever app holds it.
(lacks -q reuseExistingServer d/web/playwright.config.ts)
(lacks -q 'playwright-report' a/.gitignore)
(lacks -q 'e2e' a/.github/workflows/ts.yml)
(lacks -qx 'shots/' a/.gitignore)
grep -q 'applies-to: security-updates' a/.github/dependabot.yml
# Actions and hook revs share one multi-ecosystem PR, with the same group in Renovate.
grep -qx '  actions-and-hooks:' a/.github/dependabot.yml
test "$(grep -c 'multi-ecosystem-group: actions-and-hooks' a/.github/dependabot.yml)" = 2
grep -q "groupName: 'actions and hooks'" d/renovate.json5
# Lock refreshes carry transitive security fixes, and the week's wait would block them.
grep -A3 'lockFileMaintenance: {' d/renovate.json5 | has -q 'minimumReleaseAge: null'
# Minor and patch updates and the relock merge themselves, by Renovate, so the merge uses
# its app's bypass. Nothing else does: majors and the actions group stay manual.
grep -qx '  platformAutomerge: false,' d/renovate.json5
grep -qx "  prCreation: 'not-pending'," d/renovate.json5
grep -qx '  prNotPendingHours: 1,' d/renovate.json5
(lacks -qE '^ *internalChecksAsSuccess:' d/renovate.json5)
grep -A4 'lockFileMaintenance: {' d/renovate.json5 | has -qx '    automerge: true,'
grep -B3 'automerge: true' d/renovate.json5 | has -q "groupName: 'runtime'"
test "$(grep -c 'automerge: true' d/renovate.json5)" = 2
# Exemptions that `pnpm audit --fix` writes for fresh security fixes clean themselves up.
grep -qx 'minimumReleaseAgeExcludePrune: true' d/web/pnpm-workspace.yaml
# Only data-pipeline renders it.
test ! -e a/sources.toml
test ! -e a/ATTRIBUTION.md
# Only web-service renders the FastAPI modules; the others keep the stdlib stub.
test ! -e a/src/render_me/app.py
(lacks -q fastapi a/pyproject.toml)
(lacks -q uvicorn a/src/render_me/__main__.py)
# h: the unit test and the Example are two files, not one overwriting the other.
grep -q 'func TestAdd' h/add_test.go
grep -q 'func ExampleAdd' h/example_test.go

test -f i/main.go
grep -qx '/1tool' i/.gitignore
