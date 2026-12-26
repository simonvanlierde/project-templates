// `next` is the step after the command. It may hold `code` and [links](page.md#anchor) to docs pages.
const profile = (id, title, reason, answers, files, next) =>
  Object.freeze({ id, title, reason, answers, files, next });
const advanced = 'In Copier, answer yes to "Customise advanced settings"';
const docsSite = "tick `docs_site` under `extras` for a docs site ([Optional features](usage.md#optional-features))";
const publish = (registry, answer) =>
  `${advanced}. Then answer yes to \`${answer}\` to publish to ${registry} ([Publishing](setup.md#publishing)), and ${docsSite}.`;
const docsOnly = `${advanced}, then ${docsSite}.`;
const cml = "At CML? Continue with step 2 of the [CML golden path](cml-golden-path.md#the-route).";

export const profiles = Object.freeze([
  profile("python-library", "Python library", "Use this for a package that other Python code imports. It starts with a src/ layout and tests for the public API.", { stacks: ["python"], python_kind: "library" }, ["pyproject.toml", "src/", "tests/"], publish("PyPI", "publish_to_pypi")),
  profile("python-app", "Python application", "Use this for a packaged Python tool that you run yourself, without publishing it as a library.", { stacks: ["python"], python_kind: "app" }, ["pyproject.toml", "src/", "tests/"], docsOnly),
  profile("python-research", "Python research project", "Use this for analysis and experiments. The package sits alongside notebooks/ and data/ so reusable code has a home outside notebooks.", { stacks: ["python"], python_kind: "research" }, ["pyproject.toml", "notebooks/", "data/"], cml),
  profile("python-data-pipeline", "Python data pipeline", "Use this when fetching, building and validating data are repeatable steps. The starter tracks sources and separates those operations.", { stacks: ["python"], python_kind: "data-pipeline" }, ["sources.toml", "src/", "data/"], cml),
  profile("python-web-service", "Python web service with Docker", "Use this for an HTTP API. The FastAPI starter includes /health and OpenTelemetry, and ships as a container.", { stacks: ["python", "docker"], python_kind: "web-service", docker_image: true }, ["Dockerfile", "compose.yaml", "src/"], `${cml} To push the image to GitHub Container Registry, answer yes to "Customise advanced settings" and then to \`publish_to_ghcr\`.`),
  profile("ts-library", "TypeScript library", "Use this for a Node package that other code imports. It builds JavaScript and type declarations into dist/.", { stacks: ["ts"], ts_kind: "library" }, ["package.json", "tsconfig.json", "src/"], publish("npm", "publish_to_npm")),
  profile("ts-app", "TypeScript application", "Use this for a Node application that builds into dist/ without publishing a package.", { stacks: ["ts"], ts_kind: "app" }, ["package.json", "tsconfig.json", "src/"], docsOnly),
  profile("ts-web-app", "TypeScript web app", "Use this for an interactive browser app. It starts with Vite, React, Preact or Svelte, Playwright tests and deployment to Cloudflare Workers.", { stacks: ["ts"], ts_kind: "web-app" }, ["vite.config.ts", "src/App.tsx", "wrangler.jsonc"], "To deploy the web app, follow the Cloudflare setup under Maintainer tasks in the generated DEVELOPMENT.md."),
  profile("rust-library", "Rust library", "Use this for a crate that other Rust code imports. It starts with a documented public API and doctests.", { stacks: ["rust"], rust_kind: "library" }, ["Cargo.toml", "src/lib.rs"], publish("crates.io", "publish_to_crates")),
  profile("rust-binary", "Rust binary", "Use this for a standalone Rust program. It starts with src/main.rs and the checks for a binary crate.", { stacks: ["rust"], rust_kind: "binary" }, ["Cargo.toml", "src/main.rs"], `${advanced}. Then answer yes to \`publish_to_crates\` to publish to crates.io with \`cargo binstall\` archives ([Publishing](setup.md#publishing)).`),
  profile("go-library", "Go library", "Use this for a package that other Go code imports. It starts at the module root with an Example test.", { stacks: ["go"], go_kind: "library" }, ["go.mod", "example_test.go"], `Go has no registry to publish to: \`go get\` fetches the release tags you push ([Publishing](setup.md#publishing)). ${docsOnly}`),
  profile("go-binary", "Go binary", "Use this for a standalone Go program. It starts with package main at the module root.", { stacks: ["go"], go_kind: "binary" }, ["go.mod", "main.go"], docsOnly),
  profile("docker-compose", "Docker Compose project", "Use this to run existing container images together. It adds Compose configuration without creating a language package or building your own image.", { stacks: ["docker"] }, ["compose.yaml", ".env.example"], "To run the containers on a server, see [Compose-only repos](usage.md#compose-only-repos)."),
]);

