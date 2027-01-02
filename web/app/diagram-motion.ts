const penSpeed = "cubic-bezier(.35,.18,.54,.93)";

function stroke(line: Element, delay: number, duration: number, erase = false) {
  const offsets = erase ? [0, -1] : [1, 0];
  line.animate(
    offsets.map((offset) => ({ strokeDasharray: "1 1", strokeDashoffset: String(offset) })),
    {
      duration,
      delay,
      easing: penSpeed,
      fill: "backwards",
    },
  );
}

function drawHatching(lines: NodeListOf<Element>, start: number, interval: number) {
  const duration = 115;
  lines.forEach((line, index) => {
    stroke(line, start + interval * index, duration);
  });
  return start + interval * (lines.length - 1) + duration;
}

function drawSymbol(symbol: Element, start: number) {
  const outline = symbol.querySelector(".symbol-outline");
  const guides = symbol.querySelector(".guides");
  if (!outline || !guides) return;
  stroke(guides, start, 190);
  guides.animate({ opacity: [0, 0.52, 0.52, 0] }, { delay: start, duration: 740 });
  const delay = start + 90;
  stroke(outline, delay, 320);
  symbol
    .querySelector(".pen")
    ?.animate(
      { offsetDistance: ["0%", "100%"], opacity: [0, 1, 1, 0] },
      { delay, duration: 320, easing: penSpeed },
    );
  drawHatching(symbol.querySelectorAll(":scope > g path"), delay + 235, 38);
}

function lines(scene: string | undefined) {
  switch (scene) {
    case "persistent":
      return ".timeline path";
    case "distributed":
      return ".network line";
    default:
      return ".inputs > path:not(.change), .tree path";
  }
}

export function drawChapter(
  graph: Element,
  previous: string | undefined,
  scene: string,
  backward: boolean,
) {
  for (const animation of graph.getAnimations({ subtree: true })) {
    if (!(animation instanceof CSSTransition)) animation.cancel();
  }
  if (matchMedia("(prefers-reduced-motion: reduce)").matches) return;

  const reactive = scene === "reactive";
  const sameLayout = previous && lines(previous) === lines(scene);
  if (previous && !sameLayout) {
    for (const line of graph.querySelectorAll(lines(previous))) stroke(line, 0, 155, true);
  }
  if (reactive) {
    for (const arrow of graph.querySelectorAll(".change")) {
      const delay = arrow.closest(".worker") ? 400 : 0;
      stroke(arrow, delay + 140, 260);
      const incoming = arrow.parentElement?.querySelector(backward ? ".triangle" : ".diamond");
      if (incoming) drawSymbol(incoming, delay + 250);
    }
  }
  // Declarative and Reactive share the frame and the outer two branches.
  if (sameLayout) return;
  const paths = [...graph.querySelectorAll(lines(scene))];
  const symbols = [
    ...graph.querySelectorAll(
      reactive
        ? ".circle, .square"
        : scene === "declarative"
          ? ".symbol:not(.diamond)"
          : ".worker .symbol:not(.triangle)",
    ),
  ];
  if (backward) {
    paths.reverse();
    symbols.reverse();
  }
  paths.forEach((path, index) => {
    stroke(path, index * (reactive ? 52 : 88), reactive ? 300 : 460);
  });
  symbols.forEach((symbol, index) => {
    const start = symbol.closest(".inputs") ? 0 : scene === "declarative" ? 510 : 165;
    drawSymbol(symbol, start + index * 99);
  });
  graph.querySelector(".parent-node")?.animate({ opacity: [0, 1] }, { duration: 235 });
  if (scene === "distributed") {
    graph
      .querySelector(".boundaries")
      ?.animate({ opacity: [0, 1] }, { duration: 720, delay: 600, fill: "backwards" });
  }
  if (scene === "persistent") {
    const start = 360;
    const waiting = graph.querySelector(".durations .waiting");
    if (!waiting) return;
    const end = drawHatching(waiting.querySelectorAll("line"), start + 140, 26);
    for (const bar of graph.querySelectorAll<SVGRectElement>(".durations rect")) {
      const delay = bar.previousElementSibling === waiting ? end : start;
      const width = bar.width.baseVal.value;
      bar.animate(
        { width: ["0px", `${width}px`] },
        { delay, duration: Math.max(140, width * 2), fill: "backwards" },
      );
    }
  }
}
