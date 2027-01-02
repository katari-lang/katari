"use client";
import { type ReactNode, useLayoutEffect, useRef } from "react";

// Next can remount the sidebar when the catch-all route changes.
const positions = new Map<string, number>();

export function Sidebar({
  section,
  current,
  children,
}: {
  section: string;
  current: string;
  children: ReactNode;
}) {
  const container = useRef<HTMLElement>(null);
  useLayoutEffect(() => {
    const sidebar = container.current;
    const link = sidebar?.querySelector<HTMLAnchorElement>(
      `.desktop-index a[aria-current][href="${current}"]`,
    );
    if (!sidebar || !link?.offsetHeight) return;
    const previous = positions.get(section);
    if (previous !== undefined) sidebar.scrollTop = previous;
    else {
      const bounds = sidebar.getBoundingClientRect();
      const active = link.getBoundingClientRect();
      if (active.bottom > bounds.bottom)
        sidebar.scrollTop = active.top - bounds.top - sidebar.clientHeight / 2;
    }
    return () => {
      positions.set(section, sidebar.scrollTop);
    };
  }, [section, current]);
  return (
    <aside className="guide-index" ref={container}>
      {children}
    </aside>
  );
}
