# shellcheck shell=bash
# shellcheck disable=SC2154 # check-render.sh sets repo, out, copier and set -e
# Needs no other area, so CI runs it in a job of its own. Runs from the repo root.

bash "$repo/scripts/test-render-inputs.sh"

# Each answer below must be refused, with the validator's own message. A refusal for
# another reason, or a render that goes through, fails the check. They run in parallel.
refuses() { bg refused "$@"; }
refused() {
  local needle=$1 log
  shift
  if log=$("${copier[@]}" --vcs-ref=HEAD --data project_name=refuse-me "$@" . "$out/refused-$BASHPID" 2>&1); then
    echo "rendered with $*: its validator is gone" >&2
    exit 1
  fi
  grep -qF -- "$needle" <<<"$log" || {
    echo "refused $* for another reason:" >&2
    echo "$log" >&2
    exit 1
  }
}
refuses 'each create the GitHub release' --data 'stacks=[python,rust]' --data python_kind=library --data publish_to_pypi=true --data publish_to_crates=true
refuses 'Give a YAML list of extra release asset directories' --data 'stacks=[python]' --data python_kind=library --data publish_to_pypi=true --data 'python_release_asset_dirs=export'
refuses 'Give each extra release asset directory as a plain relative path' --data 'stacks=[python]' --data python_kind=library --data publish_to_pypi=true --data 'python_release_asset_dirs=[export/../outside]'
refuses 'Extra release asset directories must be unique and outside dist/ and sbom/' --data 'stacks=[python]' --data python_kind=library --data publish_to_pypi=true --data 'python_release_asset_dirs=[dist/other]'
refuses 'An empty value' --data 'stacks=[python]' --data python_dir=
refuses 'An empty value' --data 'stacks=[ts]' --data ts_dir=
refuses 'An empty value' --data 'stacks=[rust]' --data rust_dir=
refuses 'An empty value' --data 'stacks=[go]' --data go_dir=
refuses 'Give a plain relative path' --data 'stacks=[ts]' --data ts_dir=apps//web
# Recipes, hooks and the version pins take these answers unquoted, as written.
refuses 'start each part of the path' --data 'stacks=[python]' --data 'python_dir=apps/my api'
refuses 'Leave out runs of separators' --data 'stacks=[python]' --data project_name=my..app
refuses 'directive takes it as written' --data 'stacks=[go]' --data go_version=go1.27
refuses 'as a number' --data 'stacks=[ts]' --data 'node_version=lts/*'
# The near misses of the four above still render. Removed after, so coverage.sh skips it.
near_miss() {
  "${copier[@]}" --quiet --vcs-ref=HEAD --data project_name=my.app --data 'stacks=[python,ts,go]' \
    --data python_dir=apps/my_api --data go_version=1.26 --data node_version=24 . "$out/near-miss"
  rm -rf "$out/near-miss"
}
bg near_miss
refuses 'Go keyword' --data 'stacks=[go]' --data project_name=type
refuses 'which is not a valid identifier' --data 'stacks=[go]' --data project_name=1abc
# These land in CITATION.cff, codemeta.json, the license and the CI matrix.
refuses 'Give an author name' --data author_name=' '
refuses 'without the https://orcid.org/ prefix' --data author_orcid=https://orcid.org/0000-0002-1825-0097
# shellcheck disable=SC2016 # the messages quote with backticks
{
  refuses 'as `3.14`: the template uses `type` statements' --data 'stacks=[python]' --data python_version=3.11
  refuses 'as `3.13`: the template uses `type` statements' --data 'stacks=[python]' --data python_min=3.11
}
refuses "can't be newer than python_version" --data 'stacks=[python]' --data python_version=3.13 --data python_min=3.14
# The oldest python_version a library takes still renders: python_min's default stops at it.
oldest_python() {
  "${copier[@]}" --quiet --vcs-ref=HEAD --data project_name=old-py --data 'stacks=[python]' \
    --data python_kind=library --data python_version=3.12 . "$out/oldest-python"
  grep -qx 'requires-python = ">=3.12"' "$out/oldest-python/pyproject.toml"
  rm -rf "$out/oldest-python"
}
bg oldest_python
refuses 'A module name is lower-case letters' --data 'stacks=[python]' --data customise=true --data module_name=Bad-Name
refuses 'Keep the description to one line' --data 'project_description=Says """hi"""'
refuses 'Keep the description to one line' --data 'project_description=Ends a comment */ early'
refuses 'Keep the description to one line' --data $'project_description=Two\nlines'
refuses 'Keep the description to one line' --data 'project_description=Has a \x escape'
refuses 'Rust keyword' --data 'stacks=[rust]' --data project_name=type
refuses 'Rust keyword' --data 'stacks=[rust]' --data project_name=gen
refuses 'built-in crate' --data 'stacks=[rust]' --data project_name=std
refuses 'no description' --data 'stacks=[rust]' --data publish_to_crates=true --data license=MIT
refuses 'only public repos' --data 'stacks=[rust]' --data rust_kind=binary --data public=false --data project_description=x --data license=MIT --data publish_to_crates=true
refuses 'no license' --data 'stacks=[rust]' --data publish_to_crates=true --data license=none --data project_description=Something
refuses 'Python keyword' --data 'stacks=[python]' --data project_name=lambda
# A digit-leading name makes no module name, and the question is hidden behind customise.
refuses 'to give one when the project name does not make one' --data 'stacks=[python]' --data project_name=1abc
# The name goes into the README and the web app's Markdown pages unescaped.
refuses 'the name is written into Markdown' --data 'stacks=[python]' --data 'project_name=my*app'
refuses 'the name is written into Markdown' --data 'stacks=[python]' --data 'project_name=my<app>'
refuses 'the name is written into Markdown' --data 'stacks=[python]' --data 'project_name=a _b_'
refuses 'the name is written into Markdown' --data 'stacks=[python]' --data 'project_name=my~app'
refuses 'at least one stack' --data 'stacks=[]'
refuses "Invalid choice for 'extras'" --data 'extras=[typo]'
refuses 'Codecov needs' --data 'stacks=[go]' --data 'extras=[codecov]'
refuses 'CodSpeed and profiling need' --data 'stacks=[ts]' --data 'extras=[codspeed]'
refuses 'CodSpeed and profiling need' --data 'stacks=[go]' --data 'extras=[profiling]'
refuses 'Platform tests need' --data 'stacks=[docker]' --data 'extras=[platforms]'
refuses 'Live tests need' --data 'stacks=[ts]' --data 'extras=[live]'
refuses "Invalid choice for 'extras'" --data 'extras=[python_windows]'
refuses 'need a library kind' --data python_kind=app --data 'extras=[property]'
refuses 'need a library kind' --data python_kind=app --data 'extras=[mutation]'
# A package directory can't be where the site goes.
# shellcheck disable=SC2016 # the messages quote with backticks
{
  refuses 'python_dir is `site`, where the static site goes' --data 'stacks=[python]' --data python_dir=site --data site=plain
  refuses 'ts_dir is `_site`, where the static site goes' --data 'stacks=[ts]' --data ts_dir=_site --data site=plain
  refuses 'go_dir is `site/api`, where the static site goes' --data 'stacks=[go]' --data go_dir=site/api --data site=astro
  refuses 'python_dir is `_site/pkg`, where the static site goes' --data 'stacks=[python]' --data python_dir=_site/pkg --data site=plain
}
refuses 'The flat layout' --data 'stacks=[python]' --data python_kind=data-pipeline --data python_layout=flat
# One repo has one GitHub Pages site.
refuses 'one GitHub Pages site' --data 'extras=[docs_site,cold_install]' --data 'stacks=[python]' --data site=plain
# docs-site/ and _docs/ belong to each docs build.
# shellcheck disable=SC2016 # the messages quote with backticks
{
  refuses 'ts_dir is `docs-site`, where the docs site goes' --data 'extras=[docs_site,cold_install]' --data 'stacks=[ts]' --data ts_dir=docs-site
  refuses 'rust_dir is `_docs`, where the docs site goes' --data 'extras=[docs_site,cold_install]' --data 'stacks=[rust]' --data rust_dir=_docs
  refuses 'go_dir is `docs-site/tool`, where the docs site goes' --data 'extras=[docs_site,cold_install]' --data 'stacks=[go]' --data go_dir=docs-site/tool --data docs_engine=starlight
  refuses 'python_dir is `_docs/pkg`, where the docs site goes' --data 'extras=[docs_site,cold_install]' --data 'stacks=[python]' --data python_dir=_docs/pkg --data docs_engine=starlight
  refuses 'python_dir is `docs-site`, where the docs site goes' --data 'extras=[docs_site,cold_install]' --data 'stacks=[python]' --data python_dir=docs-site
}
# A root web app's legal pages are in docs/, which the docs site would publish again.
refuses 'A web app at the repo root' --data 'extras=[docs_site,cold_install]' --data 'stacks=[ts]' --data ts_kind=web-app --data user_data=nothing

