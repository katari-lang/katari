import { readFile } from "node:fs/promises";
import { expect, type Page, test } from "@playwright/test";

const screens = [
  { name: "small-phone", width: 320, height: 568, touch: true },
  { name: "phone", width: 390, height: 844, touch: true },
  { name: "tablet", width: 768, height: 1024, touch: false },
  { name: "desktop", width: 1440, height: 900, touch: false },
];

const additionalScreens: [number, number][] = [
  [375, 667],
  [390, 600],
  [390, 720],
  [390, 721],
  [430, 932],
  [844, 390],
  [390, 390],
  [961, 1250],
  [694, 1250],
  [944, 850],
  [961, 850],
  [768, 1024],
  [1440, 900],
  [1080, 1920],
  ...[
    280, 320, 360, 375, 412, 430, 560, 561, 640, 641, 844, 944, 945, 1024, 1280, 1366, 1920, 2560,
  ].map((width): [number, number] => [width, 800]),
];

function inspectCover() {
  const issues: string[] = [];
  const root = document.documentElement;
  if (root.scrollWidth > root.clientWidth) issues.push("Horizontal scrolling");
  function element(selector: string) {
    const match = document.querySelector(selector);
    if (!match) throw new Error(`Missing ${selector}`);
    return match;
  }
  const mark = element(".mark").getBoundingClientRect();
  const tagline = element(".tagline").getBoundingClientRect();
  const phone = matchMedia("(max-width: 35rem)").matches;
  const vertical = matchMedia("(orientation: portrait)").matches;
  const actions = element(".actions").getBoundingClientRect();
  const announcement = element(".announcement").getBoundingClientRect();
  const navigation = element(".cards");
  const cards = navigation.getBoundingClientRect();
  const cardGap = parseFloat(getComputedStyle(navigation).rowGap);
  const shoji = element(".shoji").getBoundingClientRect();
  const hideShoji = vertical || phone || innerHeight <= 500;
  if (hideShoji ? shoji.width !== 0 : Math.abs(shoji.width - root.clientWidth) > 1) {
    issues.push("Shoji should only span a wide landscape cover");
  }
  const top = phone ? parseFloat(getComputedStyle(root).fontSize) : cards.left;
  if (Math.abs(mark.top - top) > 1 || cards.left <= 0) {
    issues.push("Logo and cards must keep their outer margins");
  }
  if (Math.abs(actions.left - cards.left) > 1 || actions.bottom > cards.top) {
    issues.push("Buttons must align with and sit above the cards");
  }

  if (
    Math.abs(announcement.left - cards.left) > 1 ||
    announcement.top < actions.bottom ||
    cards.top - announcement.bottom <= cardGap
  ) {
    issues.push("The announcement belongs above Declarative and below the actions");
  }
  const range = document.createRange();
  const name = element(".wordmark");
  range.selectNodeContents(name);
  const wordmark = range.getBoundingClientRect();
  // The range includes the last letter’s empty side bearing.
  const style = getComputedStyle(name);
  const context = document.createElement("canvas").getContext("2d");
  const last = name.textContent?.at(-1);
  if (!context || !last) throw new Error("Cannot measure the wordmark");
  context.font = [style.fontWeight, style.fontSize, style.fontFamily].join(" ");
  context.letterSpacing = style.letterSpacing;
  const lastLetter = context.measureText(last);
  const bearing = lastLetter.width - lastLetter.actualBoundingBoxRight;
  if (vertical) {
    const masthead = element(".masthead").getBoundingClientRect();
    const inset = phone ? 0 : cards.left;
    const groupGap = announcement.top - actions.bottom;
    if (groupGap <= cardGap || groupGap > actions.height / 2) {
      issues.push("Keep the buttons just above the cards with extra space between groups");
    }
    if (
      Math.abs(root.clientWidth - mark.right - inset) > 1 ||
      Math.abs(mark.left - tagline.left) > 1 ||
      mark.bottom > wordmark.top ||
      tagline.right > name.getBoundingClientRect().left ||
      Math.abs(wordmark.bottom - bearing - masthead.bottom) > 2
    ) {
      issues.push(
        "Vertical wordmark must run from below the logo to the bottom, with the tagline on its left",
      );
    }
    if (
      Math.abs(cards.right - root.clientWidth / 2) > 1 ||
      Math.abs(actions.right - cards.right) > 1 ||
      cards.right > mark.left
    ) {
      issues.push("Portrait buttons and cards must occupy the left half");
    }
  } else {
    if (
      Math.abs(mark.left - cards.left) > 1 ||
      Math.abs(mark.bottom - tagline.bottom) > 1 ||
      actions.top < mark.bottom
    ) {
      issues.push("Logo must align with the left margin and the tagline above the buttons");
    }
    if (wordmark.left < mark.right || Math.abs(wordmark.right - bearing - cards.right) > 2) {
      issues.push("Wordmark overlaps the logo or misses the right margin");
    }
  }
  const cover = element(".cover").getBoundingClientRect();
  if (cover.height < innerHeight - 1 || Math.abs(cover.bottom - cards.bottom - cards.left) > 1) {
    issues.push("Cards must reach the bottom margin of the cover");
  }
  if (
    vertical &&
    [...navigation.children].some(
      (card) => Math.abs(card.getBoundingClientRect().width - cards.width) > 1,
    )
  ) {
    issues.push("Portrait cards must form one column");
  }
  return issues;
}

function inspectCards(cards: Element[]) {
  const issues: string[] = [];
  for (const card of cards) {
    const frame = card.getBoundingClientRect();
    const range = document.createRange();
    const title = card.querySelector("strong");
    const body = card.querySelector("span");
    const icon = card.querySelector(".down");
    if (!(card instanceof HTMLAnchorElement) || !title || !body || !icon)
      throw new Error("Incomplete chapter link");
    range.selectNodeContents(title);
    const text = range.getBoundingClientRect();
    const description = body.getBoundingClientRect();
    const arrow = icon.getBoundingClientRect();
    if (
      getComputedStyle(card).overflow !== "clip" ||
      text.left >= frame.left ||
      text.top >= frame.top ||
      text.right > frame.right ||
      text.bottom > description.top ||
      range.getClientRects().length !== 1
    ) {
      issues.push(`${title.textContent} title must crop at the top left and fit on one line`);
    }
    if (getComputedStyle(icon).position !== "absolute") {
      issues.push(`${title.textContent} arrow must stay outside the text flow`);
    }
    const overlapsArrow = description.right > arrow.left && description.bottom > arrow.top;
    if (
      overlapsArrow ||
      body.scrollWidth > body.clientWidth ||
      description.left < frame.left ||
      description.right > frame.right ||
      description.bottom > frame.bottom ||
      arrow.right > frame.right ||
      arrow.bottom > frame.bottom
    ) {
      issues.push(`${title.textContent} description or arrow overlaps or is clipped`);
    }
    const heading = document.querySelector(`${card.hash} h2`);
    if (!heading) throw new Error(`Missing chapter heading for ${card.hash}`);
    range.selectNodeContents(heading);
    const chapterTitle = range.getBoundingClientRect();
    if (
      chapterTitle.left < 0 ||
      chapterTitle.right > document.documentElement.clientWidth ||
      range.getClientRects().length !== 1
    ) {
      issues.push(`${heading.textContent} chapter title clipped or wrapped`);
    }
  }
  return issues;
}

async function checkLayout(page: Page) {
  const issues = [
    ...(await page.evaluate(inspectCover)),
    ...(await page.locator(".card").evaluateAll(inspectCards)),
  ];
  expect(issues, JSON.stringify(page.viewportSize())).toEqual([]);
}

