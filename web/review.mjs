import assert from "node:assert/strict";
import { existsSync, mkdirSync } from "node:fs";
import { fileURLToPath } from "node:url";
import { chromium } from "playwright";

const home = new URL("./public/index.html", import.meta.url);
const output = new URL("./review/", import.meta.url);
const screens = [
  { name: "phone", width: 390, height: 844 },
  { name: "tablet", width: 768, height: 1024 },
  { name: "desktop", width: 1440, height: 900 },
];
const errors = [];

async function checkLayout(page, width) {
  const problems = await page.evaluate(() => {
    const issues = [];
    const root = document.documentElement;
    if (root.scrollWidth > root.clientWidth) issues.push("Horizontal scrolling");
    const cards = Array.from(document.querySelectorAll(".card"));
    for (const card of cards) {
      const frame = card.getBoundingClientRect();
      const title = card.querySelector("strong");
      const range = document.createRange();
      range.selectNodeContents(title);
      const text = range.getBoundingClientRect();
      if (text.left < frame.left || text.right > frame.right || range.getClientRects().length !== 1) {
        issues.push(title.textContent + " crosses a card's side or wraps");
      }
      if (card.querySelector("span").getBoundingClientRect().bottom > card.querySelector(".graphic").getBoundingClientRect().top) {
        issues.push(title.textContent + " overlaps its illustration");
      }
    }
    return issues;
  });
  assert.deepEqual(problems, [], width + "px: " + problems.join(", "));
}

async function checkChapters(page) {
  const cards = page.getByRole("navigation").getByRole("link");
  const destination = await page.locator("header .primary").getAttribute("href");
  assert.equal(await cards.count(), 4);
  for (const card of await cards.all()) {
    const label = await card.locator("strong").innerText();
    await card.focus();
    await page.keyboard.press("Enter");
    const chapter = page.getByRole("region", { name: label });
    await chapter.waitFor();
    assert.equal(new URL(page.url()).hash, "#" + await chapter.getAttribute("id"));
    assert(await chapter.locator("h2").evaluate(heading => {
      const box = heading.getBoundingClientRect();
      return box.top >= 0 && box.bottom <= innerHeight;
    }), label + " heading outside viewport");
    const button = chapter.getByRole("link", { name: "Get Started" });
    assert.equal(await button.getAttribute("href"), destination);
    await page.getByRole("link", { name: "Back to top" }).click();
    assert.equal(await page.evaluate(() => scrollY), 0);
  }
}

async function review(browser, { name, width, height }, colorScheme) {
  const page = await browser.newPage({ viewport: { width, height }, colorScheme, reducedMotion: "reduce" });
  page.on("pageerror", error => errors.push(error.message));
  page.on("requestfailed", request => errors.push(request.url() + " " + request.failure()?.errorText));
  page.setDefaultTimeout(4000);
  await page.goto(home.href);
  await page.evaluate(() => document.fonts.ready);
  assert(await page.evaluate(() => document.fonts.check("820 60px Lexend")));
  const toggle = page.getByRole("button", { name: "Dark mode" });
  const isDark = colorScheme === "dark";
  assert.equal(await toggle.getAttribute("aria-pressed"), String(isDark));
  await checkLayout(page, width);
  const path = fileURLToPath(new URL(name + "-" + colorScheme + ".png", output));
  await page.screenshot({ path });
  await checkChapters(page);
  await toggle.click();
  await page.reload();
  assert.equal(await toggle.getAttribute("aria-pressed"), String(!isDark));
  if (name === "phone" && !isDark) {
    for (const boundary of [280, 312, 313, 320, 360, 375, 412, 430, 640, 641, 844, 944, 945, 1024, 1280, 1366, 1920, 2560]) {
      await page.setViewportSize({ width: boundary, height: 800 });
      await checkLayout(page, boundary);
    }
  }
  await page.close();
  console.log("Checked", path);
}

mkdirSync(output, { recursive: true });
const browser = await chromium.launch({ channel: existsSync(chromium.executablePath()) ? "chromium" : "chrome" });
try {
  for (const screen of screens) {
    for (const colorScheme of ["light", "dark"]) await review(browser, screen, colorScheme);
  }
  assert.deepEqual(errors, []);
} finally {
  await browser.close();
}
