import assert from "node:assert/strict";
import AxeBuilder from "@axe-core/playwright";
import { chromium, expect } from "@playwright/test";

const urls = process.argv.slice(2);
assert.ok(urls.length, "Pass the built documentation base URLs");
const browser = await chromium.launch();
try {
  for (const url of urls) {
    for (const width of [320, 390, 1440]) {
      const context = await browser.newContext({ viewport: { width, height: 844 } });
      const external = new Set();
      const errors = [];
      await context.route("**/*", (route) => {
        const requested = new URL(route.request().url());
        if (requested.origin === new URL(url).origin) return route.continue();
        external.add(requested.href);
        return route.abort();
      });
      await context.addInitScript(() => {
        Object.defineProperty(navigator, "clipboard", { value: {
          writeText: (text) => {
            window.copiedText = text;
            if (window.copyMode === "denied") return Promise.reject(new Error("Permission denied"));
            if (window.copyMode === "pending") return new Promise((_, reject) => { window.rejectCopy = reject; });
            return Promise.resolve();
          },
        } });
      });
      const page = await context.newPage();
      page.on("pageerror", (error) => errors.push(error.message));
      const response = await page.goto(new URL("choose/", url).href);
      assert.ok(response?.ok(), `Chooser HTTP ${response?.status()}`);
      const result = page.locator("[data-chooser-result]");
      const title = page.locator("[data-chooser-title]");
      const command = page.locator("[data-chooser-command]");
      const question = (name) => page.getByRole("group", { name, exact: true });
      const pick = (name, option) => question(name).getByRole("radio", { name: option, exact: true }).check();
      const language = page.locator('[data-question="language"]');
      const next = page.locator("[data-chooser-next]");
      // The answers are spelled out here, not read from chooser.mjs, so a swapped value fails.
      const recommends = async (expected, ...answers) => {
        await expect(title).toHaveText(expected);
        await expect(command).toContainText(answers.map((answer) => `--data '${answer}'`).join(" \\\n  "));
      };
      await expect(result).toBeHidden();
      await page.getByRole("radio", { name: "A reusable package" }).focus();
      await page.keyboard.press("Space");
      await expect(language).toBeVisible();
      await page.keyboard.press("Tab");
      await expect(page.getByRole("radio", { name: "Python", exact: true })).toBeFocused();
      for (const [value, label, expected, kind, publish] of [["python", "Python", "Python library", "python_kind=library", "publish_to_pypi"], ["ts", "TypeScript", "TypeScript library", "ts_kind=library", "publish_to_npm"], ["rust", "Rust", "Rust library", "rust_kind=library", "publish_to_crates"], ["go", "Go", "Go library", "go_kind=library", "docs_site"]]) {
        await pick("Which language will you use?", label);
        await recommends(expected, `stacks=[${value}]`, kind);
        await expect(page.locator("[data-chooser-announce]")).toHaveText(`Recommendation: ${expected}`);
        await expect(next.locator("code").filter({ hasText: publish })).toBeVisible();
      }
      assert.equal(new URL(await next.getByRole("link", { name: "Publishing" }).evaluate((link) => link.href)).pathname, new URL("setup/", url).pathname);
      await page.getByRole("radio", { name: "A tool or service" }).check();
      await expect(result).toBeHidden();
      await expect(page.locator("[data-chooser-announce]")).toHaveText("Now answer the next question.");
      await expect(language).toBeHidden();
      await expect(language.getByRole("radio", { includeHidden: true }).first()).toBeDisabled();
      await pick("What will it do?", "Run a program I write");
      await recommends("Go binary", "stacks=[go]", "go_kind=binary");
      await pick("Which language will you use?", "Rust");
      await recommends("Rust binary", "stacks=[rust]", "rust_kind=binary");
      await pick("Which language will you use?", "TypeScript");
      await recommends("TypeScript application", "stacks=[ts]", "ts_kind=app");
      await pick("Which language will you use?", "Python");
      await recommends("Python application", "stacks=[python]", "python_kind=app");
      await pick("What will it do?", "Serve an HTTP API with Python");
      await recommends("Python web service with Docker", "stacks=[python,docker]", "python_kind=web-service", "docker_image=true");
      await pick("What will it do?", "Run existing container images together");
      await recommends("Docker Compose project", "stacks=[docker]");
      await expect(command).not.toContainText("kind=");
      await page.getByRole("radio", { name: "Research or a data project" }).check();
      await expect(result).toBeHidden();
      await pick("How will you work with data?", "Analyse data and run experiments, with notebooks");
      await recommends("Python research project", "stacks=[python]", "python_kind=research");
      await pick("How will you work with data?", "Fetch, build and validate data in repeatable steps");
      await recommends("Python data pipeline", "stacks=[python]", "python_kind=data-pipeline");
      await expect(next.getByRole("link", { name: "CML golden path" })).toBeVisible();
      await expect(next).not.toContainText("Cloudflare");
      await page.getByRole("radio", { name: "A website", exact: true }).check();
      await expect(result).toBeHidden();
      await pick("What kind of website?", "A static page or content site");
      await expect(page.locator("[data-chooser-static]")).toBeVisible();
      await expect(result).toBeHidden();
      await pick("What kind of website?", "An interactive browser app");
      await recommends("TypeScript web app", "stacks=[ts]", "ts_kind=web-app");
      await expect(next).toContainText("Cloudflare");
      await expect(page.locator("[data-chooser-static]")).toBeHidden();
      await expect(command).not.toContainText("user_data");
      const copy = page.locator("[data-chooser-copy]");
      const status = page.locator("[data-chooser-status]");
      await copy.click();
      await expect(status).toHaveText("Command copied.");
      await expect(copy).toHaveText("Copied");
      assert.equal(await page.evaluate(() => window.copiedText), await command.textContent());
      await page.evaluate(() => { window.copyMode = "denied"; });
      await copy.click();
      await expect(status).toContainText("Copy is unavailable");
      assert.equal(await page.evaluate(() => getSelection().toString()), await command.textContent());
      await page.evaluate(() => { window.copyMode = "pending"; });
      await copy.click();
      await pick("What kind of website?", "A static page or content site");
      await page.evaluate(() => window.rejectCopy(new Error("Permission denied")));
      await expect(status).toBeEmpty();
      await pick("What kind of website?", "An interactive browser app");
      assert.ok(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth), `${width}px: horizontal overflow`);
      const { violations } = await new AxeBuilder({ page })
        .withTags(["wcag2a", "wcag2aa", "wcag21a", "wcag21aa", "wcag22aa", "best-practice"]).analyze();
      assert.deepEqual(violations.map(({ id, nodes }) => ({ id, targets: nodes.map((node) => node.target) })), [], `${width}px: accessibility violations`);
      // The mkdir and commit-and-push blocks get the theme's copy icon; the Copier command has its own button.
      await expect(page.locator('.chooser .md-code__button[data-md-type="copy"]')).toHaveCount(2);
      await expect(page.locator(".chooser-command .md-code__button")).toHaveCount(0);
      assert.deepEqual((await page.locator(".md-sidebar--primary > .md-sidebar__scrollwrap > .md-sidebar__inner > nav > ul > li > :is(a, label)").allTextContents()).slice(0, 3).map(text => text.trim()),
        ["Get started", "Guides", "Reference"]);
      await expect(page.locator(".md-footer__link--prev")).toContainText("Overview");
      await expect(page.locator(".md-footer__link--next")).toContainText("Use the template");
      await page.goto(new URL("usage/?h=Copier", url).href);
      await expect(page.locator(".md-content mark").first()).toBeVisible();
      assert.deepEqual([...external], [], "Chooser made external requests");
      assert.deepEqual(errors, [], "Chooser raised browser errors");
      console.log(`${url} (${width}px): chooser checks passed`);
      await context.close();
    }
    // A shared link restores its answers on first paint and after a reload; unknown ones are dropped.
    for (const scheme of ["light", "dark"]) {
      const context = await browser.newContext({ colorScheme: scheme, viewport: { width: 390, height: 844 } });
      const page = await context.newPage();
      await page.goto(new URL("choose/?task=research&research=pipeline&language=klingon&colour=plum", url).href);
      const command = page.locator("[data-chooser-command]");
      await expect(command).toContainText("--data 'python_kind=data-pipeline'");
      assert.equal(new URL(page.url()).search, "?task=research&research=pipeline");
      await page.getByRole("radio", { name: "Analyse data and run experiments, with notebooks" }).check();
      await page.reload();
      await expect(command).toContainText("--data 'python_kind=research'");
      // The checked option's border needs 3:1 against the page (WCAG 1.4.11).
      const ratio = await page.evaluate(() => {
        const probe = document.createElement("div");
        probe.style.color = "var(--md-default-bg-color)";
        document.querySelector(".chooser").append(probe);
        const channels = (color) => color.match(/[\d.]+/g).slice(0, 3).map((value) => {
          const c = Number(value) / 255;
          return c <= 0.03928 ? c / 12.92 : ((c + 0.055) / 1.055) ** 2.4;
        });
        const luminance = (color) => channels(color).reduce((sum, c, i) => sum + c * [0.2126, 0.7152, 0.0722][i], 0);
        const [a, b] = [getComputedStyle(document.querySelector(".chooser label:has(input:checked)")).borderTopColor, getComputedStyle(probe).color]
          .map(luminance).sort((x, y) => y - x);
        return (a + 0.05) / (b + 0.05);
      });
      assert.ok(ratio >= 3, `${scheme}: checked option border is ${ratio.toFixed(2)}:1 against the page`);
      console.log(`${url} (${scheme}): shared link and selection contrast ${ratio.toFixed(2)}:1 passed`);
      await context.close();
    }
    const context = await browser.newContext({ javaScriptEnabled: false });
    const page = await context.newPage();
    await page.goto(new URL("choose/", url).href);
    await expect(page.locator("[data-chooser-loading]")).toBeVisible();
    const guide = new URL(await page.locator("[data-chooser-loading] a").first().getAttribute("href"), page.url());
    assert.equal(guide.pathname, new URL("usage/", url).pathname);
    assert.equal(guide.hash, "#choosing-your-stacks");
    await expect(page.locator("[data-chooser]")).toBeHidden();
    await context.close();
  }
} finally {
  await browser.close();
}
