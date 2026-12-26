import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";
import { copierCommand, nextParts, profiles, recommend } from "../docs/assets/chooser.mjs";

// Copier ignores --data for a key it has no question for, so a renamed question must fail here.
// Computed answers (`when: false`) are not answers a user passes.
const questions = new Set(readFileSync(new URL("../copier.yml", import.meta.url), "utf8")
  .split(/^(?=[a-z])/m).filter((block) => !/^  when: false$/m.test(block)).map((block) => block.match(/^([a-z]\w*):/)?.[1]).filter(Boolean));

test("every recommendation uses only Copier questions", () => {
  assert.ok(questions.has("stacks") && !questions.has("compose_only"), [...questions].join(" "));
  for (const profile of profiles) {
    for (const key of Object.keys(profile.answers)) assert.ok(questions.has(key), `${profile.id}: ${key} is not a question in copier.yml`);
    const command = copierCommand(profile);
    assert.ok(command.startsWith("copier copy --data "));
    assert.ok(command.endsWith(' gh:simonvanlierde/project-templates "$PWD"'));
    assert.ok(!command.includes("--defaults"));
    assert.ok(!command.includes("user_data"));
    assert.ok(profile.files.length && profile.reason);
  }
});

test("a Python web service always includes its container", () => {
  const profile = recommend({ task: "tool", tool: "service", language: "rust" });
  assert.deepEqual(profile.answers, { stacks: ["python", "docker"], python_kind: "web-service", docker_image: true });
});

test("task changes ignore answers from hidden questions", () => {
  assert.equal(recommend({ task: "research", language: "go", tool: "service", research: "pipeline" }).id, "python-data-pipeline");
  assert.equal(recommend({ task: "website", language: "rust", website: "app", tool: "compose" }).id, "ts-web-app");
  assert.equal(recommend({ task: "package", language: "ts", tool: "service" }).id, "ts-library");
  assert.equal(recommend({ task: "tool", tool: "compose", language: "go" }).id, "docker-compose");
});

test("each offered language maps to the corresponding package or tool", () => {
  for (const language of ["python", "ts", "rust", "go"]) {
    assert.equal(recommend({ task: "package", language }).id, `${language}-library`);
    assert.equal(recommend({ task: "tool", tool: "app", language }).id, `${language}-${["rust", "go"].includes(language) ? "binary" : "app"}`);
  }
  assert.equal(recommend({ task: "research", research: "notebooks" }).id, "python-research");
});

test("incomplete, static-site and unrecognised answers do not invent a command", () => {
  for (const answers of [{}, { task: "package" }, { task: "website", website: "static" }, { task: "package", language: "$(touch bad)" }, { task: "tool", tool: "unknown", language: "python" }]) {
    assert.equal(recommend(answers), null);
  }
  assert.throws(() => copierCommand({ answers: { stacks: ["$(touch bad)"] } }));
});

test("every profile is reachable from some answers", () => {
  const reached = new Set();
  for (const task of ["package", "tool", "research", "website"]) {
    for (const language of ["python", "ts", "rust", "go"]) {
      for (const tool of ["app", "service", "compose"]) {
        for (const research of ["notebooks", "pipeline"]) {
          for (const website of ["app", "static"]) {
            reached.add(recommend({ task, language, tool, research, website })?.id);
          }
        }
      }
    }
  }
  assert.deepEqual([...profiles.map((entry) => entry.id)].sort(), [...reached].filter(Boolean).sort());
});

// A heading's anchor as the docs build makes it: lower case, punctuation dropped, spaces to hyphens.
const anchors = (page) => new Set(readFileSync(new URL(`../docs/${page}`, import.meta.url), "utf8")
  .match(/^#+ .+$/gm).map((heading) => heading.replace(/^#+ /, "").toLowerCase().replace(/[^\w\s-]/g, "").trim().replace(/\s+/g, "-")));

test("each profile's next step fits its kind", () => {
  const choose = readFileSync(new URL("../docs/choose.md", import.meta.url), "utf8");
  assert.ok(!choose.includes("Cloudflare"), "choose.md shows the Cloudflare step for every profile");
  const publish = { "python-library": "publish_to_pypi", "ts-library": "publish_to_npm", "rust-library": "publish_to_crates", "go-library": null };
  const cml = ["python-research", "python-data-pipeline", "python-web-service"];
  for (const profile of profiles) {
    assert.ok(profile.next, `${profile.id} has no next step`);
    const parts = nextParts(profile.next);
    // A link the parser does not match would show as literal Markdown.
    assert.ok(!parts.some((part) => !part.page && /\]\(/.test(part.text ?? "")), `${profile.id}: a link renders as text`);
    const pages = parts.filter((part) => part.page).map((part) => part.page);
    assert.equal(profile.next.includes("Cloudflare"), profile.id === "ts-web-app", `${profile.id}: Cloudflare step`);
    assert.equal(pages.includes("cml-golden-path.md#the-route"), cml.includes(profile.id), `${profile.id}: CML golden path link`);
    if (profile.id in publish) {
      const answer = publish[profile.id];
      if (answer) assert.ok(profile.next.includes(`\`${answer}\``), `${profile.id} does not name ${answer}`);
      else assert.ok(!profile.next.includes("publish_to_"), `${profile.id} names a publish answer`);
      assert.ok(profile.next.includes("`docs_site`") && profile.next.includes("`extras`"), `${profile.id} does not name docs_site`);
      for (const page of ["setup.md#publishing", "usage.md#optional-features"]) assert.ok(pages.includes(page), `${profile.id} does not link ${page}`);
    }
    for (const page of pages) {
      const [file, anchor] = page.split("#");
      assert.ok(anchors(file).has(anchor), `${profile.id}: ${page} is not a heading`);
    }
  }
});

test("next steps keep their text, code and links in order", () => {
  assert.deepEqual(nextParts("Set `a` in [Use it](usage.md#the-questions)."), [
    { text: "Set " }, { code: "a" }, { text: " in " },
    { text: "Use it", page: "usage.md#the-questions", href: "../usage/#the-questions" }, { text: "." },
  ]);
});