for (const screen of screens) {
  test.describe(screen.name, () => {
    const { width, height, touch } = screen;
    test.use({ viewport: { width, height }, hasTouch: touch, isMobile: touch });
    for (const colorScheme of ["light", "dark"] as const) {
      test(colorScheme, async ({ page }) => {
        const errors: string[] = [];
        page.on("pageerror", (error) => errors.push(error.message));
        page.on("requestfailed", (request) => errors.push(request.url()));
        page.on("response", (response) => {
          if (response.status() >= 400) errors.push(response.url());
        });
        await page.emulateMedia({ colorScheme });
        await page.goto("/");
        await page.evaluate(() => document.fonts.ready);
        const portrait = width <= height;
        await expect(page.locator(".announcement")).toHaveCSS(
          "font-family",
          portrait ? /^Lexend,/ : /Lexend Tera/,
        );
        const missingFonts = await page.evaluate(
          (portrait) =>
            [...document.fonts]
              .filter((font) => portrait || font.family !== "Lexend")
              .filter((font) => font.status !== "loaded")
              .map((font) => font.family),
          portrait,
        );
        expect(missingFonts).toEqual([]);
        const root = page.locator("html");
        await expect(root).toHaveCSS("color-scheme", colorScheme);
        await checkLayout(page);
        await page.screenshot({ path: `review/${screen.name}-${colorScheme}.png` });

        const cards = page.getByRole("navigation", { name: "Explore Katari" }).getByRole("link");
        const destination = await page.locator("header .primary").getAttribute("href");
        if (!destination) throw new Error("Missing Get Started destination");
        await expect(cards).toHaveCount(4);
        for (const card of await cards.all()) {
          const name = await card.locator("strong").innerText();
          const hash = await card.getAttribute("href");
          if (!hash?.startsWith("#")) throw new Error(`Missing destination for ${name}`);
          await (touch ? card.tap() : card.press("Enter"));
          await expect(page).toHaveURL(`/${hash}`);
          const chapter = page.getByRole("region", { name, exact: true });
          await expect(chapter.getByRole("heading")).toBeInViewport({ ratio: 1 });
          await expect(chapter.getByRole("link", { name: "Get Started" })).toHaveAttribute(
            "href",
            destination,
          );
          const topic = chapter.locator(".topic");
          await expect(topic).toHaveAttribute("href", /^\/docs\/protocol\//);
          await expect(topic.locator("span")).toHaveCSS("text-decoration-line", "underline");
          const story = page.locator(".story");
          await expect(story).toHaveAttribute("data-scene", hash.slice(1));
          const diagram = page.locator(".stage");
          await expect(diagram).toBeInViewport({ ratio: 1 });
          expect(
            await diagram.evaluate((element) => element.getAnimations({ subtree: true }).length),
          ).toBe(0);
          const heading = chapter.getByRole("heading");
          const bounds = await diagram.boundingBox();
          const title = await heading.boundingBox();
          if (!bounds || !title) throw new Error("Missing chapter layout");
          expect(title.x + title.width <= bounds.x || title.y >= bounds.y + bounds.height - 1).toBe(
            true,
          );
          await page.screenshot({
            path: `review/${screen.name}-${hash.slice(1)}-${colorScheme}.png`,
          });
          const back = page.getByRole("link", { name: "Back to top" });
          await (touch ? back.tap() : back.press("Enter"));
          await expect.poll(() => page.evaluate(() => scrollY)).toBe(0);
        }
        const author = page.getByRole("region", { name: /Developed by/ });
        await author.scrollIntoViewIfNeeded();
        await author.locator("img").evaluate((image) => {
          if (!(image instanceof HTMLImageElement)) throw new Error("Missing author portrait");
          return image.decode();
        });
        await author.screenshot({ path: `review/${screen.name}-author-${colorScheme}.png` });
        await page
          .getByRole("contentinfo")
          .screenshot({ path: `review/${screen.name}-footer-${colorScheme}.png` });
        const toggle = page.getByRole("switch", { name: "Dark mode" });
        await expect(toggle).toHaveAttribute("aria-checked", String(colorScheme === "dark"));
        const otherScheme = colorScheme === "light" ? "dark" : "light";
        await page.emulateMedia({ colorScheme: otherScheme });
        await expect(root).toHaveCSS("color-scheme", otherScheme);
        await expect(toggle).toHaveAttribute("aria-checked", String(otherScheme === "dark"));
        await (touch ? toggle.tap() : toggle.press("Space"));
        await expect(root).toHaveCSS("color-scheme", colorScheme);
        await expect(toggle).toHaveAttribute("aria-checked", String(colorScheme === "dark"));
        expect(errors).toEqual([]);
      });
    }
  });
}

test("the announcement opens the v0.2 update", async ({ page }) => {
  await page.goto("/");
  await page.getByRole("link", { name: "v0.2 in development" }).click();
  await expect(page).toHaveURL("/docs#v0.2");
  await expect(page.getByRole("heading", { name: "v0.2", exact: true })).toBeInViewport();
  await expect(page.locator('article a[href="/docs/protocol"]').first()).toBeVisible();
});

test("the cover animation can pause and resume", async ({ page }) => {
  await page.emulateMedia({ reducedMotion: "no-preference" });
  await page.goto("/");
  await expect(page.locator(".shoji use").first()).toBeVisible();
  const pairs = page.locator(".shoji > g > g");
  const panels = pairs.nth(Math.floor((await pairs.count()) / 2)).locator("use");
  const measure = () =>
    panels.evaluateAll(([left, right]) => {
      if (!left || !right) throw new Error("Missing shoji panels");
      const { right: start, top } = left.getBoundingClientRect();
      const { left: end, top: rightTop } = right.getBoundingClientRect();
      return { center: (start + end) / 2, opening: end - start, top, rightTop };
    });
  const start = await measure();
  await expect.poll(async () => (await measure()).center).toBeGreaterThan(start.center);
  const viewport = await page.evaluate(() => ({ width: innerWidth, height: innerHeight }));
  const flowing = await measure();
  await page.mouse.move(100, viewport.height / 2);
  await expect.poll(async () => (await measure()).center).toBeLessThan(flowing.center);
  await expect.poll(async () => (await measure()).opening).toBeLessThan(start.opening / 2);
  await page.mouse.move(viewport.width / 2, 10);
  await expect.poll(async () => (await measure()).top).toBeLessThan(start.top);
  await page.mouse.move(viewport.width / 2, viewport.height - 10);
  await expect.poll(async () => (await measure()).top).toBeGreaterThan(start.top);
  await expect.poll(async () => (await measure()).rightTop).toBeGreaterThan(start.rightTop);
  const displacements = await page.locator(".shoji use").evaluateAll((panels) =>
    panels.map((panel, index) => {
      if (!(panel instanceof SVGUseElement)) throw new Error("Missing panel");
      return panel.transform.baseVal.getItem(0).matrix.f + (index % 2 === 0 ? 79 : 75);
    }),
  );
  expect(Math.min(...displacements)).toBeLessThan(0);
  expect(Math.max(...displacements)).toBeGreaterThan(0);
  await expect.poll(async () => (await measure()).opening).toBeGreaterThan(start.opening);
  await page.getByRole("button", { name: "Pause animation" }).click();
  const paused = await measure();
  await page.mouse.move(200, 300);
  await page.screenshot({ path: "review/paused-cover.png" });
  expect(await measure()).toEqual(paused);
  await page.getByRole("button", { name: "Play animation" }).click();
  await expect.poll(async () => (await measure()).center).toBeGreaterThan(paused.center);
  await page.emulateMedia({ reducedMotion: "reduce" });
  await expect(page.locator(".motion-control")).toBeHidden();
  await expect.poll(async () => (await measure()).center).toBeCloseTo(viewport.width / 2);
});

test("phones omit the shoji in both orientations", async ({ browser }) => {
  const page = await browser.newPage({ hasTouch: true, viewport: { width: 390, height: 844 } });
  await page.goto("/");
  await expect(page.locator(".shoji")).toBeHidden();
  for (const viewport of [
    { width: 844, height: 390 },
    { width: 768, height: 1024 },
  ]) {
    await page.setViewportSize(viewport);
    await expect(page.locator(".shoji")).toBeHidden();
    await expect(page.locator(".shoji use")).toHaveCount(0);
  }
  await page.close();
});

test("the tagline cycles through examples and keeps selected text available to copy", async ({
  page,
  context,
}) => {
  await context.grantPermissions(["clipboard-read", "clipboard-write"]);
  await page.emulateMedia({ reducedMotion: "no-preference" });
  await page.clock.install();
  await page.goto("/");
  const tagline = page.locator(".tagline");
  const prefix = "A programming language and protocol for orchestrating";
  await tagline.hover();
  await page.clock.fastForward(6000);
  await expect(tagline).toHaveText(`${prefix} everything`);
  await page.mouse.move(0, 0);
  await page.clock.fastForward(3200);
  await expect(tagline).toHaveText(`${prefix} everything`);
  await page.clock.fastForward(600);
  await expect(tagline).toHaveText(`${prefix} agents`);

  await tagline.evaluate((element) => document.getSelection()?.selectAllChildren(element));
  await page.keyboard.press("Control+c");
  expect(
    (await page.evaluate(() => navigator.clipboard.readText())).trim().replace(/\s+/g, " "),
  ).toBe(`${prefix} agents`);
  await page.clock.fastForward(3000);
  await expect(tagline).toHaveText(`${prefix} agents`);
  await page.evaluate(
    () =>
      new Promise<void>((resolve) => {
        document.addEventListener("selectionchange", () => resolve(), { once: true });
        document.getSelection()?.removeAllRanges();
      }),
  );

  await page.clock.fastForward(2800);
  await expect(tagline).toHaveText(`${prefix} tasks`);
  await page.getByRole("button", { name: "Pause animation" }).click();
  await page.clock.fastForward(3000);
  await expect(tagline).toHaveText(`${prefix} tasks`);
  for (const { width, height } of [
    { width: 844, height: 390 },
    { width: 320, height: 568 },
    { width: 390, height: 844 },
  ]) {
    await page.setViewportSize({ width, height });
    const word = await tagline.boundingBox();
    const control = await page.locator(".motion-control").boundingBox();
    if (!word || !control) throw new Error("Missing tagline or playback control");
    if (width > height) expect(word.x + word.width).toBeLessThan(control.x);
    else expect(word.y + word.height).toBeLessThan(control.y);
  }
  await page.getByRole("button", { name: "Play animation" }).click();
  for (const word of ["services", "resources", "everything", "agents"]) {
    await page.clock.fastForward(word === "agents" ? 3800 : 2800);
    await expect(tagline).toHaveText(`${prefix} ${word}`);
  }
  await page.emulateMedia({ reducedMotion: "reduce" });
  await expect(tagline).toHaveText(`${prefix} everything`);
  await page.clock.fastForward(6000);
  await expect(tagline).toHaveText(`${prefix} everything`);
});

test("the site shares the header's translucent paper across controls", async ({ page }) => {
  await page.goto("/docs/protocol/revisions");
  const header = page.locator(".guide-header");
  const { fill, blur } = await header.evaluate((element) => {
    const style = getComputedStyle(element);
    return { fill: style.backgroundColor, blur: style.backdropFilter };
  });
  expect(blur).not.toBe("none");
  expect(fill).not.toBe(
    await page.locator("html").evaluate((element) => getComputedStyle(element).backgroundColor),
  );
  for (const control of await page
    .locator(".search-trigger, .copy-button, .protocol-version")
    .all()) {
    await expect(control).toHaveCSS("background-color", fill);
    await expect(control).toHaveCSS("backdrop-filter", blur);
  }
  await page.goto("/");
  for (const control of await page.locator(".card, .actions .button:not(.primary)").all()) {
    await expect(control).toHaveCSS("background-color", fill);
    await expect(control).toHaveCSS("backdrop-filter", blur);
  }
  await expect(page.locator(".actions .primary")).toHaveCSS("backdrop-filter", blur);
});

// WCAG 2.2 relative luminance for the opaque sRGB pairs used by the theme.
function contrast(first: string, second: string) {
  function luminance(color: string) {
    const channels = /^rgb\((\d+), (\d+), (\d+)\)$/.exec(color);
    if (!channels) throw new Error(`Expected opaque sRGB, received ${color}`);
    const linear = (index: number) => {
      const value = Number(channels[index]) / 255;
      return value <= 0.04045 ? value / 12.92 : ((value + 0.055) / 1.055) ** 2.4;
    };
    return 0.2126 * linear(1) + 0.7152 * linear(2) + 0.0722 * linear(3);
  }
  const a = luminance(first);
  const b = luminance(second);
  return (Math.max(a, b) + 0.05) / (Math.min(a, b) + 0.05);
}

test("paper, ink, primary actions and document controls meet AA contrast", async ({ page }) => {
  for (const colorScheme of ["light", "dark"] as const) {
    await page.emulateMedia({ colorScheme });
    await page.goto("/");
    const paper = await page
      .locator("html")
      .evaluate((element) => getComputedStyle(element).backgroundColor);
    const ink = await page
      .locator(".tagline")
      .evaluate((element) => getComputedStyle(element).color);
    const quiet = await page
      .locator(".author .separator")
      .evaluate((element) => getComputedStyle(element).color);
    expect(contrast(ink, paper)).toBeGreaterThanOrEqual(4.5);
    expect(contrast(quiet, paper)).toBeGreaterThanOrEqual(4.5);
    const onFill = await page
      .locator("footer")
      .evaluate((element) => getComputedStyle(element).color);
    expect(contrast(onFill, ink)).toBeGreaterThanOrEqual(4.5);
    const actions = page.getByRole("link", { name: "Get Started", exact: true });
    await expect(actions).toHaveCount(1 + (await page.locator(".chapter").count()));
    for (const action of await actions.all()) {
      async function checkColors() {
        await expect(action).toHaveCSS("color", onFill);
        await expect(action.locator("svg")).toHaveCSS("color", onFill);
        const fill = await action.evaluate((element, background) => {
          const context = document.createElement("canvas").getContext("2d");
          if (!context) throw new Error("Missing canvas context");
          for (const layer of [background, getComputedStyle(element).backgroundColor]) {
            context.fillStyle = layer;
            context.fillRect(0, 0, 1, 1);
          }
          const [red, green, blue] = context.getImageData(0, 0, 1, 1).data;
          return `rgb(${red}, ${green}, ${blue})`;
        }, paper);
        expect(contrast(onFill, fill)).toBeGreaterThanOrEqual(4.5);
        return fill;
      }

      await page.mouse.move(0, 0);
      const resting = await checkColors();
      await action.hover();
      expect(await checkColors()).not.toBe(resting);
    }

    const chevron = await page
      .locator(".card .down")
      .first()
      .evaluate((element) => getComputedStyle(element).color);
    expect(contrast(chevron, paper)).toBeGreaterThanOrEqual(3);
    await page.keyboard.press("Tab");
    await expect(actions.first()).toHaveCSS("outline-style", "solid");
    const focus = await page
      .locator(".actions .primary:focus-visible")
      .evaluate((element) => getComputedStyle(element).outlineColor);
    expect(contrast(focus, paper)).toBeGreaterThanOrEqual(3);

    await page.goto("/docs/protocol/revisions");
    const caption = await page
      .locator(".page-title + p")
      .evaluate((element) => getComputedStyle(element).color);
    const code = await page
      .locator(".code-block")
      .first()
      .evaluate((element) => getComputedStyle(element).backgroundColor);
    const border = await page
      .locator(".protocol-version")
      .evaluate((element) => getComputedStyle(element).borderTopColor);
    expect(contrast(caption, paper)).toBeGreaterThanOrEqual(4.5);
    expect(contrast(ink, code)).toBeGreaterThanOrEqual(4.5);
    expect(contrast(caption, code)).toBeGreaterThanOrEqual(4.5);
    expect(contrast(border, paper)).toBeGreaterThanOrEqual(3);
  }
});

test("the footer theme choice persists across pages and reloads", async ({ page }) => {
  await page.emulateMedia({ colorScheme: "light" });
  await page.goto("/");
  const root = page.locator("html");
  const toggle = page.getByRole("switch", { name: "Dark mode" });
  await toggle.click();
  await expect(root).toHaveCSS("background-color", "rgb(33, 33, 37)");
  await page.goto("/docs/protocol");
  await expect(root).toHaveCSS("color-scheme", "dark");
  await page.goto("/");
  await expect(toggle).toBeChecked();
  await toggle.press("Enter");
  await page.emulateMedia({ colorScheme: "dark" });
  await page.reload();
  await expect(root).toHaveCSS("color-scheme", "light");
  await expect(toggle).not.toBeChecked();
});

test("responsive boundaries", async ({ page }) => {
  await page.goto("/");
  await page.evaluate(() => document.fonts.ready);
  for (const [width, height] of additionalScreens) {
    await page.setViewportSize({ width, height });
    await checkLayout(page);
  }
});

test("hiding browser controls keeps the phone layout in place", async ({ browser }) => {
  const width = 390;
  const height = 744;
  const controls = 100;
  const page = await browser.newPage({ isMobile: true, viewport: { width, height } });
  await page.goto("/");
  await page.evaluate(() => document.fonts.ready);
  const positions = () =>
    page
      .locator(".cover, .brand .mark, .wordmark, .tagline, .actions, .card")
      .evaluateAll((elements) =>
        elements.map((element) => element.getBoundingClientRect().toJSON()),
      );
  const before = await positions();
  const session = await page.context().newCDPSession(page);
  await page.setViewportSize({ width, height: height + controls });
  await session.send("Emulation.setSmallViewportHeightDifferenceOverride", {
    difference: controls,
  });
  expect(await page.evaluate(() => innerHeight)).toBe(height + controls);
  expect(await positions()).toEqual(before);
  await page.close();
});

async function expectChange(page: Page, previous: string, current: string) {
  for (const group of [".inputs", ".worker"]) {
    const arrow = page.locator(`${group} .change`);
    await expect(arrow).toHaveCSS("opacity", "1");
    const oldShape = page.locator(`${group} .${previous}`);
    const newShape = page.locator(`${group} .${current}`);
    await expect(newShape).toHaveCSS("opacity", "1");
    const opacity = await oldShape.evaluate((element) => Number(getComputedStyle(element).opacity));
    expect(opacity).toBeGreaterThan(0);
    expect(opacity).toBeLessThan(1);
    const before = await oldShape.boundingBox();
    const after = await newShape.boundingBox();
    if (!before || !after) throw new Error("Missing change in diagram");
    expect(before.x + before.width).toBeLessThan(after.x);
  }
}

test("returning from Documents keeps the diagram outlines visible on narrow screens", async ({
  page,
}) => {
  await page.setViewportSize({ width: 960, height: 800 });
  await page.goto("/");
  await page.locator(".actions").getByRole("link", { name: "Documents" }).click();
  await page.locator(".guide-logo").click();
  await page
    .locator("#declarative")
    .evaluate((section) => section.scrollIntoView({ behavior: "instant" }));
  await expect(page.locator(".story")).toHaveAttribute("data-scene", "declarative");
  await expect(page.locator(".graph .symbol > path:not(.guides):visible")).toHaveCount(6);
});

test("the author knots replay on re-entry and respect reduced motion", async ({ page }) => {
  await page.emulateMedia({ reducedMotion: "no-preference" });
  await page.setViewportSize({ width: 1920, height: 1080 });
  await page.goto("/");
  const portrait = page.locator(".author-portrait");
  for (let visit = 0; visit < 2; visit++) {
    await page.evaluate(() => window.scrollTo({ top: 0, behavior: "instant" }));
    await expect(portrait.locator("svg").first()).toBeHidden();
    await portrait.evaluate((element) =>
      element.scrollIntoView({ block: "center", behavior: "instant" }),
    );
    await expect(portrait.locator("svg").first()).toBeVisible();
    await expect(portrait.locator("path").first()).toHaveCSS("animation-name", "tie-knot");
  }
  await portrait.evaluate(async (element) => {
    await Promise.all(
      element.getAnimations({ subtree: true }).map((animation) => animation.finished),
    );
  });
  const solid = await portrait
    .locator("path")
    .evaluateAll((paths) =>
      paths.every((path) => getComputedStyle(path).strokeDasharray === "none"),
    );
  expect(solid).toBe(true);
  await page.emulateMedia({ reducedMotion: "reduce" });
  await expect(portrait.locator("path").first()).toHaveCSS("animation-name", "none");
});

test("the pinned diagram covers the full width as chapter headings scroll behind it", async ({
  page,
}) => {
  await page.setViewportSize({ width: 482, height: 797 });
  await page.goto("/#persistent");
  await page.evaluate(() => document.fonts.ready);
  const bounds = await page.evaluate(() => {
    const stage = document.querySelector(".stage");
    const heading = document.querySelector("#persistent-title");
    if (!stage || !heading) throw new Error("Missing diagram or heading");
    const bottom = stage.getBoundingClientRect().bottom;
    const title = heading.getBoundingClientRect();
    window.scrollBy({ top: title.top + title.height / 2 - bottom, behavior: "instant" });
    const frame = stage.getBoundingClientRect();
    const overlap = heading.getBoundingClientRect();
    return {
      left: frame.left,
      right: frame.right,
      width: document.documentElement.clientWidth,
      covered: stage.contains(document.elementFromPoint(overlap.left + 1, overlap.top + 1)),
    };
  });
  expect(bounds.left).toBeCloseTo(0, 1);
  expect(bounds.right).toBeCloseTo(bounds.width, 1);
  expect(bounds.covered).toBe(true);
});

test("the mobile diagram scrolls away just above the final heading", async ({ page }) => {
  await page.setViewportSize({ width: 482, height: 797 });
  await page.goto("/#distributed");
  await page.evaluate(() => document.fonts.ready);
  const measure = () =>
    page.evaluate(() => {
      const stage = document.querySelector(".stage")?.getBoundingClientRect();
      const heading = document.querySelector("#distributed-title")?.getBoundingClientRect();
      if (!stage || !heading) throw new Error("Missing diagram or heading");
      return { top: stage.top, gap: heading.top - stage.bottom };
    });
  const start = await measure();
  expect(start.top).toBeCloseTo(0, 0);
  expect(start.gap).toBeGreaterThan(0);
  await page.evaluate(() => window.scrollBy({ top: 120, behavior: "instant" }));
  const moved = await measure();
  expect(moved.top).toBeCloseTo(start.top - 120, 0);
  expect(moved.gap).toBeCloseTo(start.gap, 0);
});

test("the middle branch stays anchored when scrolling back to Declarative", async ({ page }) => {
  await page.emulateMedia({ reducedMotion: "no-preference" });
  await page.goto("/");
  const branch = page.locator(".tree path:nth-child(2)");
  await page
    .locator("#reactive")
    .evaluate((section) => section.scrollIntoView({ behavior: "instant" }));
  await expect(page.locator(".story")).toHaveAttribute("data-scene", "reactive");
  await branch.evaluate(async (element) => {
    await Promise.all(element.getAnimations().map((animation) => animation.finished));
  });
  await page
    .locator("#declarative")
    .evaluate((section) => section.scrollIntoView({ behavior: "instant" }));
  await expect(page.locator(".story")).toHaveAttribute("data-scene", "declarative");
  const offsets = await branch.evaluate((element) => {
    const parent = document.querySelector(".parent-node");
    const animation = element
      .getAnimations()
      .find((item) => item instanceof CSSTransition && item.transitionProperty === "transform");
    if (
      !(element instanceof SVGPathElement) ||
      !(parent instanceof SVGRectElement) ||
      !animation?.effect
    )
      throw new Error("Missing branch transition");
    animation.pause();
    const duration = animation.effect.getComputedTiming().activeDuration;
    return Array.from({ length: 8 }, (_, step) => {
      animation.currentTime = (Number(duration) * step) / 8;
      return (
        element.getBoundingClientRect().left -
        (parent.getBoundingClientRect().left + parent.getBoundingClientRect().width / 2)
      );
    });
  });
  for (const offset of offsets) expect(Math.abs(offset)).toBeLessThan(1);
});

test("history restores the diagram and the direction of change", async ({ page }) => {
  await page.goto("/");
  const story = page.locator(".story");
  await page.locator('.card[href="#reactive"]').click();
  await expect(story).toHaveAttribute("data-scene", "reactive");
  await expectChange(page, "triangle", "diamond");
  await page.evaluate(() => {
    location.hash = "persistent";
  });
  await expect(story).toHaveAttribute("data-scene", "persistent");
  await page.goBack();
  await expect(story).toHaveAttribute("data-scene", "reactive");
  await expectChange(page, "diamond", "triangle");
  await page.goForward();
  await expect(story).toHaveAttribute("data-scene", "persistent");
});

test("scrolling moves the text freely and updates the same pinned graph in both directions", async ({
  page,
}) => {
  await page.emulateMedia({ reducedMotion: "no-preference" });
  await page.goto("/");
  await page.evaluate(() => document.fonts.ready);
  const story = page.locator(".story");
  const graph = page.locator(".graph");
  const goTo = async (id: string) => {
    await page
      .locator(`#${id}`)
      .evaluate((section) => section.scrollIntoView({ behavior: "instant" }));
    await expect(story).toHaveAttribute("data-scene", id);
  };
  await goTo("declarative");
  const start = await graph.boundingBox();
  const heading = page.locator("#declarative h2");
  const before = await heading.evaluate((element) => element.getBoundingClientRect().top);
  await page.mouse.wheel(0, 117);
  await expect
    .poll(() => heading.evaluate((element) => element.getBoundingClientRect().top))
    .toBeCloseTo(before - 117, 0);
  expect(await graph.boundingBox()).toEqual(start);
  await goTo("reactive");
  await expectChange(page, "triangle", "diamond");
  await goTo("persistent");
  await expect(page.locator(".timeline")).toHaveCSS("opacity", "1");
  await goTo("distributed");
  await expect(graph.locator(".network")).toHaveCSS("opacity", "1");
  await expect(graph.locator(".network line")).toHaveCount(3);
  await expect(graph.locator("text")).toHaveCount(0);
  await goTo("persistent");
  await expect(page.locator(".timeline")).toHaveCSS("opacity", "1");
  await goTo("reactive");
  await expectChange(page, "diamond", "triangle");
  expect(await graph.boundingBox()).toEqual(start);
  expect(new URL(page.url()).hash).toBe("");
});

test("chapter links open the matching protocol chapter without moving the original diagram", async ({
  page,
}) => {
  await page.goto("/");
  for (const link of await page.locator(".chapter .topic").all()) {
    const topic = await link.innerText();
    const destination = await link.getAttribute("href");
    if (!destination) throw new Error("Missing chapter link");
    const hash = `#${await link.locator("..").getAttribute("id")}`;
    await page.locator(`.card[href="${hash}"]`).click();
    const before = await page.evaluate(() => scrollY);
    const popup = page.waitForEvent("popup");
    await link.click();
    const guide = await popup;
    await expect(guide).toHaveURL(destination);
    await expect(guide.getByRole("heading", { name: topic, exact: true })).toBeInViewport({
      ratio: 1,
    });
    await guide.close();
    expect(await page.evaluate(() => scrollY)).toBe(before);
  }
});

test("the protocol guide switches languages and links to the specification", async ({ page }) => {
  await page.goto("/");
  await page.getByRole("contentinfo").getByRole("link", { name: "Protocol" }).click();
  const titles = [];
  for (const [language, label] of [
    ["en", "English"],
    ["ja", "日本語"],
  ] as const) {
    await page.getByRole("link", { name: label }).click();
    await expect(page.getByRole("main")).toHaveAttribute("lang", language);
    await expect(page.getByRole("link", { name: label })).toHaveAttribute("aria-current", "page");
    const version = page.getByRole("combobox", {
      name: language === "ja" ? "プロトコルのバージョン" : "Protocol version",
    });
    await expect(version).toHaveValue("1");
    await expect(version.getByRole("option", { selected: true })).toHaveText("kv 1");
    const article = page.getByRole("article");
    await expect(article.getByRole("heading", { level: 1 })).toHaveText("Katari Protocol");
    await expect(article.locator("code")).toContainText([
      "instance/init",
      "instance/revise",
      "instance/report",
      "sink/emit",
      "instance/dispose",
    ]);
    await expect(article.getByRole("link", { name: "JSON Schema" })).toHaveAttribute(
      "href",
      /\/spec\/schema\/katari-protocol\.schema\.json$/,
    );
    const positions = [];
    for (const width of [1440, 390]) {
      await page.setViewportSize({ width, height: 900 });
      await page.evaluate(() => document.fonts.ready);
      const sidebar = await page.locator(".guide-index").boundingBox();
      const selector = await version.boundingBox();
      const languages = await page.locator(".languages").boundingBox();
      if (!sidebar || !selector || !languages)
        throw new Error("Missing sidebar, version or language");
      expect(selector.x).toBeCloseTo(sidebar.x, 1);
      expect(selector.width).toBeCloseTo(sidebar.width, 1);
      expect(selector.y + selector.height).toBeLessThanOrEqual(languages.y);
      positions.push(
        await article.locator("h1").evaluate((title) => {
          const text = document.createRange();
          text.selectNodeContents(title);
          return text.getBoundingClientRect().toJSON();
        }),
      );
      expect(await page.evaluate(() => document.documentElement.scrollWidth)).toBe(width);
      await page.screenshot({ path: `review/protocol-${language}-${width}.png`, fullPage: true });
      await version.click();
      const option = version.getByRole("option", { selected: true });
      await expect(option).toBeVisible();
      const bounds = await option.boundingBox();
      if (!bounds) throw new Error("Missing protocol version menu");
      expect(bounds.x - selector.x).toBeCloseTo(1, 1);
      expect(bounds.width).toBeCloseTo(selector.width - 2, 1);
      await page.screenshot({ path: `review/versions-${language}-${width}.png` });
      await page.keyboard.press("Escape");
      await expect(version).toBeFocused();
    }
    titles.push(positions);
  }
  expect(titles[1]).toEqual(titles[0]);
  await page.getByRole("link", { name: "English" }).click();
  await expect(page).toHaveURL("/docs/protocol");
});

test("Documents navigation, localized search and theme", async ({ page }) => {
  await page.goto("/");
  await expect(page.locator(".tagline")).toHaveCSS("font-family", /Lexend Peta/);
  await page.locator(".actions").getByRole("link", { name: "Documents" }).click();
  await expect(page).toHaveURL("/docs");
  const footer = page.getByRole("contentinfo");
  await expect(footer).toBeVisible();
  await expect(page.getByRole("combobox")).toHaveCount(0);
  const header = page.getByRole("banner");
  await expect(header.getByRole("link", { name: "Packages" })).toHaveAttribute("href", "/packages");
  const trigger = header.getByRole("button", { name: "Search docs" });
  await trigger.click();
  await expect(page.getByRole("searchbox", { name: "Search docs" })).toBeFocused();
  await page.getByRole("button", { name: "Close" }).click();
  await expect(trigger).toBeFocused();
  await header.getByRole("link", { name: "Reference" }).click();
  await page
    .locator("article")
    .getByRole("link", { name: /Katari Protocol/ })
    .click();
  await expect(page).toHaveURL("/docs/protocol");
  await expect(page.locator("h1")).toHaveText("Katari Protocol");
  await page.getByRole("navigation", { name: "Chapters" }).getByText("Revisions").click();
  await expect(page).toHaveURL("/docs/protocol/revisions");
  await page.getByRole("link", { name: "日本語" }).click();
  await expect(page).toHaveURL("/docs/protocol/ja/revisions");
  await page.keyboard.press("Control+k");
  const search = page.getByRole("searchbox");
  await expect(search).toBeFocused();
  await search.fill("not-a-real-method");
  await expect(page.getByRole("dialog").getByRole("status")).toContainText(
    "該当するページがありません",
  );
  await search.fill("grant/derive");
  await expect(page.getByRole("dialog").getByRole("link")).toHaveCount(1);
  await page.screenshot({ path: "review/search-ja.png" });
  await search.press("ArrowDown");
  await page.keyboard.press("Enter");
  await expect(page).toHaveURL("/docs/protocol/ja/grants");
  await expect(page.getByRole("dialog")).toBeHidden();
  await header.getByRole("link", { name: "Reference" }).click();
  await page
    .locator("article")
    .getByRole("link", { name: /Katari Protocol/ })
    .click();
  await expect(page).toHaveURL("/docs/protocol/ja");
  await page.setViewportSize({ width: 320, height: 640 });
  const logo = await header.locator(".mark").boundingBox();
  expect(logo).toMatchObject({ y: 8, width: 28, height: 28 });
  await header.getByRole("switch").click();
  await expect(page.locator("html")).toHaveCSS("color-scheme", "dark");
  const footerTheme = footer.getByRole("switch");
  await expect(footerTheme).toBeChecked();
  await expect(footer.getByRole("link", { name: "Protocol" })).toHaveAttribute(
    "href",
    "/docs/protocol/ja",
  );
  await footer.screenshot({ path: "review/phone-protocol-footer.png" });
  await footerTheme.click();
  await expect(header.getByRole("switch")).not.toBeChecked();
  await footerTheme.click();
  await footer.getByRole("link", { name: "Back to top" }).click();
  await expect.poll(() => page.evaluate(() => window.scrollY)).toBe(0);
  await page.getByText("目次", { exact: true }).click();
  const chapters = page.getByRole("navigation", { name: "章一覧" });
  await expect(chapters.locator('a[href^="/docs/protocol/"]')).toHaveCount(6);
  await page.screenshot({ path: "review/phone-chapters-ja.png" });
  await chapters.getByText("Sink とイベント").click();
  await expect(page).toHaveURL("/docs/protocol/ja/events");
  await header.getByRole("button", { name: "ドキュメントを検索" }).click();
  await search.fill("下書き");
  await expect(page.getByRole("dialog").getByText("下書き", { exact: true }).first()).toBeVisible();
  await search.press("Escape");
  await expect(page.getByRole("dialog")).toBeHidden();
  await header.getByRole("link", { name: "Katari" }).click();
  await expect(page).toHaveURL("/");
});

test("the documentation header aligns with the content across responsive layouts", async ({
  page,
}) => {
  await page.goto("/docs/protocol/ja");
  await page.evaluate(() => document.fonts.ready);
  for (const width of [
    280, 320, 390, 544, 545, 720, 768, 800, 801, 1024, 1120, 1121, 1440, 1536, 1920, 2560,
  ]) {
    await page.setViewportSize({ width, height: 900 });
    const logo = await page.locator(".guide-logo .mark").boundingBox();
    const index = await page.locator(".guide-index").boundingBox();
    const toggle = await page.getByRole("banner").getByRole("switch").boundingBox();
    const right =
      (await page.locator(".outline").boundingBox()) ??
      (await page.getByRole("main").boundingBox());
    if (!logo || !index || !toggle || !right) throw new Error("Missing documentation navigation");
    expect(logo.x).toBeCloseTo(index.x, 1);
    expect(toggle.x + toggle.width).toBeCloseTo(right.x + right.width, 1);
  }
  await page.screenshot({ path: "review/wide-protocol-ja.png" });
  await page.evaluate(() => window.scrollTo({ top: 160, behavior: "instant" }));
  await expect(page.getByRole("banner")).toBeInViewport({ ratio: 1 });
  await page.screenshot({ path: "review/scrolled-protocol-ja.png" });
});

test("copy the Markdown page or just the code", async ({ page, context }) => {
  await context.grantPermissions(["clipboard-write", "clipboard-read"]);
  await page.goto("/docs/protocol/revisions");
  const header = page.getByRole("banner");
  await expect(header.locator("nav a")).toHaveText(["Docs", "Examples", "Reference", "Packages"]);
  await expect(header.locator("kbd")).toHaveText(/^(Ctrl \+ K|⌘ K)$/);
  const copyPage = page.getByRole("button", { name: "Copy page as Markdown" });
  await copyPage.click();
  await expect(copyPage.getByRole("status")).toHaveText("Copied");
  const markdown = await readFile("../spec/protocol-revisions.md", "utf8");
  const article = await page.evaluate(() => navigator.clipboard.readText());
  expect(article).toContain("Katari v0.2");
  expect(article).toContain(page.url());
  expect(article).toContain(markdown.split("\n")[0]);
  expect(article).toBe(
    await (await page.request.get("/markdown/v0.2/docs/protocol/revisions.md")).text(),
  );
  const block = page.locator(".code-block");
  const copyCode = block.getByRole("button", { name: "Copy code" });
  await expect(copyCode).toHaveCSS("opacity", "0");
  await block.hover();
  await expect(copyCode).toHaveCSS("opacity", "1");
  await block.screenshot({ path: "review/copy-code.png" });
  await page.mouse.move(0, 0);
  await copyCode.focus();
  await expect(copyCode).toHaveCSS("opacity", "1");
  await copyCode.press("Enter");
  await expect(copyCode.getByRole("status")).toHaveText("Copied");
  const copied = await page.evaluate(() => navigator.clipboard.readText());
  expect(copied).toBe(markdown.split("```json\n")[1]?.split("\n```")[0]);
});

test("touch devices expose code copy and report denied access", async ({ browser }) => {
  const page = await browser.newPage({ hasTouch: true, viewport: { width: 390, height: 844 } });
  try {
    await page.goto("/docs/protocol/ja/revisions");
    await page.evaluate(() => {
      Object.defineProperty(navigator, "clipboard", {
        value: {
          writeText: async () => {
            throw new DOMException("Denied", "NotAllowedError");
          },
        },
      });
    });
    const block = page.locator(".code-block");
    const copy = block.getByRole("button", { name: "コードをコピー" });
    await expect(copy).toHaveCSS("opacity", "1");
    expect(await block.evaluate((element) => element.scrollWidth <= element.clientWidth)).toBe(
      true,
    );
    await copy.tap();
    await expect(copy.getByRole("status")).toHaveText("コピーできませんでした");
    await block.screenshot({ path: "review/phone-copy-error.png" });
  } finally {
    await page.close();
  }
});

test("short documents keep the footer at the bottom and the heading near the header", async ({
  page,
}) => {
  await page.goto("/docs");
  await page.evaluate(() => document.fonts.ready);
  await page.setViewportSize({ width: 1440, height: 1600 });
  const footer = await page.getByRole("contentinfo").boundingBox();
  const header = await page.getByRole("banner").boundingBox();
  const main = await page.getByRole("main").boundingBox();
  if (!footer || !header || !main) throw new Error("Missing document layout");
  expect(footer.y + footer.height).toBeCloseTo(1600, 1);
  expect(main.y - header.height).toBeLessThanOrEqual(32);
  await page.setViewportSize({ width: 280, height: 720 });
  expect(await page.evaluate(() => document.documentElement.scrollWidth)).toBe(280);
});

test("project cards, AI context and package APIs share a localized path", async ({
  page,
  context,
}) => {
  await context.grantPermissions(["clipboard-write", "clipboard-read"]);
  await page.goto("/docs/ja");
  async function openCard(href: string) {
    await page.locator(`.doc-card[href="${href}"]`).click();
    await expect(page).toHaveURL(href);
  }
  await openCard("/examples/ja");
  await openCard("/examples/ja/slack-bot");
  const next = page.locator('a[rel="next"]');
  await expect(page.locator(".doc-card")).toHaveCount(0);
  await next.click();
  await expect(page).toHaveURL("/examples/ja/slack-bot/hello");
  await next.click();
  await expect(page).toHaveURL("/examples/ja/slack-bot/chat");
  await expect(page.locator(".doc-card")).toHaveCount(0);
  await page.locator('a[rel="next"]').click();
  await expect(page).toHaveURL("/examples/ja/slack-bot/agents");
  await page.locator('.pagination a[href="/examples/ja/slack-bot/watch"]').click();
  await expect(page).toHaveURL("/examples/ja/slack-bot/watch");
  await page.getByRole("button", { name: "ページをMarkdownでコピー" }).click();
  const text = await page.evaluate(() => navigator.clipboard.readText());
  expect(text).toContain(page.url());
  expect(text).toContain("構成見本");
  expect(text).toContain("/markdown/v0.2/packages/ja/slack.md");
  await page.locator('article a[href="/packages/ja/slack"]').click();
  await expect(page).toHaveURL("/packages/ja/slack");
  await page.locator('a[rel="next"]').click();
  await expect(page).toHaveURL("/packages/ja/slack/api");
  await page.getByRole("link", { name: "English" }).click();
  await expect(page).toHaveURL("/packages/slack/api");
});

test("AI readers use the same versioned pages and distinguish previews from drafts", async ({
  request,
}) => {
  const index = await (await request.get("/llms.txt?lang=ja")).text();
  expect(index).toContain("/markdown/v0.2/docs/protocol/ja/events.md");
  const path = "/examples/ja/slack-bot/watch";
  const article = await (await request.get(`/markdown/v0.2${path}.md`)).text();
  expect(article).toContain("構成見本");
  expect(await (await request.get("/llms-full.txt?lang=ja")).text()).toContain(article);
  expect((await request.get("/markdown/v0.2/nonexistent.md")).status()).toBe(404);
  const call = async (method: string, params: object = {}) => {
    const response = await request.post("/mcp", {
      data: { jsonrpc: "2.0", id: 1, method, params },
    });
    expect(response.ok()).toBe(true);
    return response.json();
  };
  expect((await call("initialize", { protocolVersion: "2025-06-18" })).result.protocolVersion).toBe(
    "2025-06-18",
  );
  expect((await call("tools/list")).result.tools).toHaveLength(4);
  const search = await call("tools/call", {
    name: "search_docs",
    arguments: { language: "ja", query: "監視対象" },
  });
  expect(search.result.content[0].text).toContain(path);
  const read = await call("tools/call", { name: "read_page", arguments: { path } });
  expect(read.result.content[0].text).toBe(article);
  const invalid = await call("tools/call", {
    name: "read_page",
    arguments: { path: "https://example.com" },
  });
  expect(invalid.error.code).toBe(-32602);
  expect(
    (await request.post("/mcp", { headers: { origin: "https://example.com" }, data: {} })).status(),
  ).toBe(403);
});
test("a section keeps its chapters when following a deep link", async ({ page }) => {
  await page.setViewportSize({ width: 1280, height: 740 });
  for (const [start, destination] of [
    ["/docs/ja", "/docs/ja/project/support"],
    ["/examples", "/examples/slack-bot/watch"],
    ["/docs/ja/reference", "/docs/protocol/ja/events"],
  ] as const) {
    await page.goto(start);
    const links = page.locator(".desktop-index .chapter-list a");
    const paths = () =>
      links.evaluateAll((items) => items.map((item) => item.getAttribute("href")));
    const before = await paths();
    const target = page.locator(`.desktop-index a[href="${destination}"]`);
    await page.evaluate(() => document.fonts.ready);
    await target.scrollIntoViewIfNeeded();
    const beforeClick = await target.boundingBox();
    await target.click();
    await expect(page).toHaveURL(destination);
    await expect(target).toHaveAttribute("aria-current", "page");
    await expect(target).toBeInViewport();
    expect(await paths()).toEqual(before);
    expect(await target.boundingBox()).toEqual(beforeClick);
  }
});

test("registry separates publishers, searches and survives failed updates", async ({ page }) => {
  await page.route("**/api/registry", (route) =>
    route.fulfill({
      json: {
        compiler: "0.1.7",
        name: "snapshot-2026-12-28-a8278014",
        entries: [
          { id: "slack", version: "1.0.0", repository: "https://github.com/katari-lang/slack" },
          {
            id: "report",
            version: "1.2.0",
            repository: "https://github.com/katari-lang-tools/report",
          },
        ],
      },
    }),
  );
  await page.goto("/packages/ja");
  await expect(page.locator(".guide-index, .outline")).toHaveCount(0);
  await expect(page.getByRole("region", { name: "公式" }).getByRole("link")).toHaveCount(1);
  await expect(page.getByRole("region", { name: "公式" }).getByRole("link")).toContainText("slack");
  await expect(page.getByRole("region", { name: "コミュニティ" }).getByRole("link")).toContainText(
    "report",
  );
  await page.getByRole("searchbox").fill("REPORT");
  await expect(page.locator(".package-entry")).toHaveCount(1);
  await expect(page.locator(".package-entry")).toContainText("report");
  await page.route("**/api/registry", (route) => route.fulfill({ status: 503 }));
  await page.setViewportSize({ width: 390, height: 844 });
  await page.goto("/packages");
  await expect(page.locator(".directory-source")).toContainText("Showing saved snapshot");
  await expect(page.locator(".package-entry").first()).toBeVisible();
  await expect(page.getByRole("region", { name: "Community" })).toContainText("No packages");
  expect(await page.evaluate(() => document.documentElement.scrollWidth)).toBe(390);
  await page.screenshot({ path: "review/phone-packages.png" });
  await page.locator('.directory-preview a[href="/packages/slack"]').click();
  await expect(page).toHaveURL("/packages/slack");
});

test("copy options share Markdown locally and link to MCP setup", async ({ page, context }) => {
  await context.grantPermissions(["clipboard-write", "clipboard-read"]);
  await page.goto("/docs/ja/install");
  const toggle = page.getByRole("button", { name: "コピーと共有のオプション" });
  await toggle.click();
  await expect(page.getByRole("link", { name: "Markdown を表示" })).toHaveAttribute(
    "href",
    "/markdown/v0.2/docs/ja/install.md",
  );
  await page.keyboard.press("Escape");
  await expect(toggle).toBeFocused();
  await expect(toggle).toHaveAttribute("aria-expanded", "false");
  await page.evaluate(() => {
    Object.defineProperty(window, "open", {
      value: () => ({
        location: {
          replace: (address: string) => {
            document.body.dataset.destination = address;
          },
        },
      }),
    });
  });
  for (const [provider, address] of [
    ["ChatGPT", "https://chatgpt.com/"],
    ["Claude", "https://claude.ai/new"],
  ] as const) {
    await toggle.click();
    await page.getByRole("button", { name: `コピーして ${provider} を開く` }).click();
    await expect(page.locator("body")).toHaveAttribute("data-destination", address);
    expect(await page.evaluate(() => navigator.clipboard.readText())).toContain(page.url());
  }
  await toggle.click();
  await page.getByRole("link", { name: "MCP の接続方法" }).click();
  await expect(page.locator("h2[id='mcp-で調べる']")).toBeInViewport();
});

test("example steps have one reading order and supporting links in the text", async ({ page }) => {
  await page.goto("/examples/slack-bot/hello");
  const main = page.getByRole("main");
  await expect(main.locator(".doc-card, .guide-sources")).toHaveCount(0);
  await expect(main.locator("article p a")).toHaveText(["installation guide", "Slack package"]);
  const previous = main.locator('a[rel="prev"]');
  const next = main.locator('a[rel="next"]');
  await expect(previous).toHaveAttribute("href", "/examples/slack-bot");
  await expect(next).toHaveAttribute("href", "/examples/slack-bot/chat");
  await main.locator(".copy-toggle").click();
  await expect(main.locator(".copy-options p")).toHaveCount(0);
  await page.keyboard.press("Escape");
  await page.setViewportSize({ width: 320, height: 740 });
  for (const [step, number] of [
    ["chat", "02"],
    ["agents", "03"],
    ["watch", "04"],
    ["standup", "05"],
  ] as const) {
    const from = new URL(page.url()).pathname;
    await expect(next).toContainText(number);
    await next.getByText("Next →").click();
    await expect(page).toHaveURL(`/examples/slack-bot/${step}`);
    await expect(previous).toHaveAttribute("href", from);
    expect(await page.evaluate(() => document.documentElement.scrollWidth)).toBe(320);
  }
  await expect(next).toHaveCount(0);
  await expect(main.getByRole("heading", { name: "Where to go next" })).toBeVisible();
  await expect(main.locator('.doc-card[href="/docs/deploy"]')).toBeVisible();
  await main.locator('.doc-card[href="/examples/release-watch"]').click();
  await expect(page).toHaveURL("/examples/release-watch");
  await expect(previous).toHaveCount(0);
  await expect(next).toHaveAttribute("href", "/examples/release-watch/local");
});

test("reading suggestions are independent of the sidebar order", async ({ page }) => {
  await page.goto("/docs/ja/why-katari");
  const cards = page.locator(".doc-card");
  await expect(page.locator('.pagination [rel="next"]')).toHaveAttribute(
    "href",
    "/docs/ja/install",
  );
  await expect(cards.locator("strong")).toHaveText(["実行の仕組み", "作例一覧"]);
  await cards.first().click();
  await expect(page).toHaveURL("/docs/ja/concepts");
  await expect(cards).toHaveCount(0);
  await expect(page.locator('.pagination [rel="next"]')).toHaveAttribute(
    "href",
    "/docs/ja/concepts/dependencies",
  );
  await page.goto("/examples/ja/inbox-butler");
  await expect(page.locator(".pagination")).toHaveCount(0);
  await expect(cards).toHaveCount(2);
  const markdown = await (
    await page.request.get("/markdown/v0.2/examples/ja/inbox-butler.md")
  ).text();
  expect(markdown).toContain("## 次に読む");
  expect(markdown).toContain("/examples/ja/slack-bot)");
  expect(markdown).not.toMatch(/^(前へ|次へ) ·/m);
});

test("pagination stays inside the current sidebar group", async ({ page }) => {
  for (const path of [
    "/docs",
    "/docs/reading-katari",
    "/docs/concepts",
    "/docs/concepts/permissions",
    "/docs/deploy/operate",
    "/docs/troubleshooting",
    "/examples",
    "/examples/slack-bot",
    "/examples/slack-bot/standup",
    "/examples/ja/inbox-butler",
    "/docs/ja/reference",
    "/docs/ja/sdk/typescript",
    "/docs/protocol",
    "/docs/protocol/lifetimes",
    "/packages/ja/publishing",
  ]) {
    await page.goto(path);
    const paths = await page
      .locator('.desktop-index .chapter-list > div:has([aria-current="page"]) a')
      .evaluateAll((links) => links.map((link) => link.getAttribute("href")));
    const index = paths.indexOf(path);
    expect(index).toBeGreaterThanOrEqual(0);
    for (const [direction, neighbor] of [
      ["prev", paths[index - 1]],
      ["next", paths[index + 1]],
    ] as const) {
      const link = page.locator(`.pagination a[rel="${direction}"]`);
      if (neighbor) await expect(link).toHaveAttribute("href", neighbor);
      else await expect(link).toHaveCount(0);
    }
  }
});

test("the footer stays at the document edge after navigating to shorter articles", async ({
  page,
}) => {
  await page.setViewportSize({ width: 486, height: 900 });
  await page.goto("/docs");
  await page.evaluate(() => document.fonts.ready);
  const footer = page.getByRole("contentinfo");
  for (const path of [
    "/docs/why-katari",
    "/docs/quickstart",
    "/docs/why-katari",
    "/docs/reading-katari",
  ]) {
    await page.locator(`main a[href="${path}"]`).first().click();
    await expect(page).toHaveURL(path);
    await page.evaluate(() =>
      window.scrollTo({ top: document.documentElement.scrollHeight, behavior: "instant" }),
    );
    const gap = await footer.evaluate(
      (element) =>
        document.documentElement.scrollHeight -
        (element.getBoundingClientRect().bottom + window.scrollY),
    );
    expect(Math.abs(gap), path).toBeLessThan(1);
  }
});
