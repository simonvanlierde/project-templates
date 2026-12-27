// Checks rendered social cards (docs/og-card.html) at the 1200x630 they are shot at: every line
// of text stays inside the centre column (x 285 to 915) and above the bottom edge.
// node check-og-card.mjs CARD.html...
import assert from "node:assert/strict";
import { pathToFileURL } from "node:url";
import { chromium } from "@playwright/test";

const cards = process.argv.slice(2);
assert.ok(cards.length, "Pass the rendered og-card.html files");
const browser = await chromium.launch();
try {
  const page = await browser.newPage({ viewport: { width: 1200, height: 630 } });
  for (const card of cards) {
    await page.goto(pathToFileURL(card).href);
    const outside = await page.evaluate(() => {
      const text = document.createTreeWalker(document.querySelector("main"), NodeFilter.SHOW_TEXT);
      const lines = [];
      for (let node = text.nextNode(); node; node = text.nextNode()) {
        const range = document.createRange();
        range.selectNodeContents(node);
        for (const box of range.getClientRects()) {
          if (box.width && (box.left < 285 || box.right > 915 || box.bottom > 630)) {
            lines.push(`${node.textContent.trim().slice(0, 40)}: x ${Math.round(box.left)} to ${Math.round(box.right)}, bottom ${Math.round(box.bottom)}`);
          }
        }
      }
      return lines;
    });
    assert.deepEqual(outside, [], `${card}: text outside the card's centre column`);
    console.log(`${card}: social card checks passed`);
  }
} finally {
  await browser.close();
}
