"use client";

import { useEffect, useRef, useState } from "react";

const duration = 16;
const half = 95;
const spreadScale = 0.66;
const symbols = [
  {
    path: "M-16.5 0a16.5 16.5 0 1 0 33 0a16.5 16.5 0 1 0 -33 0",
    x: 8,
    y: -110,
    height: 6.5,
    period: 4.8,
    phase: -0.48,
    arc: -32,
  },
  { path: "M0 -19L19 14H-19Z", x: -211, y: 36, height: 8, period: 5.4, phase: 1.65, arc: 38 },
  { path: "M-15 -15h30v30h-30Z", x: 194, y: 94, height: 7, period: 4.25, phase: 3.62, arc: 14 },
] as const;

function progress(time: number, start: number, end: number) {
  const t = Math.min(1, Math.max(0, (time - start) / (end - start)));
  return t * t * t * (10 + t * (6 * t - 15));
}

function outline(amount: number) {
  if (amount === 0) return "";
  if (amount === 1) return "M-95 -95H95V95H-95Z";
  const b = half * (1 - amount);
  return `M-${b} -95H-95V-${b}M${b} -95H95V-${b}M${b} 95H95V${b}M-${b} 95H-95V${b}`;
}

/** A projected plate carries its registration marks and the symbol printed on it. */
type Plate = ReturnType<typeof projection>["plates"][number];

function projection(time: number) {
  const turn = progress(time, 0.65, 2.45) - progress(time, 5.12, 6.5);
  const split = progress(time, 2.7, 4.18);
  const spread = progress(time, 4.55, 6.31);
  const merge = progress(time, 12.99, 14.78);
  const drift = progress(time, 6.5, 7.88) - progress(time, 11.18, 12.55);
  const tilt = turn * Math.acos(0.508);
  const scale = 1 - (1 - spreadScale) * spread * (1 - merge);
  const step = 111 * Math.sin(tilt) * split;
  function plate(index: 0 | 1 | 2) {
    const symbol = symbols[index];
    const x = symbol.x * spread * (1 - merge);
    const y =
      ((index - 1) * step * (1 - spread) + symbol.y * spread) * (1 - merge) +
      symbol.arc * 4 * merge * (1 - merge) +
      symbol.height *
        drift *
        Math.sin((2 * Math.PI * (time - 7.56)) / symbol.period + symbol.phase);
    const offset = (index - 1) * 54 * (1 - split + progress(time, 13.16, 14.51));
    const symbolScale = 1 + 0.15 * turn + 0.34 * spread * (1 - merge);
    const transform = `translate(${x} ${y}) scale(${scale} ${scale * Math.cos(tilt)}) rotate(${turn * 45})`;
    const guideX = (index - 1) * half * Math.SQRT2;
    return {
      x,
      y,
      transform,
      path: symbol.path,
      symbolTransform: `${transform} translate(${offset} 0) scale(${symbolScale})`,
      guide: `M${guideX} ${-step - 14}V${step + 14}`,
    };
  }
  return { split, plates: [plate(0), plate(1), plate(2)] as const };
}

/** A wire uses the same cubic Bézier for its stroke and the messages travelling along it. */
type Curve = readonly [number, number, number, number, number, number, number, number];

/** Each transmission has a launch time, transit time and direction along its wire. */
type Transmission = readonly [start: number, duration: number, direction: 1 | -1];

function Wire({
  time,
  delay,
  curve,
  messages,
}: {
  time: number;
  delay: number;
  curve: Curve;
  messages: Transmission[];
}) {
  const [x, y, a, b, c, d, endX, endY] = curve;
  const length =
    progress(time, 6.5 + delay, 7.47 + delay) - progress(time, 11.55 + delay, 12.34 + delay);
  if (length <= 0) return null;
  return (
    <g>
      <path
        d={`M${x} ${y}C${a} ${b} ${c} ${d} ${endX} ${endY}`}
        strokeWidth="1.45"
        opacity=".5"
        pathLength="1"
        strokeDasharray="1"
        strokeDashoffset={1 - length}
      />
      <g strokeWidth="1.3" fill="var(--paper)">
        <circle cx={x} cy={y} r="3.6" opacity={0.75 * progress(length, 0, 0.15)} />
        <circle cx={endX} cy={endY} r="3.6" opacity={0.75 * progress(length, 0.85, 1)} />
      </g>
      {messages.map(([start, travel, direction]) => {
        const elapsed = time - start;
        if (elapsed < 0 || elapsed > travel + 0.41) return null;
        const fraction = Math.min(1, elapsed / travel);
        const distance = 0.63 * fraction + 0.37 * progress(fraction, 0, 1);
        const t = direction === 1 ? distance : 1 - distance;
        const u = 1 - t;
        const pulse = progress(elapsed, travel - 0.08, travel + 0.41);
        return (
          <g key={start}>
            <circle
              r="4.8"
              fill="currentColor"
              stroke="var(--paper)"
              strokeWidth="1.35"
              opacity={progress(fraction, 0, 0.11) - progress(fraction, 0.89, 1)}
              cx={u ** 3 * x + 3 * u * u * t * a + 3 * u * t * t * c + t ** 3 * endX}
              cy={u ** 3 * y + 3 * u * u * t * b + 3 * u * t * t * d + t ** 3 * endY}
            />
            <circle
              cx={direction === 1 ? endX : x}
              cy={direction === 1 ? endY : y}
              r={4 + pulse * 12}
              strokeWidth="1.2"
              opacity={0.6 * Math.sin(pulse * Math.PI)}
            />
          </g>
        );
      })}
    </g>
  );
}

