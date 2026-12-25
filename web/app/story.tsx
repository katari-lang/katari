"use client";

import { type ReactNode, useEffect, useRef } from "react";

export function Story({ children }: { children: ReactNode }) {
  const story = useRef<HTMLDivElement>(null);

  useEffect(() => {
    const element = story.current;
    if (!element) return;
    const chapters = [...element.querySelectorAll("section")];
    const first = chapters.at(0);
    const last = chapters.at(-1);
    if (!first || !last) return;

    const followReadingPosition = () => {
      if (
        !element.dataset.scene &&
        element.getBoundingClientRect().top > document.documentElement.clientHeight * 0.7
      )
        return;
      // On phones the sticky diagram occupies the top of the reading area.
      const top = Number.parseFloat(getComputedStyle(first).scrollMarginTop);
      const middle = (top + document.documentElement.clientHeight) / 2;
      const active =
        chapters.find((chapter) => chapter.getBoundingClientRect().bottom > middle) ?? last;
      if (element.dataset.scene === active.id) return;
      const previous = chapters.findIndex((chapter) => chapter.id === element.dataset.scene);
      element.toggleAttribute("data-backward", previous > chapters.indexOf(active));
      element.dataset.scene = active.id;
    };

    followReadingPosition();
    window.addEventListener("scroll", followReadingPosition, { passive: true });
    window.addEventListener("resize", followReadingPosition);
    window.addEventListener("pageshow", followReadingPosition);
    return () => {
      window.removeEventListener("scroll", followReadingPosition);
      window.removeEventListener("resize", followReadingPosition);
      window.removeEventListener("pageshow", followReadingPosition);
    };
  }, []);

  return (
    <div className="story frame" ref={story}>
      {children}
    </div>
  );
}