export function recommend({ task, language, tool, research, website } = {}) {
  let id;
  if (task === "package" && ["python", "ts", "rust", "go"].includes(language)) id = `${language}-library`;
  if (task === "tool") {
    if (tool === "service") id = "python-web-service";
    if (tool === "compose") id = "docker-compose";
    if (tool === "app" && ["python", "ts", "rust", "go"].includes(language)) {
      id = `${language}-${["rust", "go"].includes(language) ? "binary" : "app"}`;
    }
  }
  if (task === "research" && research === "notebooks") id = "python-research";
  if (task === "research" && research === "pipeline") id = "python-data-pipeline";
  if (task === "website" && website === "app") id = "ts-web-app";
  return profiles.find((entry) => entry.id === id) ?? null;
}

export function copierCommand(selected) {
  if (!profiles.includes(selected)) throw new TypeError("Choose a known project profile.");
  const flags = Object.entries(selected.answers).map(([key, value]) => {
    const answer = Array.isArray(value) ? `[${value.join(",")}]` : String(value);
    return `--data '${key}=${answer}'`;
  });
  return `copier copy ${flags.join(" ")} gh:simonvanlierde/project-templates "$PWD"`;
}

// Splits `next` into text, code and links; a docs link is relative to this page, /choose/.
export function nextParts(text) {
  return text.split(/(`[^`]+`|\[[^\]]+\]\([\w-]+\.md#[\w-]+\))/).filter(Boolean).map((part) => {
    if (part.startsWith("`")) return { code: part.slice(1, -1) };
    const link = part.match(/^\[([^\]]+)\]\(([\w-]+)\.md(#[\w-]+)\)$/);
    return link ? { text: link[1], page: `${link[2]}.md${link[3]}`, href: `../${link[2]}/${link[3]}` } : { text: part };
  });
}

const form = globalThis.document?.querySelector("[data-chooser]");
if (form) {
  const root = form.closest("[data-chooser-root]");
  const result = root.querySelector("[data-chooser-result]");
  const staticHelp = root.querySelector("[data-chooser-static]");
  const command = root.querySelector("[data-chooser-command]");
  const status = root.querySelector("[data-chooser-status]");
  const announce = root.querySelector("[data-chooser-announce]");
  const copy = root.querySelector("[data-chooser-copy]");
  const next = root.querySelector("[data-chooser-next]");
  let currentCommand = "";
  let copyTimer;

  function update() {
    const task = form.elements.task.value;
    const tool = form.elements.tool.value;
    const showLanguage = task === "package" || (task === "tool" && tool === "app");
    for (const group of form.querySelectorAll("[data-question]")) {
      const shown = group.dataset.question === "language" ? showLanguage : group.dataset.question === task;
      group.hidden = !shown;
      group.disabled = !shown;
    }
    // A disabled group's answer stays out of the form data, so out of the URL as well.
    const answers = Object.fromEntries(new FormData(form));
    const url = new URL(location.href);
    url.search = new URLSearchParams(answers).toString();
    history.replaceState(history.state, "", url);
    const selected = recommend(answers);
    result.hidden = !selected;
    staticHelp.hidden = !(answers.task === "website" && answers.website === "static");
    status.textContent = "";
    // Display one flag per line; the shell reads the continued lines as one command.
    currentCommand = selected ? copierCommand(selected).replace(/ (--data|gh:)/g, " \\\n  $1") : "";
    if (!selected) {
      announce.textContent = !task ? "" : task === "website" && answers.website === "static" ? "See the static site guide." : "Now answer the next question.";
      return;
    }
    root.querySelector("[data-chooser-title]").textContent = selected.title;
    root.querySelector("[data-chooser-reason]").textContent = selected.reason;
    const list = root.querySelector("[data-chooser-files]");
    list.replaceChildren(...selected.files.map((value) => {
      const item = document.createElement("li");
      const code = document.createElement("code");
      code.textContent = value;
      item.append(code);
      return item;
    }));
    next.replaceChildren(...nextParts(selected.next).map((part) => {
      if (!part.code && !part.href) return part.text;
      const element = document.createElement(part.code ? "code" : "a");
      element.textContent = part.code ?? part.text;
      if (part.href) element.href = part.href;
      return element;
    }));
    command.textContent = currentCommand;
    announce.textContent = `Recommendation: ${selected.title}`;
  }

  form.addEventListener("change", update);
  form.addEventListener("submit", (event) => event.preventDefault());
  copy.addEventListener("click", async () => {
    const text = currentCommand;
    try {
      await navigator.clipboard.writeText(text);
      if (currentCommand !== text) return;
      status.textContent = "Command copied.";
      copy.textContent = "Copied";
      clearTimeout(copyTimer);
      copyTimer = setTimeout(() => { copy.textContent = "Copy Copier command"; }, 2000);
    } catch {
      if (currentCommand !== text) return;
      const range = document.createRange();
      range.selectNodeContents(command);
      const selection = window.getSelection();
      selection.removeAllRanges();
      selection.addRange(range);
      status.textContent = "Copy is unavailable here. The command is selected; copy it with your keyboard or touch menu.";
    }
  });
  // A shared link sets the answers it names; unknown names and values are ignored.
  for (const [name, value] of new URLSearchParams(location.search)) {
    for (const control of form.querySelectorAll("input[type=radio]")) {
      if (control.name === name && control.value === value) control.checked = true;
    }
  }
  root.querySelector("[data-chooser-loading]").hidden = true;
  form.hidden = false;
  update();
}
