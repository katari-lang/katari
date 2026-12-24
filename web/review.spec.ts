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
  const vertical = phone && matchMedia("(orientation: portrait)").matches;
  if (phone ? mark.top < parseFloat(getComputedStyle(root).fontSize) : mark.top !== 0) {
    issues.push("Unexpected top spacing above the logo");
  }
  const actions = element(".actions").getBoundingClientRect();
  const navigation = element(".cards");
  const cards = navigation.getBoundingClientRect();
  if (Math.abs(actions.left - cards.left) > 1 || actions.bottom > cards.top) {
    issues.push("Buttons must align with and sit above the cards");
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
    if (
      Math.abs(mark.right - root.clientWidth) > 1 ||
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
      Math.abs(actions.top - mark.top) > 1 ||
      cards.right > mark.left
    ) {
      issues.push("Phone buttons and cards must occupy the left half");
    }
  } else {
    if (
      mark.left !== 0 ||
      Math.abs(mark.bottom - tagline.bottom) > 1 ||
      actions.top < mark.bottom
    ) {
      issues.push("Logo must touch the left edge and align with the tagline above the buttons");
    }
    if (wordmark.left < mark.right || Math.abs(wordmark.right - bearing - root.clientWidth) > 2) {
      issues.push("Wordmark overlaps the logo or misses the right edge");
    }
  }
  if (phone && Math.abs(innerHeight - cards.bottom - cards.left) > 1) {
    issues.push("Phone cards must have matching bottom and left margins");
  }
  if (
    vertical &&
    [...navigation.children].some(
      (card) => Math.abs(card.getBoundingClientRect().width - cards.width) > 1,
    )
  ) {
    issues.push("Phone cards must form one column");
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
        expect(
          await page.evaluate(() => [...document.fonts].every((font) => font.status === "loaded")),
        ).toBe(true);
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
          await expect(topic).toHaveAttribute("href", `/docs/concepts${hash}`);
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
        await page
          .getByRole("contentinfo")
          .screenshot({ path: `review/${screen.name}-footer-${colorScheme}.png` });
        const otherScheme = colorScheme === "light" ? "dark" : "light";
        await page.emulateMedia({ colorScheme: otherScheme });
        await expect(root).toHaveCSS("color-scheme", otherScheme);
        expect(errors).toEqual([]);
      });
    }
  });
}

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
});

test("chapter links open the matching concept without moving the original diagram", async ({
  page,
}) => {
  await page.goto("/");
  for (const link of await page.locator(".chapter .topic").all()) {
    const topic = await link.innerText();
    const destination = await link.getAttribute("href");
    if (!destination) throw new Error("Missing concept link");
    const { hash } = new URL(destination, page.url());
    await page.locator(`.card[href="${hash}"]`).click();
    const before = await page.evaluate(() => scrollY);
    const popup = page.waitForEvent("popup");
    await link.click();
    const guide = await popup;
    await expect(guide).toHaveURL(destination);
    await expect(guide.getByRole("heading", { name: topic, exact: true })).toBeInViewport({
      ratio: 1,
    });
    const diagram = guide.locator(hash).getByRole("link", { name: "View the diagram" });
    await expect(diagram).toHaveAttribute("href", `/${hash}`);
    await guide.close();
    expect(await page.evaluate(() => scrollY)).toBe(before);
  }
});
