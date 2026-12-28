import { useEffect, useRef, useState } from "react";

const center = { x: 0, y: 0 };
const pitch = 146;

export function Shoji({ paused }: { paused: boolean }) {
  const drawing = useRef<SVGSVGElement>(null);
  const [layout, setLayout] = useState({ baseline: 0, scale: 1, width: 0 });
  const [pointer, setPointer] = useState(center);
  const current = useRef(center);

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
    if (!visible || paused) return;
    const reduced = matchMedia("(prefers-reduced-motion: reduce)");
    const listeners = new AbortController();
    const { signal } = listeners;
    let frame = 0;
    let last = 0;
    let target = center;
    function step(time: number) {
      const amount = 1 - Math.exp(-0.0058 * (time - last));
      last = time;
      const deltaX = target.x - current.current.x;
      const deltaY = target.y - current.current.y;
      if (Math.abs(deltaX) + Math.abs(deltaY) < 0.0008) {
        current.current = target;
        frame = 0;
      } else {
        current.current = {
          x: current.current.x + deltaX * amount,
          y: current.current.y + deltaY * amount,
        };
        frame = requestAnimationFrame(step);
      }
      setPointer(current.current);
    }
    function move(event?: PointerEvent) {
      if (reduced.matches) {
        cancelAnimationFrame(frame);
        frame = 0;
        current.current = center;
        setPointer(center);
        return;
      }
      target = event
        ? { x: (2 * event.clientX) / innerWidth - 1, y: (2 * event.clientY) / innerHeight - 1 }
        : center;
      if (!frame) {
        last = performance.now();
        frame = requestAnimationFrame(step);
      }
    }
    move();
    reduced.addEventListener("change", () => move(), { signal });
    document.addEventListener("pointermove", move, { signal });
    document.addEventListener("pointerdown", move, { signal });
    document.documentElement.addEventListener("pointerleave", () => move(), { signal });
    return () => {
      listeners.abort();
      cancelAnimationFrame(frame);
    };
  }, [paused, visible]);

  const { width, baseline, scale } = layout;
  const half = width / (2 * scale);
  const count = Math.ceil(half / pitch) + 1;
  const stroke = Math.max(0.85, 1 / scale);
  return (
    <svg ref={drawing} className="shoji" aria-hidden="true">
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
            const position = pair * pitch + pointer.x * 9;
            const distance = (position - pointer.x * half) / 133;
            const opening = 44 * Math.exp(-0.65 * distance ** 2) * (1 + pointer.y * 0.33);
            return (
              <g key={pair}>
                <use
                  href="#shoji-panel"
                  transform={`translate(${position - opening} -79) scale(-1 1)`}
                />
                <use href="#shoji-panel" transform={`translate(${position + opening} -75)`} />
              </g>
            );
          })}
      </g>
    </svg>
  );
}
