# shellcheck shell=bash
# shellcheck disable=SC2154,SC2164 # check-render.sh sets out, repo, copier and set -e
# Checks every render parses and every workflow keeps its caches off pull requests.
# Runs from the repo root, after cases.sh.

OUT=$out uv run --no-project --with pyyaml --with json5 python - <<'PY'
import ast, collections, hashlib, itertools, json, json5, os, pathlib, subprocess, tempfile, tomllib, yaml

load = {".json": json.loads, ".json5": json5.loads, ".jsonc": json5.loads, ".toml": tomllib.loads,
        ".yml": yaml.safe_load, ".yaml": yaml.safe_load}
seen = 0
out = pathlib.Path(os.environ["OUT"])
# Every render, found by its answers file, so a new case gets every check below.
renders = sorted(answers.parent for answers in out.glob("*/.copier-answers.yml"))
for render in renders:
    for path in sorted(render.rglob("*")):
        # The site builds install packages and write pnpm's multi-document lockfile; neither is template output.
        if "node_modules" in path.parts or path.name == "pnpm-lock.yaml":
            continue
        # tsconfig is JSON with comments, as tsc and Biome read it.
        parse = json5.loads if path.name.startswith("tsconfig") else load.get(path.suffix)
        if parse and path.is_file():
            parse(path.read_text())
            seen += 1
print(f"parsed {seen} files")
# Catches a copier run that rendered nothing.
assert seen > 20, f"only {seen} structured files rendered"
# The title literal, in whichever quote style Jinja picked, evaluates back to the name.
app = next(out.glob("b/svc/src/*/app.py"))
title = next(k for k in ast.walk(ast.parse(app.read_text())) if isinstance(k, ast.keyword) and k.arg == "title")
assert ast.literal_eval(title.value) == 'Odd "Name" & Co!', ast.unparse(title.value)
# No schema covers codemeta.json, so check the CodeMeta context.
codemeta = json.loads((out / "a/codemeta.json").read_text())
assert codemeta["@context"] == "https://w3id.org/codemeta/4.0", codemeta
# A leading space in the author name must not leave the given name empty.
assert codemeta["author"][0]["givenName"] == "Ada", codemeta
assert "given-names: \"Ada\"" in (out / "a/CITATION.cff").read_text()
# The push job holds the write scopes and reads no cache on a tag. The scan restores
# Trivy's database from the Actions cache, so it stays in the build job. Trivy runs from
# its image pinned by digest, not through trivy-action, which installs Trivy by tag.
docker = yaml.safe_load((out / "c/.github/workflows/docker.yml").read_text())["jobs"]
trivy = "docker://aquasec/trivy:"
scans = [s for s in docker["build"]["steps"] if s.get("uses", "").startswith(trivy)]
assert len(scans) == 1 and "@sha256:" in scans[0]["uses"], docker["build"]
assert not any(trivy in s.get("uses", "") for s in docker["push"]["steps"]), docker["push"]
assert not any("trivy-action" in str(job) for job in docker.values())
args = scans[0]["with"]["args"].split()
assert args[:2] == ["image", "--cache-dir"] and args[2] == "/github/workspace/.cache/trivy", args
assert {"--ignore-unfixed", "HIGH,CRITICAL", "${{"} <= set(args) and args[-1] == "mono-me:ci", args
cached = [s["with"]["path"] for s in docker["build"]["steps"] if s.get("uses", "").startswith("actions/cache/")]
assert cached == ["${{ github.workspace }}/.cache/trivy/db"] * 2, cached
# PyPI finishes before GitHub becomes immutable; the write job executes no project code.
python_release = yaml.safe_load((out / "c/.github/workflows/python-release.yml").read_text())["jobs"]
release = python_release["release"]
assert python_release["publish"]["needs"] == ["build", "test"], python_release["publish"]
assert not any("uv sync" in s.get("run", "") for s in python_release["build"]["steps"]), python_release["build"]
assert any("uv sync --locked" in s.get("run", "") for s in python_release["test"]["steps"]), python_release["test"]
assert release["needs"] == ["build", "publish"], release
assert release["steps"][-1]["env"]["NOTES_SHA256"] == "${{ needs.build.outputs.notes }}", release
assert release["permissions"] == {"contents": "write"}, release
assert not any("checkout" in s.get("uses", "") for s in release["steps"]), release
publish_script = release["steps"][-1]["run"]
# Only this workflow, from this tag, signs what the release carries.
assert publish_script.count('--source-ref "$GITHUB_REF"') == 2, publish_script
notes_sha = hashlib.sha256(b"Release notes").hexdigest()
verify = ["verify"] * 4
# Every attestation is checked before the draft exists, so a failed check leaves nothing to delete.
# `view` asks whether an earlier run left a draft (VIEW=true), published the release (VIEW=false) or
# made none (nothing printed). A failed `view` is an error, not "no release". The bundle is checked
# offline, so a failed verify stops the job at once.
for fail, view, expected in [("", "", [*verify, "view", "create", "edit"]),
                             ("", "true", [*verify, "view", "delete", "create", "edit"]),
                             ("", "false", [*verify, "view"]),
                             ("view", "", [*verify, "view"]),
                             ("create", "", [*verify, "view", "create"]),
                             ("verify", "", ["verify"])]:
    with tempfile.TemporaryDirectory() as tmp:
        work = pathlib.Path(tmp)
        for directory in ("assets", "provenance", "sbom-attestation", "notes", "bin"):
            (work / directory).mkdir()
        for asset in ("package.whl", "package.tar.gz", "package.tar.gz.cdx.json"):
            (work / "assets" / asset).touch()
        (work / "provenance/bundle.json").write_text("{}")
        (work / "sbom-attestation/bundle.json").write_text("{}")
        (work / "notes/notes.md").write_text("Release notes")
        gh = work / "bin/gh"
        gh.write_text('#!/bin/sh\nprintf "%s\\n" "$2" >>"$(dirname "$0")/../calls"\n'
                      'test "$2" != "$FAIL" || exit 1\n'
                      'test "$2" != view || test -z "$VIEW" || echo "$VIEW"\n')
        gh.chmod(0o755)
        result = subprocess.run(["bash", "-c", publish_script], cwd=work,
                                env={"PATH": f"{work / 'bin'}:/usr/bin:/bin", "TAG": "v1.2.3", "GH_REPO": "o/r",
                                     "GITHUB_REF": "refs/tags/v1.2.3", "NOTES_SHA256": notes_sha,
                                     "FAIL": fail, "VIEW": view}, check=False)
        assert (result.returncode != 0) == bool(fail), result
        assert (work / "calls").read_text().splitlines() == expected
        # Every asset carries a bundle under its own name; the SBOM's rides on the sdist.
        for bundle in ("package.whl", "package.tar.gz", "package.tar.gz.cdx.json"):
            assert (work / f"assets/{bundle}.intoto.jsonl").is_file()
        assert (work / "assets/package.tar.gz.sbom.intoto.jsonl").is_file()
        # Notes that differ from what the build hashed stop the job before gh runs.
        if not fail and not view:
            (work / "calls").unlink()
            (work / "notes/notes.md").write_text("Swapped notes")
            result = subprocess.run(["bash", "-c", publish_script], cwd=work, capture_output=True, text=True,
                                    env={"PATH": f"{work / 'bin'}:/usr/bin:/bin", "TAG": "v1.2.3", "GH_REPO": "o/r",
                                         "GITHUB_REF": "refs/tags/v1.2.3", "NOTES_SHA256": notes_sha}, check=False)
            assert result.returncode and "release notes changed" in result.stdout, result
            assert not (work / "calls").exists()
