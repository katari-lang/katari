"use client";

import { type ReactNode, useEffect, useRef, useState } from "react";
import { Button } from "./controls";
import { Mark } from "./mark";
import { Shoji } from "./shoji";

const words = ["everything", "agents", "tasks", "services", "resources"];

function Tagline({ paused }: { paused: boolean }) {
  const tagline = useRef<HTMLParagraphElement>(null);
  const [step, setStep] = useState(0);
  const word = words[step % words.length];

  useEffect(() => {
    const element = tagline.current;
    if (!element) return;
    const listeners = new AbortController();
    const { signal } = listeners;
    const reduced = matchMedia("(prefers-reduced-motion: reduce)");
    const hover = matchMedia("(hover: hover)");
    let timer: number;
    const schedule = () => {
      clearTimeout(timer);
      if (reduced.matches) {
        setStep(0);
        return;
      }
      const selection = document.getSelection();
      if (
        paused ||
        document.hidden ||
        (hover.matches && element.matches(":hover")) ||
        (selection && !selection.isCollapsed && selection.containsNode(element, true))
      )
        return;
      timer = window.setTimeout(() => setStep(step + 1), word === "everything" ? 3600 : 2600);
    };
    schedule();
    reduced.addEventListener("change", schedule, { signal });
    document.addEventListener("visibilitychange", schedule, { signal });
    document.addEventListener("selectionchange", schedule, { signal });
    element.addEventListener("pointerenter", schedule, { signal });
    element.addEventListener("pointerleave", schedule, { signal });
    return () => {
      clearTimeout(timer);
      listeners.abort();
    };
  }, [paused, step, word]);

  return (
    <p className="tagline" ref={tagline}>
      <span className="tagline-intro">A programming language and protocol for</span> orchestrating{" "}
      <span className="slot">
        <span key={word} data-outgoing={step ? words[(step - 1) % words.length] : undefined}>
          {word}
        </span>
      </span>
    </p>
  );
}

export function Masthead({ children }: { children: ReactNode }) {
  const [paused, setPaused] = useState(false);
  return (
    <>
      <header>
        <div className="masthead">
          <div className="identity">
            <h1 className="brand">
              <Mark />
              <span className="wordmark">KATARI</span>
            </h1>
            <Tagline paused={paused} />
            <Button
              aria-label={paused ? "Play animation" : "Pause animation"}
              className="motion-control"
              data-paused={paused || undefined}
              onClick={() => setPaused(!paused)}
            >
              <svg aria-hidden="true" viewBox="0 0 16 16">
                <path d={paused ? "M4 2L14 8L4 14Z" : "M3 2h3v12H3ZM10 2h3v12h-3Z"} />
              </svg>
            </Button>
          </div>
        </div>
        {children}
      </header>
      <Shoji paused={paused} />
    </>
  );
}
