"use client";

import { type ReactNode, useEffect, useRef } from "react";

function DecorativeKnot() {
  return (
    <svg aria-hidden="true" viewBox="0 0 325 76" preserveAspectRatio="none">
      <path pathLength="1" d="M100 26H310M100 50H310" stroke="var(--quiet)" strokeOpacity=".35" />
      <g stroke="var(--accent)">
        <path pathLength="1" d="M0 38H141L177 2 213 38 177 74 141 38" />
        <path pathLength="1" d="M177 38L201 14 225 38 201 62 177 38H325" />
      </g>
    </svg>
  );
}

export function AuthorPortrait({ children }: { children: ReactNode }) {
  const portrait = useRef<HTMLDivElement>(null);

  useEffect(() => {
    const element = portrait.current;
    if (!element) return;
    const observer = new IntersectionObserver(
      ([entry]) => {
        if (!entry) return;
        if (entry.intersectionRatio >= 0.5) element.dataset.visible = "true";
        else if (!entry.isIntersecting || !element.dataset.visible)
          element.dataset.visible = "false";
      },
      { threshold: [0, 0.5] },
    );
    observer.observe(element);
    return () => observer.disconnect();
  }, []);

  return (
    <div className="author-portrait" ref={portrait}>
      <DecorativeKnot />
      {children}
      <DecorativeKnot />
    </div>
  );
}
