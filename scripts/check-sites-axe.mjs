import AxeBuilder from "@axe-core/playwright";
import { chromium, expect } from "@playwright/test";

// node check-sites-axe.mjs [--form URL] URL...: the --form page is the plain site, whose
// JSON form is also checked.
const TAGS = ["wcag2a", "wcag2aa", "wcag21a", "wcag21aa", "wcag22aa", "best-practice"];
const args = process.argv.slice(2);
const formAt = args.indexOf("--form");
const form = formAt < 0 ? undefined : args.splice(formAt, 2)[1];
const urls = form ? [form, ...args] : args;
const browser = await chromium.launch();
let found = 0;
// The two colour schemes run at once, each in its own context.
const checkScheme = async (colorScheme) => {
  for (const url of urls) {
    const context = await browser.newContext({ colorScheme });
    const page = await context.newPage();
    const response = await page.goto(url);
    if (!response?.ok()) throw new Error(`${url}: HTTP ${response?.status()}`);
    if (url === form) {
      const input = page.locator("#input");
      await input.fill("{");
      await expect(input).toHaveAttribute("aria-invalid", "true");
      await expect(page.locator("#copy")).toBeDisabled();
      await input.fill("{}");
      await expect(input).toHaveAttribute("aria-invalid", "false");
      await expect(page.locator("#input-error")).toBeHidden();
      await expect(page.locator("#copy")).toBeEnabled();
    }
    const { violations } = await new AxeBuilder({ page }).withTags(TAGS).analyze();
    for (const v of violations) {
      console.log(`${url} (${colorScheme}): ${v.id}: ${v.help} at ${v.nodes.map((n) => n.target.join(" ")).join(", ")}`);
    }
    found += violations.length;
    await context.close();
  }
};
await Promise.all(["light", "dark"].map(checkScheme));
await browser.close();
process.exitCode = found ? 1 : 0;
