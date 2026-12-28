"use client";

import { type CSSProperties, type ReactNode, useEffect, useRef } from "react";
import { drawChapter } from "./diagram-motion";

export function Story({ children, chapterCount }: { children: ReactNode; chapterCount: number }) {
  const style: CSSProperties & { "--chapter-count": number } = { "--chapter-count": chapterCount };
  const story = useRef<HTMLDivElement>(null);

  useEffect(() => {
    const element = story.current;
    if (!element) return;
    const chapters = [...element.querySelectorAll("section")];
    const first = chapters.at(0);
    const last = chapters.at(-1);
    const graph = element.querySelector(".graph");
    if (!first || !last || !graph) return;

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
      const backward = previous > chapters.indexOf(active);
      const scene = element.dataset.scene;
      element.toggleAttribute("data-backward", backward);
      element.dataset.scene = active.id;
      drawChapter(graph, scene, active.id, backward);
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
    <div className="story frame" ref={story} style={style}>
      {children}
    </div>
  );
}