# A noreply address gets no mail, and these renders give it as a contact on a page.
refuses 'A GitHub noreply address' --data 'stacks=[ts]' --data ts_kind=web-app --data user_data=nothing \
  --data author_email=1+ada@users.noreply.github.com
refuses 'A GitHub noreply address' --data 'stacks=[go]' --data go_kind=binary \
  --data author_email=1+ada@users.noreply.github.com
refuses 'The flat layout' --data 'stacks=[python,docker]' \
  --data python_layout=flat
refuses 'edition 2024' --data 'stacks=[rust]' --data rust_version=1.84.0
# The legal pages are written from user_data, so it has no default to fall back on.
refuses 'Question "user_data" is required' --data 'stacks=[ts]' --data ts_kind=web-app
refuses "Invalid choice for 'user_data'" --data 'stacks=[ts]' --data ts_kind=web-app --data user_data=some
refuses 'starting with https://' --data 'stacks=[ts]' --data ts_kind=web-app \
  --data user_data=nothing --data site_url=http://example.org
# A web app may sit under a path on a custom domain. workers.dev serves a whole host, and
# so does the site's Worker, which is asked too. The Worker script answers /api/* at the root.
refuses 'Give a workers.dev address without a path' --data 'stacks=[ts]' --data ts_kind=web-app \
  --data user_data=nothing --data site_url=https://app.example-org.workers.dev/app
