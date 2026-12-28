import { useEffect, useRef, useState } from "react";

const center = { x: 0, y: 0 };
const pitch = 146;
const initialMotion = { ...center, offset: 0 };
const millisecondsPerPair = 32000;
const millisecondsToEdge = 500;

function verticalTravel(panel: number) {
  const phase = panel * 0.381966 + 0.6;
  const fraction = phase - Math.floor(phase);
  return fraction < 0.25 ? -1 - fraction * 12 : 1 + (fraction - 0.25) * 9;
}

export function Shoji({ paused }: { paused: boolean }) {
  const drawing = useRef<SVGSVGElement>(null);
  const [layout, setLayout] = useState({ baseline: 0, scale: 1, width: 0 });
  const [motion, setMotion] = useState(initialMotion);

  useEffect(() => {
    const element = drawing.current;
    const cover = element?.closest(".cover");
    const actions = cover?.querySelector(".actions");
    const announcement = cover?.querySelector(".announcement");
    if (!element || !cover || !actions || !announcement) return;

    const observer = new ResizeObserver(() => {
      const { width, height, top } = cover.getBoundingClientRect();
      const start = actions.getBoundingClientRect().bottom - top;
      const end = announcement.getBoundingClientRect().top - top;
      const room = Math.max(height * 0.2, end - start);
      setLayout({
        baseline: (start + end) / 2,
        scale: Math.min(width / 1120, height / 660, Math.min(room, height * 0.43) / 237),
        width: element.clientWidth,
      });
    });
    for (const target of [element, cover, actions, announcement]) observer.observe(target);
    return () => observer.disconnect();
  }, []);

  const visible = layout.width > 0;
  useEffect(() => {
    const element = drawing.current;
    if (!element || !visible) return;
    const reduced = matchMedia("(prefers-reduced-motion: reduce)");
    const listeners = new AbortController();
    const { signal } = listeners;
    let inView = false;
    let frame = 0;
    let last = 0;
    let target = center;

    function step(time: number) {
      const elapsed = Math.max(0, time - last);
      last = time;
      const easing = 1 - Math.exp(-0.0058 * elapsed);
      // Coordinates run from -1 to 1. Limit the combined step on entry and after dropped frames.
      const maxStep = Math.min(elapsed, 50) / millisecondsToEdge;
      const { x, y } = target;
      setMotion((previous) => {
        const deltaX = x - previous.x;
        const deltaY = y - previous.y;
        const distance = Math.hypot(deltaX, deltaY);
        const amount = distance === 0 ? 0 : Math.min(easing, maxStep / distance);
        return {
          x: previous.x + deltaX * amount,
          y: previous.y + deltaY * amount,
          offset: previous.offset + (elapsed * pitch) / millisecondsPerPair,
        };
      });
      frame = requestAnimationFrame(step);
    }

    function syncPlayback() {
      cancelAnimationFrame(frame);
      if (reduced.matches) {
        target = center;
        setMotion(initialMotion);
      } else if (inView && !paused && !document.hidden) {
        last = performance.now();
        frame = requestAnimationFrame(step);
      }
    }

    function move(event: PointerEvent) {
      if (!paused && !reduced.matches) {
        target = {
          x: (2 * event.clientX) / innerWidth - 1,
          y: (2 * event.clientY) / innerHeight - 1,
        };
      }
    }

    const observer = new IntersectionObserver(
      ([entry]) => {
        if (!entry) return;
        inView = entry.isIntersecting;
        if (!paused) {
          if (!inView) element.dataset.offscreen = "";
          else if (entry.intersectionRatio >= 0.28) delete element.dataset.offscreen;
        }
        syncPlayback();
      },
      { threshold: [0, 0.28] },
    );
    observer.observe(element);
    reduced.addEventListener("change", syncPlayback, { signal });
    document.addEventListener("visibilitychange", syncPlayback, { signal });
    document.addEventListener("pointermove", move, { signal });
    document.addEventListener("pointerdown", move, { signal });
    document.documentElement.addEventListener(
      "pointerleave",
      () => {
        target = center;
      },
      { signal },
    );
    return () => {
      observer.disconnect();
      listeners.abort();
      cancelAnimationFrame(frame);
    };
  }, [paused, visible]);

  const { width, baseline, scale } = layout;
  const passedPairs = Math.floor(motion.offset / pitch);
  const rowOffset = (motion.offset % pitch) + motion.x * 7;
  const half = width / (2 * scale);
  const count = Math.ceil(half / pitch) + 2;
  const stroke = Math.max(0.85, 1 / scale);
  return (
    <svg ref={drawing} className="shoji" data-paused={paused || undefined} aria-hidden="true">
      <defs>
        <g id="shoji-panel" stroke="var(--ink)">
          <rect
            width="73"
            height="154"
            fill="var(--paper)"
            strokeOpacity=".89"
            strokeWidth={stroke * 1.4}
          />
          <path
            d="M18.25 0v154M36.5 0v154M54.75 0v154M0 22h73M0 44h73M0 66h73M0 88h73M0 110h73M0 132h73"
            strokeOpacity=".52"
            strokeWidth={stroke * 0.75}
          />
          <rect
            x="6"
            y="71"
            width="3"
            height="12"
            stroke="none"
            fill="var(--accent)"
            opacity=".93"
          />
        </g>
      </defs>
      <g transform={`translate(${width / 2} ${baseline}) scale(${scale})`}>
        {visible &&
          Array.from({ length: 2 * count + 1 }, (_, index) => {
            const pair = index - count;
            // Keep each panel's response as it moves into the next slot.
            const panel = (pair - passedPairs) * 2;
            const leftTop = -79 + motion.y * verticalTravel(panel);
            const rightTop = -75 + motion.y * verticalTravel(panel + 1);
            const position = pair * pitch + rowOffset;
            const distance = (position - motion.x * half) / 133;
            const opening = 44 * Math.exp(-0.65 * distance ** 2) * (1 + motion.y * 0.33);
            const delay = (side: number) =>
              Math.max(0, (0.5 + (pair * pitch + (side * pitch) / 4) / (2 * half)) * 920);
            return (
              <g key={pair}>
                <use
                  href="#shoji-panel"
                  style={{ animationDelay: `${delay(-1)}ms` }}
                  transform={`translate(${position - opening} ${leftTop}) scale(-1 1)`}
                />
                <use
                  href="#shoji-panel"
                  style={{ animationDelay: `${delay(1)}ms` }}
                  transform={`translate(${position + opening} ${rightTop})`}
                />
              </g>
            );
          })}
      </g>
    </svg>
  );
}
