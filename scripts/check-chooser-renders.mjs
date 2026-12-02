import assert from "node:assert/strict";
import { existsSync, mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { availableParallelism, tmpdir } from "node:os";
import { join } from "node:path";
import { execFile, spawnSync } from "node:child_process";
import { promisify } from "node:util";
import { fileURLToPath } from "node:url";
import { copierCommand, profiles } from "../docs/assets/chooser.mjs";

const repo = fileURLToPath(new URL("../", import.meta.url));
const workflow = readFileSync(join(repo, ".github/workflows/ci.yml"), "utf8");
const version = process.env.COPIER_VERSION || workflow.match(/^  COPIER_VERSION: (\S+)$/m)?.[1];
assert.match(version ?? "", /^\d+\.\d+\.\d+$/, "Set COPIER_VERSION to the CI Copier pin.");
assert.ok(profiles.length > 0, "The chooser must have recommendations to render.");

const tags = spawnSync("git", ["tag", "--list", "--sort=-version:refname"], { cwd: repo, encoding: "utf8" });
assert.equal(tags.status, 0, tags.stderr);
const releasedRef = tags.stdout.split("\n").find((tag) => /^v\d+\.\d+\.\d+$/.test(tag));
assert.ok(releasedRef, "Fetch release tags before checking chooser recommendations.");

const temporary = mkdtempSync(join(tmpdir(), "chooser-renders-"));
const run = promisify(execFile);

// Each render gets its own directory, so the data files and destinations never collide.
async function check(ref, profile, index) {
  const label = `${ref}: ${profile.id}`;
  const dir = join(temporary, String(index));
  mkdirSync(dir);
  const destination = join(dir, "chooser-example");
  mkdirSync(destination);
  const data = join(dir, "answers.json");
  writeFileSync(data, JSON.stringify({
    ...profile.answers,
    github_user: "example-org",
    author_name: "Example Author",
    author_email: "author@example.org",
    author_orcid: "",
    // The browser app asks its user about data; this fixture keeps none.
    user_data: "nothing",
  }));
  const args = [
    "--exclude-newer", "1 week", `copier@${version}`, "copy",
    "--defaults", "--quiet", "--vcs-ref", ref,
    "--data-file", data, repo, ref === "HEAD" ? "." : destination,
  ];
  try {
    await run("uvx", args, {
      cwd: destination,
      env: { ...process.env, COPIER_SETTINGS_PATH: join(temporary, "settings.yml") },
    });
  } catch (error) {
    throw new Error(`${label} failed\nuvx ${args.map((arg) => JSON.stringify(arg)).join(" ")}\n${error.code === undefined || typeof error.code === "string" ? error.message : ""}\n${error.stdout ?? ""}${error.stderr ?? ""}`);
  }
  const answers = readFileSync(join(destination, ".copier-answers.yml"), "utf8");
  assert.ok(answers.includes("\nproject_name: chooser-example\n"), `${label} did not use the destination name`);
  for (const [key, value] of Object.entries(profile.answers)) {
    // These profile values are plain scalars or lists of stack names.
    const expected = Array.isArray(value)
      ? `${key}:\n${value.map((item) => `- ${item}\n`).join("")}`
      : `${key}: ${value}\n`;
    assert.ok(answers.includes(`\n${expected}`), `${label} did not retain ${key}=${JSON.stringify(value)}`);
  }
  assert.ok(profile.files.length > 0, `${label} must name generated files.`);
  for (const file of profile.files) {
    assert.ok(existsSync(join(destination, file)), `${label} did not generate ${file}`);
  }
  if (profile.answers.python_kind === "web-service") {
    assert.ok(existsSync(join(destination, "Dockerfile")), `${label} needs its Docker image.`);
    assert.ok(existsSync(join(destination, "compose.yaml")), `${label} needs Compose configuration.`);
  }
}

async function checkQuickStarts() {
  const readme = readFileSync(join(repo, "README.md"), "utf8");
  const start = readme.indexOf("## Quick start");
  const command = readme.slice(start).match(/^copier copy .+$/m)?.[0];
  const source = "gh:simonvanlierde/project-templates";
  for (const [name, line] of [
    ["README quick start", command],
    ["chooser quick start", copierCommand(profiles[0])],
  ]) {
    assert.ok(line?.includes(source), `${name} must use the published template`);
    const destination = join(temporary, name);
    mkdirSync(destination);
    // Keep the published flags and destination exactly as a reader uses them.
    await run("bash", ["-ec", `
      copier() {
        local operation=$1
        shift
        uvx --exclude-newer '1 week' "copier@$SMOKE_VERSION" "$operation" \
          --defaults --quiet --vcs-ref "$SMOKE_REF" \
          --data github_user=example-org --data 'author_name=Example Author' \
          --data author_email=author@example.org --data user_data=nothing "$@"
      }
      git init -q
      ${line.replace(source, '"$SMOKE_SOURCE"')}
    `], {
      cwd: destination,
      env: {
        ...process.env,
        COPIER_SETTINGS_PATH: join(temporary, "settings.yml"),
        SMOKE_VERSION: version,
        SMOKE_REF: releasedRef,
        SMOKE_SOURCE: repo,
      },
    });
    const answers = readFileSync(join(destination, ".copier-answers.yml"), "utf8");
    assert.ok(answers.includes(`\nproject_name: ${name}\n`), `${name} did not use the destination name`);
  }
}

try {
  await checkQuickStarts();
  const refs = [releasedRef, "HEAD"];
  const jobs = refs.flatMap((ref, r) => profiles.map((profile, p) => [ref, profile, r * profiles.length + p]));
  const results = new Array(jobs.length);
  let next = 0;
  let failed = false;
  const worker = async () => {
    while (!failed && next < jobs.length) {
      const i = next++;
      results[i] = await check(...jobs[i]).then(
        () => null,
        (error) => {
          failed = true;
          return error;
        },
      );
    }
  };
  // Each job is a uvx copier clone and render; more than 4 at once just thrashes the disk.
  await Promise.all(Array.from({ length: Math.min(availableParallelism(), 4, jobs.length) }, worker));
  // Report the earliest failure in job order; jobs not started after a failure are skipped.
  const failure = results.find(Boolean);
  if (failure) throw failure;
  for (const ref of refs) console.log(`chooser renders: ${profiles.length} passed at ${ref}`);
} finally {
  rmSync(temporary, { recursive: true, force: true });
}