refuses 'no port, query or capitals' --data 'stacks=[ts]' --data ts_kind=web-app \
  --data user_data=nothing --data site_url=https://example.org/App
refuses 'no port, query or capitals' --data 'stacks=[python]' --data site=plain --data site_host=cloudflare \
  --data site_url=https://Example.org
refuses 'so no path' --data 'stacks=[python]' --data site=plain --data site_host=cloudflare \
  --data site_url=https://example.org/site
refuses 'answer worker=false' --data 'stacks=[ts]' --data ts_kind=web-app \
  --data user_data=nothing --data worker=true --data site_url=https://example.org/app
# A page is not a folder to serve the app from, and a query is not part of an address.
refuses 'not a page in it' --data 'stacks=[ts]' --data ts_kind=web-app \
  --data user_data=nothing --data site_url=https://example.org/app/index.html
refuses 'no port, query or capitals' --data 'stacks=[ts]' --data ts_kind=web-app \
  --data user_data=nothing --data 'site_url=https://example.org/app?x=1'
# An app that keeps personal data on a server needs its own contact address.
refuses 'needs its own contact address' --data 'stacks=[ts]' --data ts_kind=web-app \
  --data user_data=accounts --data author_email=Code@duinlab.nl
refuses 'Give a port' --data 'stacks=[python,docker]' --data python_kind=web-service --data app_port=0
refuses 'shipped as the python image' --data 'stacks=[python,docker]' --data python_kind=web-service \
  --data docker_image=false
bg_wait