function Connections({ time, plates }: { time: number; plates: readonly [Plate, Plate, Plate] }) {
  const [top, left, right] = plates;
  const radius = half * spreadScale;
  return (
    <>
      <Wire
        time={time}
        delay={0}
        curve={[top.x - radius, top.y, -136, top.y, left.x, left.y - 135, left.x, left.y - radius]}
        messages={[
          [7.56, 1.08, 1],
          [10.19, 1.04, -1],
        ]}
      />
      <Wire
        time={time}
        delay={0.14}
        curve={[
          top.x + radius,
          top.y,
          162,
          top.y,
          right.x,
          right.y - 165,
          right.x,
          right.y - radius,
        ]}
        messages={[
          [7.89, 1.22, 1],
          [9.55, 1.32, -1],
        ]}
      />
      <Wire
        time={time}
        delay={0.28}
        curve={[left.x + radius, left.y, -18, left.y, 6, right.y, right.x - radius, right.y]}
        messages={[[8.74, 1.39, 1]]}
      />
    </>
  );
}

function Scene({ time }: { time: number }) {
  const { split, plates } = projection(time);
  const erase = progress(time, 12.52, 13.18);
  const ink = progress(time, 14.9, 15.82);
  const paper = 1 - progress(time, 12.92, 13.22) + progress(time, 14.75, 15.1);
  return (
    <svg viewBox="-340 -220 680 440" aria-hidden="true" className="layers">
      <g opacity={0.32 * split * (1 - progress(time, 4.55, 5.15))} strokeDasharray="2 6">
        {plates.map((plate) => (
          <path key={plate.path} d={plate.guide} />
        ))}
      </g>
      {plates.toReversed().map((plate, index) => {
        const front = index === 2;
        return (
          <g
            key={plate.path}
            transform={plate.transform}
            opacity={front ? paper : Math.min(1, split * 2) * (1 - progress(time, 12.92, 13.22))}
          >
            <path
              d={outline(1 - erase + (front ? ink : 0))}
              vectorEffect="non-scaling-stroke"
              fill="var(--paper)"
              fillOpacity=".9"
              strokeOpacity=".57"
              strokeWidth="1.45"
            />
            <path
              d="M-109 -95h9m5 -14v9M109 -95h-9m-5 -14v9M-109 95h9m5 14v-9M109 95h-9m-5 14v-9"
              vectorEffect="non-scaling-stroke"
              strokeOpacity=".52"
              strokeWidth="1.15"
            />
          </g>
        );
      })}
      <g fill="currentColor" fillOpacity=".83" stroke="var(--paper)" strokeWidth="1.6">
        {plates.map((plate) => (
          <path key={plate.path} transform={plate.symbolTransform} d={plate.path} />
        ))}
      </g>
      {time >= 6.5 && time < 12.62 && <Connections time={time} plates={plates} />}
    </svg>
  );
}

export function Layers() {
  const host = useRef<HTMLDivElement>(null);
  const [paused, setPaused] = useState(false);
  const [time, setTime] = useState(0);
  useEffect(() => {
    const element = host.current;
    if (!element || paused) return;
    const motion = matchMedia("(prefers-reduced-motion: reduce)");
    let frame = 0;
    let visible = false;
    let previous = 0;
    function advance(now: number) {
      const delta = previous ? (now - previous) / 1000 : 0;
      previous = now;
      setTime((current) => (current + delta) % duration);
      frame = requestAnimationFrame(advance);
    }
    function sync() {
      cancelAnimationFrame(frame);
      previous = 0;
      if (motion.matches) {
        setTime(8.2);
        return;
      }
      if (!visible || document.hidden) return;
      frame = requestAnimationFrame(advance);
    }
    const observer = new IntersectionObserver(([entry]) => {
      visible = entry?.isIntersecting ?? false;
      sync();
    });
    observer.observe(element);
    motion.addEventListener("change", sync);
    document.addEventListener("visibilitychange", sync);
    sync();
    return () => {
      cancelAnimationFrame(frame);
      observer.disconnect();
      motion.removeEventListener("change", sync);
      document.removeEventListener("visibilitychange", sync);
    };
  }, [paused]);
  return (
    <div className="layer-stage" ref={host}>
      <Scene time={time} />
      <button
        type="button"
        aria-label={paused ? "Play animation" : "Pause animation"}
        className="motion-control"
        data-paused={paused || undefined}
        onClick={() => setPaused(!paused)}
      >
        <svg aria-hidden="true" viewBox="0 0 16 16">
          <path d={paused ? "M4 2L14 8L4 14Z" : "M3 2h3v12H3ZM10 2h3v12h-3Z"} />
        </svg>
      </button>
    </div>
  );
}