# A re-run that finds the version on a registry goes on only when the registry holds this build's
# bytes, and publishes when it holds nothing. The fakes stand in for curl, npm and cargo.
def step(path, job, name):
    jobs = yaml.safe_load((out / path).read_text())["jobs"]
    return next(x["run"] for x in jobs[job]["steps"] if x.get("name") == name)
def run_step(script, work, env, fakes):
    (work / "bin").mkdir()
    for name, body in fakes.items():
        fake = work / "bin" / name
        fake.write_text("#!/bin/sh\n" + body)
        fake.chmod(0o755)
    base = {"PATH": f"{work / 'bin'}:/usr/bin:/bin:/usr/local/bin", "RUNNER_TEMP": str(work)}
    return subprocess.run(["bash", "-c", script], cwd=work, env={**base, **env}, check=False,
                          stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
# An empty components list is valid only when the locked runtime requirements and extras are empty.
sbom_export = next(s["run"] for s in python_release["build"]["steps"] if "cyclonedx1.5" in s.get("run", ""))
for with_extra in (False, True):
    with tempfile.TemporaryDirectory() as tmp:
        work = pathlib.Path(tmp)
        (work / "dist").mkdir()
        (work / "dist/pkg.tar.gz").touch()
        manifest = (
            '[project]\nname = "pkg"\nversion = "1.0.0"\nrequires-python = ">=3.12"\n'
            '[dependency-groups]\ndev = []\ndocs = ["docs-only"]\n'
            '[tool.uv]\ndefault-groups = ["dev", "docs"]\n'
            '[tool.uv.sources]\ndocs-only = { path = "docs-only" }\n'
        )
        dependencies = ["docs-only"]
        if with_extra:
            manifest += ('runtime-extra = { path = "runtime-extra" }\n'
                         '[project.optional-dependencies]\nextra = ["runtime-extra"]\n')
            dependencies.append("runtime-extra")
        (work / "pyproject.toml").write_text(manifest)
        for name in dependencies:
            (work / name).mkdir()
            (work / name / "pyproject.toml").write_text(
                f'[project]\nname = "{name}"\nversion = "1.0.0"\nrequires-python = ">=3.12"\n'
            )
        env = {**os.environ, "UV_OFFLINE": "1", "UV_PREVIEW_FEATURES": "sbom-export", "GITHUB_WORKSPACE": str(out / "c")}
        subprocess.run(["uv", "lock", "--quiet"], cwd=work, env=env, check=True)
        result = subprocess.run(["bash", "-c", sbom_export], cwd=work, env=env, capture_output=True)
        assert result.returncode == 0, result.stderr.decode()
        components = json.loads((work / "sbom/pkg.tar.gz.cdx.json").read_text())["components"]
        assert {component["name"] for component in components} == ({"runtime-extra"} if with_extra else set()), components
sbom = {"bomFormat": "CycloneDX", "specVersion": "1.5", "metadata": {"component": {"name": "pkg"}}}
for document, requirements, ok in [
    (json.dumps(sbom | {"components": [{"name": "library"}]}), "library==1", True),
    (json.dumps(sbom | {"components": []}), "", True),
    (json.dumps(sbom | {"components": []}), "extra-library==1", False),
    (json.dumps(sbom | {"components": []}), "!fail!", False),
    # Some exporters leave out an empty components array.
    (json.dumps(sbom), "", True),
    (json.dumps(sbom), "library==1", False),
    (json.dumps(sbom | {"specVersion": "1.6", "components": []}), "", False),
    (json.dumps(sbom | {"components": {"name": "library"}}), "", False),
    ("malformed JSON", "", False),
    ("missing", "", False),
]:
    with tempfile.TemporaryDirectory() as tmp:
        work = pathlib.Path(tmp)
        (work / "dist").mkdir()
        (work / "dist/pkg.tar.gz").touch()
        result = run_step(sbom_export, work, {"SBOM": document, "REQUIREMENTS": requirements,
                                              "GITHUB_WORKSPACE": str(out / "c")}, {
            "uv": '[ "$1 $2 $3 $4" = "export --locked --no-default-groups --all-extras" ] || exit 2\n'
                  'case " $* " in\n'
                  '  *" --format cyclonedx1.5 "*)\n'
                  '    [ "$SBOM" != missing ] || exit 0\n'
                  '    for output do :; done\n'
                  '    printf "%s\\n" "$SBOM" >"$output" ;;\n'
                  '  *" --no-emit-project "*)\n'
                  '    [ "$REQUIREMENTS" != "!fail!" ] || exit 1\n'
                  '    printf "%s" "$REQUIREMENTS" ;;\n'
                  '  *) exit 2 ;;\n'
                  'esac\n',
        })
        assert (result.returncode == 0) == ok, (document, requirements, result)
# The optional files travel from build to the attestation and reach the release with their bundles.
extra_workflow = "release-assets/.github/workflows/python-release.yml"
extra_jobs = yaml.safe_load((out / extra_workflow).read_text())["jobs"]
assert not any(s.get("with", {}).get("name", "").startswith("release-extra-")
               for job in python_release.values() for s in job["steps"]), python_release
for job, paths in (
    ("build", ["api/export/", "api/metadata/generated/"]),
    ("publish", ["export/", "metadata/generated/"]),
    ("release", ["${{ runner.temp }}/release-extra-1/", "${{ runner.temp }}/release-extra-2/"]),
):
    transfers = [s["with"] for s in extra_jobs[job]["steps"]
                 if s.get("with", {}).get("name", "").startswith("release-extra-")]
    assert [s["name"] for s in transfers] == ["release-extra-1", "release-extra-2"], transfers
    assert [s["path"] for s in transfers] == paths, transfers
attest = next(s["with"] for s in extra_jobs["publish"]["steps"] if s.get("id") == "attest")
assert attest["subject-path"].splitlines() == ["dist/*", "sbom/*", "export/*", "metadata/generated/*"], attest
collect = step(extra_workflow, "build", "collect extra release assets")
digest = next(s["run"] for s in extra_jobs["build"]["steps"] if s.get("id") == "digest")
check = step(extra_workflow, "publish", "refuse artifacts that changed after the build")
for fault in ("", "missing", "duplicate", "duplicate-case", "symlink", "bundle", "sbom-bundle",
              "long-name", "name-limit", "oversize", "too-many", "count-limit"):
    with tempfile.TemporaryDirectory() as tmp:
        work = pathlib.Path(tmp)
        pkg = work / "api"
        for directory in ("dist", "sbom"):
            (pkg / directory).mkdir(parents=True)
        (pkg / "dist/pkg.tar.gz").write_text("sdist")
        (pkg / "sbom/pkg.tar.gz.cdx.json").write_text("sbom")
        # The repo's optional hook must run at the configured Python working directory.
        scripts = work / ".github/scripts"
        scripts.mkdir(parents=True)
        (scripts / "build-release-assets.sh").write_text(
            "mkdir -p export metadata/generated\n"
            "printf maps >export/maps.tar.gz\n"
            "printf sums >metadata/generated/SHA256SUMS\n"
            + {"": "", "missing": "rm export/maps.tar.gz\nrmdir export\n",
               "duplicate": "cp export/maps.tar.gz metadata/generated/maps.tar.gz\n",
               "duplicate-case": "cp export/maps.tar.gz metadata/generated/MAPS.tar.gz\n",
               "symlink": "ln -s ../dist/pkg.tar.gz export/link\n",
               "bundle": "touch export/file.intoto.jsonl\n",
               "sbom-bundle": "touch export/PKG.tar.gz.sbom\n",
               "long-name": f"touch export/{'a' * 243}\n",
               "name-limit": f"touch export/{'a' * 242}\n",
               "oversize": "truncate -s 2147483648 export/maps.tar.gz\n",
               "too-many": 'for i in {1..496}; do touch "export/file-$i"; done\n',
               "count-limit": 'for i in {1..495}; do touch "export/file-$i"; done\n'}[fault]
        )
        env = {"PATH": "/usr/bin:/bin", "GITHUB_WORKSPACE": str(work), "GITHUB_OUTPUT": str(work / "output")}
        collected = subprocess.run(["bash", "-c", collect], cwd=pkg, env=env, capture_output=True, check=False)
        assert (collected.returncode == 0) == (fault in ("", "name-limit", "count-limit")), (fault, collected)
        if fault in ("duplicate-case", "sbom-bundle"):
            assert b"Duplicate release asset name" in collected.stdout, collected
        if fault == "long-name":
            assert b"242 bytes" in collected.stdout, collected
        if fault == "oversize":
            assert b"must be under 2 GiB" in collected.stdout, collected
        if fault == "too-many":
            assert b"at most 499 payload files" in collected.stdout, collected
        if fault:
            continue
        subprocess.run(["bash", "-c", digest], cwd=pkg, env=env, check=True)
        env["EXPECTED"] = (work / "output").read_text().strip().removeprefix("value=")
        subprocess.run(["bash", "-c", check], cwd=pkg, env=env, check=True)
        (pkg / "metadata/generated/SHA256SUMS").write_text("changed")
        assert subprocess.run(["bash", "-c", check], cwd=pkg, env=env, check=False).returncode != 0
        (pkg / "export/maps.tar.gz").unlink()
        assert subprocess.run(["bash", "-c", check], cwd=pkg, env=env, capture_output=True, check=False).returncode != 0
with tempfile.TemporaryDirectory() as tmp:
    work = pathlib.Path(tmp)
    for directory in ("assets", "provenance", "sbom-attestation", "notes", "release-extra-1", "release-extra-2"):
        (work / directory).mkdir()
    for asset in ("assets/pkg.tar.gz", "assets/pkg.tar.gz.cdx.json", "provenance/bundle.json",
                  "sbom-attestation/bundle.json", "notes/notes.md", "release-extra-1/maps.tar.gz",
                  "release-extra-2/SHA256SUMS"):
        (work / asset).touch()
    publish_extra = step(extra_workflow, "release", "publish the GitHub release")
    result = run_step(publish_extra, work, {"TAG": "v1.2.3", "GH_REPO": "o/r", "GITHUB_REF": "refs/tags/v1.2.3",
                                            "NOTES_SHA256": hashlib.sha256(b"").hexdigest()}, {
        "gh": 'case "$2" in verify) echo "$3" >>../verified ;; esac\n',
    })
    assert result.returncode == 0, result
    verified = (work / "verified").read_text().splitlines()
    assert collections.Counter(verified) == {"maps.tar.gz": 1, "SHA256SUMS": 1, "pkg.tar.gz": 2,
                                              "pkg.tar.gz.cdx.json": 1}, verified
    assert (work / "assets/maps.tar.gz.intoto.jsonl").is_file()
    assert (work / "assets/SHA256SUMS.intoto.jsonl").is_file()
# curl writes the body to the file after -o and prints the status (CODE) the way -w does.
curl = 'while [ $# -gt 0 ]; do [ "$1" = -o ] && out=$2; shift; done\nprintf %s "$BODY" >"$out"\nprintf %s "$CODE"\n'
pypi = step("c/.github/workflows/python-release.yml", "publish", "refuse a file PyPI has with other content")
wheel = b"wheel bytes"
sha = hashlib.sha256(wheel).hexdigest()
for code, body_sha, ok in [("404", "", True), ("200", sha, True), ("200", "0" * 64, False), ("503", "", False)]:
    with tempfile.TemporaryDirectory() as tmp:
        work = pathlib.Path(tmp)
        (work / "dist").mkdir()
        (work / "dist/pkg-1.0.0-py3-none-any.whl").write_bytes(wheel)
        body = json.dumps({"urls": [{"filename": "pkg-1.0.0-py3-none-any.whl", "digests": {"sha256": body_sha}}]})
        result = run_step(pypi, work, {"TAG": "v1.0.0", "CODE": code, "BODY": body}, {"curl": curl})
        assert (result.returncode == 0) == ok, (code, body_sha, result)
npm = step("c/.github/workflows/ts-release.yml", "publish", "publish to npm")
import base64
for remote, expected_calls, ok in [("", ["publish"], True), ("same", [], True), ("sha512-other", [], False)]:
    with tempfile.TemporaryDirectory() as tmp:
        work = pathlib.Path(tmp)
        pack = work / "pkg"
        (pack / "package").mkdir(parents=True)
        (pack / "package/package.json").write_text('{"name":"pkg","version":"1.0.0"}')
        subprocess.run(["tar", "-czf", str(work / "pkg-1.0.0.tgz"), "-C", str(pack), "package"], check=True)
        mine = "sha512-" + base64.b64encode(hashlib.sha512((work / "pkg-1.0.0.tgz").read_bytes()).digest()).decode()
        value = mine if remote == "same" else remote
        fake_npm = ('echo "$1" >>"$(dirname "$0")/../calls"\n'
                    'if [ "$1" = view ]; then test -n "$REMOTE" && echo "$REMOTE" || exit 1; fi\n')
        result = run_step(npm, work, {"REMOTE": value}, {"npm": fake_npm})
        calls = [c for c in (work / "calls").read_text().splitlines() if c != "view"] if (work / "calls").exists() else []
        assert (result.returncode == 0) == ok and calls == expected_calls, (remote, calls, result)
crate_bytes = b"crate bytes"
crate_sha = hashlib.sha256(crate_bytes).hexdigest()
# A public-configured crate still takes the legacy publishing path if its GitHub repo is private at the tag.
for render, manifest in (("cb", "Cargo.toml"), ("cl", "crates/lib/Cargo.toml")):
    crates = step(f"{render}/.github/workflows/rust-release.yml", "publish", "publish to crates.io")
    name = tomllib.loads((out / render / manifest).read_text())["package"]["name"]
    for code, remote_sha, expected_calls, ok in [("404", "", ["publish"], True), ("200", crate_sha, [], True),
                                                  ("200", "0" * 64, [], False), ("500", "", [], False)]:
        with tempfile.TemporaryDirectory() as tmp:
            work = pathlib.Path(tmp)
            body = json.dumps({"version": {"checksum": remote_sha}})
            fake_cargo = ('echo "$1" >>"$(dirname "$0")/../calls"\n'
                          f'if [ "$1" = package ]; then mkdir -p "$RUNNER_TEMP/target/package"; printf %s "$CRATE" >"$RUNNER_TEMP/target/package/{name}-1.0.0.crate"; fi\n')
            result = run_step(crates, work, {"GITHUB_REF_NAME": "v1.0.0", "CODE": code, "BODY": body,
                                             "CRATE": crate_bytes.decode(), "ATTACH_ASSETS": "false"}, {"curl": curl, "cargo": fake_cargo})
            calls = [c for c in (work / "calls").read_text().splitlines() if c != "package"] if (work / "calls").exists() else []
            assert (result.returncode == 0) == ok and calls == expected_calls, (code, remote_sha, calls, result)
# A library compares crates.io's checksum with the attested .crate, after a first publish too.
crates = step("cl/.github/workflows/rust-release.yml", "publish", "publish to crates.io")
for code, remote_sha, sums, expected_calls, ok in [
    ("404", crate_sha, crate_sha, ["publish"], True), ("404", "0" * 64, crate_sha, ["publish"], False),
    ("200", crate_sha, crate_sha, [], True), ("200", "0" * 64, crate_sha, [], False),
    ("200", crate_sha, None, [], False), ("500", "", crate_sha, [], False)]:
    with tempfile.TemporaryDirectory() as tmp:
        work = pathlib.Path(tmp)
        if sums:
            (work / "SHA256SUMS").write_text(f"{sums}  crates-lib-1.0.0.crate\n{'1' * 64}  crates-lib-1.0.0.cdx.json\n")
        body = json.dumps({"version": {"checksum": remote_sha}})
        result = run_step(crates, work, {"GITHUB_REF_NAME": "v1.0.0", "CODE": code, "BODY": body, "ATTACH_ASSETS": "true"},
                          {"curl": curl, "cargo": 'echo "$1" >>"$(dirname "$0")/../calls"\n'})
        calls = (work / "calls").read_text().splitlines() if (work / "calls").exists() else []
        assert (result.returncode == 0) == ok and calls == expected_calls, (code, remote_sha, sums, calls, result)
# Nothing is published before the tag is verified: in every workflow that runs the gate, it
# runs right after checkout in one job, and every job that publishes or holds a write scope
# for a release is that job or waits for it.
def waits_for(jobs, job, gate):
    todo, seen = [job], set()
    while todo:
        name = todo.pop()
        if name not in seen:
            seen.add(name)
            need = jobs[name].get("needs", [])
            todo += [need] if isinstance(need, str) else need
    return gate in seen
def publishes(doc, job):
    perms = job.get("permissions", doc.get("permissions", {}))
    if perms == "write-all" or (isinstance(perms, dict) and "write" in (perms.get("id-token"), perms.get("contents"))):
        return True
    return any(any(cmd in step.get("run", "") for cmd in ("uv publish", "cargo publish", "npm publish", "gh release"))
               or (step.get("uses", "").startswith("docker/build-push-action") and step.get("with", {}).get("push") is True)
               for step in job.get("steps", []))
# Every render's workflows, parsed once for the checks below.
workflows = {wf: yaml.safe_load(wf.read_text()) for r in renders for wf in sorted((r / ".github/workflows").glob("*.yml"))}
gated = 0
for wf, doc in workflows.items():
    jobs = doc["jobs"]
    gates = [(job, i) for job, body in jobs.items() for i, step in enumerate(body.get("steps", []))
             if "verify-tag.sh" in step.get("run", "")]
    # Every release workflow and every workflow a tag push starts (docker.yml when it publishes).
    on = doc[True]
    tagged = isinstance(on, dict) and "tags" in (on.get("push") or {})
    assert gates or not (tagged or wf.name.endswith("release.yml")), f"{wf}: no verify-tag.sh gate"
    if not gates:
        continue
    gated += 1
    assert len(gates) == 1, (wf, gates)
    (gate_job, at), = gates
    assert "continue-on-error" not in jobs[gate_job], (wf, gate_job)
    assert "continue-on-error" not in jobs[gate_job]["steps"][at], (wf, gate_job)
    before = [step.get("uses", "").split("@")[0] for step in jobs[gate_job]["steps"][:at]]
    assert before == ["actions/checkout"], (wf, before)
    for job_id, job in jobs.items():
        assert not publishes(doc, job) or waits_for(jobs, job_id, gate_job), (wf, job_id, gate_job)
assert gated >= 58, gated  # every gated workflow the cases render today
# The four release workflow kinds open alike: their steps from checkout to the notes upload
# match, step for step, apart from the version checks and the setup-uv the Python one needs.
# A release.yml without SBOMs uploads no notes, so its steps end at the tag check.
def opening(steps):
    upload = [i for i, s in enumerate(steps) if (s.get("with") or {}).get("name") == "release-notes"]
    tag = next(i for i, s in enumerate(steps) if "verify-tag.sh" in s.get("run", ""))
    return [s for s in steps[:(upload or [tag])[0] + 1]
            if not s.get("run", "").startswith('test "$(') and not s.get("name", "").startswith("refuse a tag that differs")
            and not s.get("uses", "").startswith("astral-sh/setup-uv@")], bool(upload)
openings = collections.defaultdict(list)
for wf, doc in workflows.items():
    if wf.name in ("release.yml", "python-release.yml", "rust-release.yml", "ts-release.yml"):
        steps = next(j["steps"] for j in doc["jobs"].values() if any("verify-tag.sh" in s.get("run", "") for s in j.get("steps", [])))
        window, full = opening(steps)
        openings[json.dumps(window, sort_keys=True) if full else "short"].append((wf, window))
full = [k for k in openings if k != "short"]
assert len(full) == 1, "release workflows open differently:\n" + "\n".join(f"{v[0][0]}: {k}" for k, v in openings.items() if k != "short")
assert {wf.name for k in full for wf, _ in openings[k]} == {"release.yml", "python-release.yml", "rust-release.yml", "ts-release.yml"}, openings.keys()
canonical = json.loads(full[0])
for wf, window in openings["short"]:
    assert window == canonical[:len(window)], (wf, window)
# The answers write these the same into every render, so check them in every render: a release
# runs only for a version tag, the template update runs weekly, and every dependency update
# waits a week.
triggers = collections.Counter()
for wf, doc in workflows.items():
    on = doc[True]
    if isinstance(on, dict) and "tags" in (on.get("push") or {}):
        triggers["tags"] += 1
        assert on["push"]["tags"] == ["v[0-9]+.[0-9]+.[0-9]+"], (wf, on["push"]["tags"])
    if wf.name == "copier-update.yml":
        triggers["schedule"] += 1
        assert on.get("schedule") == [{"cron": "17 5 * * 1"}], (wf, on.get("schedule"))
for render in renders:
    bot = render / ".github/dependabot.yml"
    if bot.exists():
        for update in yaml.safe_load(bot.read_text())["updates"]:
            triggers["cooldown"] += 1
            assert update.get("cooldown", {}).get("default-days") == 7, (bot, update)
# Every one the cases render today.
assert triggers["tags"] >= 58 and triggers["schedule"] >= 55 and triggers["cooldown"] >= 183, triggers
# A ruleset requires a check by its job name, so two jobs with one name can't be told
# apart.
for render in renders:
    names = {}
    for wf in sorted((render / ".github/workflows").glob("*.yml")):
        for job_id, job in workflows[wf]["jobs"].items():
            # A hung step otherwise holds the runner for six hours. A reusable workflow sets its own.
            assert "timeout-minutes" in job or "uses" in job, f"{wf}:{job_id} has no timeout-minutes"
            if "name" in job:
                names.setdefault(job["name"], []).append(f"{wf.name}:{job_id}")
    dupes = {n: where for n, where in names.items() if len(where) > 1}
    assert not dupes, f"{render}: jobs share a name: {dupes}"
# Every check a ruleset requires is one a rendered workflow reports. GitHub names a
# matrix job's runs "<name> (<value>, ...)" when the name holds no matrix expression.
required_by = collections.defaultdict(list)
for checks in sorted(out.glob("*/.github/rulesets/main*.json")):
    render = checks.parents[2]
    runs = set()
    for wf in (render / ".github/workflows").glob("*.yml"):
        for job in workflows[wf]["jobs"].values():
            name = job.get("name")
            matrix = {k: v for k, v in job.get("strategy", {}).get("matrix", {}).items() if isinstance(v, list)}
            if not name:
                continue
            if matrix and "${{" not in name:
                for combo in itertools.product(*matrix.values()):
                    runs.add(f"{name} ({', '.join(map(str, combo))})")
            else:
                runs.add(name)
    for rule in json.loads(checks.read_text())["rules"]:
        for required in rule.get("parameters", {}).get("required_status_checks", []):
            assert required["context"] in runs, f"{checks}: {required['context']!r} is no job's check run"
            required_by[render].append(required["context"])
# Every render was checked, and each requires some check: an empty list passes the loop above.
assert len(renders) >= 18 and set(required_by) == set(renders), sorted(map(str, set(renders) - set(required_by)))
# An advisory published upstream turns pnpm audit red with no change in the repo, so it
# runs in a job of its own that no ruleset requires and no deploy or preview waits on.
audits = 0
for render in renders:
    for wf in (render / ".github/workflows").glob("*.yml"):
        if wf.name == "advisories.yml":
            continue
        jobs = workflows[wf]["jobs"]
        waited_on, todo = set(), [n for j in jobs.values() if j.get("environment") for n in [j.get("needs") or []]]
        while todo:
            need = todo.pop()
            for n in [need] if isinstance(need, str) else need:
                if n not in waited_on:
                    waited_on.add(n)
                    todo.append(jobs[n].get("needs") or [])
        for job_id, job in jobs.items():
            if any("pnpm audit" in str(s.get("run", "")) for s in job.get("steps", [])):
                audits += 1
                assert job_id not in waited_on, f"{wf}: a deploy waits on {job_id}, which runs pnpm audit"
                assert job.get("name") not in required_by[render], f"{wf}: {job.get('name')!r} runs pnpm audit and is a required check"
                assert len(job["steps"]) <= 4, f"{wf}: {job_id} runs pnpm audit beside other checks"
assert audits >= 5, audits
# A workflow that deploys from main reports a failed push run: a red main means no deploy,
# and no one watches main's runs. Its notify job waits on every job a push runs but the
# audit, which advisories.yml reports weekly and which blocks no deploy.
deploys = 0
for render in renders:
    for wf in (render / ".github/workflows").glob("*.yml"):
        jobs = workflows[wf]["jobs"]
        if not any(j.get("environment") and "github.ref == 'refs/heads/main'" in str(j.get("if", "")) for j in jobs.values()):
            continue
        deploys += 1
        def pr_only(job_id):
            job = jobs[job_id]
            needs = job.get("needs") or []
            return str(job.get("if", "")).startswith("github.event_name == 'pull_request'") or any(pr_only(n) for n in ([needs] if isinstance(needs, str) else needs))
        n = jobs.get("notify")
        assert n, f"{wf}: deploys from main but reports no failure"
        assert n["uses"] == "$/.github/workflows/report-failure.yml" and n["permissions"] == {"issues": "write"}, f"{wf}: {n}"
        assert n["if"] == "always() && github.event_name == 'push' && (contains(needs.*.result, 'failure') || contains(needs.*.result, 'cancelled'))", f"{wf}: {n['if']}"
        assert set(n["needs"]) == {k for k in jobs if k not in ("notify", "audit") and not pr_only(k)}, f"{wf}: notify needs {n['needs']}"
assert deploys >= 3, deploys
# A pull request saves no cache: only it could read one, and it evicts main's. Each
# action that caches by default must carry its switch. CodSpeed's instrument cache has
# no save switch and is left on. A job whose `if` excludes pull requests outright (an
# `&&` chain with no `||`) is skipped, like docker.yml's push job.
off_pr = "${{ github.event_name != 'pull_request' }}"
def excludes_pr(cond):
    return "github.event_name != 'pull_request'" in cond and "||" not in cond

saves = {
    "actions/cache": lambda w, cond: not excludes_pr(cond),
    "actions/cache/save": lambda w, cond: not excludes_pr(cond),
    "astral-sh/setup-uv": lambda w, cond: w.get("enable-cache") is not False and w.get("save-cache") != off_pr,
    "Swatinem/rust-cache": lambda w, cond: w.get("save-if") != off_pr,
    "actions/setup-node": lambda w, cond: bool(w.get("cache")),
    "actions/setup-go": lambda w, cond: w.get("cache") is not False,
    "golangci/golangci-lint-action": lambda w, cond: w.get("skip-cache") is not True and w.get("skip-save-cache") != "${{ github.event_name == 'pull_request' }}",
    "j178/prek-action": lambda w, cond: w.get("cache") is not False,
    "docker/build-push-action": lambda w, cond: bool(w.get("cache-to")) and "github.event_name == 'push'" not in w["cache-to"],
}
checked = collections.Counter()
for render in [*renders, pathlib.Path(".")]:
    for wf in sorted((render / ".github/workflows").glob("*.yml")):
        doc = yaml.safe_load(wf.read_text())
        if "pull_request" not in doc[True]:
            continue
        for job_id, job in doc["jobs"].items():
            job_if = str(job.get("if", ""))
            if excludes_pr(job_if):
                continue
            for step in job.get("steps", []):
                uses = step.get("uses", "").split("@")[0]
                check = saves.get(uses)
                if check and render in renders:
                    checked[uses] += 1
                if check and check(step.get("with") or {}, str(step.get("if", ""))):
                    raise AssertionError(f"{render}/{wf.name}:{job_id}: {step['uses']} saves a cache on pull requests")
# A restore whose key no job in the workflow saves leaves the cache cold while every check passes.
# A save names the key itself (trivy-db) or its restore's primary-key output; a restore-only step
# (a deploy job reusing the check job's pnpm store) passes when another job saves that key.
for wf in [w for r in renders for w in (r / ".github/workflows").glob("*.yml")] + [pathlib.Path(".github/workflows/ci.yml")]:
    jobs = yaml.safe_load(wf.read_text())["jobs"].values()
    restores, saved = [], set()
    for job in jobs:
        steps = job.get("steps", [])
        keys = {(s.get("with") or {}).get("key") for s in steps if s.get("uses", "").startswith("actions/cache/save@")}
        saved |= keys  # a literal key counts in every job; a steps.<id> reference only in its own
        for s in steps:
            if s.get("uses", "").startswith("actions/cache/restore@"):
                restores.append(s["with"]["key"])
                if f"${{{{ steps.{s.get('id')}.outputs.cache-primary-key }}}}" in keys:
                    saved.add(s["with"]["key"])
    for key in restores:
        assert key in saved, f"{wf}: no job saves the cache restored under {key}"
# The steps the table matched, so a renamed action or a moved job can't empty the check.
assert checked["docker/build-push-action"] >= 1, checked
assert sum(checked.values()) >= 70, checked  # 75 when this was written
PY

# The computed web_app and pipeline name these kinds in template contents, so a sweep for
# either finds every branch. File names keep the long form.
if grep -rnE "(ts_kind|python_kind) *(==|!=|in|not in) *[[(]?'(web-app|data-pipeline)'|'(web-app|data-pipeline)' *(not )?in *(ts_kind|python_kind)" template includes >&2; then
  echo "parse: use web_app or pipeline in template contents, not the long form above" >&2
  exit 1
fi
# This repo lints its own YAML with the config a project with pnpm gets.
diff .yamlfmt "$out/t/.yamlfmt"
diff .yamllint.yml "$out/t/.yamllint.yml"
