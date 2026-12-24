import assert from "node:assert/strict";
import { existsSync, mkdirSync } from "node:fs";
import { fileURLToPath } from "node:url";
import { chromium } from "playwright";

const home = new URL("./public/index.html", import.meta.url);
const output = new URL("./review/", import.meta.url);
const screens = [
  { name: "small-phone", width: 320, height: 568 },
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
    const range = document.createRange();
    const name = document.querySelector(".wordmark");
    range.selectNodeContents(name);
    const wordmark = range.getBoundingClientRect();
    const mark = document.querySelector(".mark").getBoundingClientRect();
    const tagline = document.querySelector(".tagline").getBoundingClientRect();
    const phone = matchMedia("(max-width: 35rem)").matches;
    const vertical = phone && matchMedia("(orientation: portrait)").matches;
    if (phone ? mark.top < parseFloat(getComputedStyle(root).fontSize) : mark.top !== 0) {
      issues.push("Unexpected top spacing above the logo");
    }
    // The range includes the last letter’s empty side bearing.
    const style = getComputedStyle(name);
    const context = document.createElement("canvas").getContext("2d");
    context.font = [style.fontWeight, style.fontSize, style.fontFamily].join(" ");
    context.letterSpacing = style.letterSpacing;
    const lastLetter = context.measureText(name.textContent.at(-1));
    const bearing = lastLetter.width - lastLetter.actualBoundingBoxRight;
    const actions = document.querySelector(".actions").getBoundingClientRect();
    const cards = document.querySelector(".cards").getBoundingClientRect();
    if (Math.abs(actions.left - cards.left) > 1 || actions.bottom > cards.top) {
      issues.push("Buttons must align with and sit above the cards");
    }
    if (vertical) {
      const masthead = document.querySelector(".masthead").getBoundingClientRect();
      if (Math.abs(mark.right - root.clientWidth) > 1 || Math.abs(mark.left - tagline.left) > 1 ||
          mark.bottom > wordmark.top || tagline.right > name.getBoundingClientRect().left ||
          Math.abs(wordmark.bottom - bearing - masthead.bottom) > 2) {
        issues.push("Vertical wordmark must run from below the logo to the bottom, with the tagline on its left");
      }
      if (Math.abs(cards.right - root.clientWidth / 2) > 1 || Math.abs(actions.right - cards.right) > 1 ||
          Math.abs(actions.top - mark.top) > 1 || cards.right > mark.left) {
        issues.push("Phone buttons and cards must occupy the left half");
      }
    } else {
      if (mark.left !== 0 || Math.abs(mark.bottom - tagline.bottom) > 1 || actions.top < mark.bottom) {
        issues.push("Logo must touch the left edge and align with the tagline above the buttons");
      }
      if (wordmark.left < mark.right || Math.abs(wordmark.right - bearing - root.clientWidth) > 2) {
        issues.push("Wordmark overlaps the logo or misses the right edge");
      }
    }
    if (phone && Math.abs(innerHeight - cards.bottom - cards.left) > 1) {
      issues.push("Phone cards must have matching bottom and left margins");
    }
    for (const card of document.querySelectorAll(".card")) {
      const frame = card.getBoundingClientRect();
      if (vertical && Math.abs(frame.width - cards.width) > 1) {
        issues.push("Phone cards must form one column");
      }
      const title = card.querySelector("strong");
      range.selectNodeContents(title);
      const text = range.getBoundingClientRect();
      const description = card.querySelector("span").getBoundingClientRect();
      const arrow = card.querySelector(".down").getBoundingClientRect();
      if (getComputedStyle(card).overflow !== "clip" || text.left >= frame.left || text.top >= frame.top ||
          text.right > frame.right ||
          text.bottom > description.top || range.getClientRects().length !== 1) {
        issues.push(title.textContent + " title must crop at the top left and fit on one line");
      }
      const overlapsArrow = description.right > arrow.left && description.bottom > arrow.top;
      if (overlapsArrow || description.left < frame.left || description.right > frame.right || description.bottom > frame.bottom ||
          arrow.right > frame.right || arrow.bottom > frame.bottom) {
        issues.push(title.textContent + " description or arrow overlaps or is clipped");
      }
      const heading = document.querySelector(card.hash + " h2");
      range.selectNodeContents(heading);
      const chapterTitle = range.getBoundingClientRect();
      if (chapterTitle.left < 0 || chapterTitle.right > root.clientWidth || range.getClientRects().length !== 1) {
        issues.push(heading.textContent + " chapter title clipped or wrapped");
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
    const label = await card.locator("strong").textContent();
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
  assert(await page.evaluate(() => [...document.fonts].every(font => font.status === "loaded")));
  const currentScheme = () => page.evaluate(() => getComputedStyle(document.documentElement).colorScheme);
  assert.equal(await currentScheme(), colorScheme);
  await checkLayout(page, width);
  const path = fileURLToPath(new URL(name + "-" + colorScheme + ".png", output));
  await page.screenshot({ path });
  await checkChapters(page);
  const otherScheme = colorScheme === "light" ? "dark" : "light";
  await page.emulateMedia({ colorScheme: otherScheme });
  assert.equal(await currentScheme(), otherScheme);
  if (name === "phone" && colorScheme === "light") {
    for (const [width, height] of [[375, 667], [390, 600], [390, 720], [390, 721], [430, 932], [844, 390]]) {
      await page.setViewportSize({ width, height });
      await checkLayout(page, width);
    }
    for (const boundary of [280, 320, 360, 375, 412, 430, 560, 561, 640, 641, 844, 944, 945, 1024, 1280, 1366, 1920, 2560]) {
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
