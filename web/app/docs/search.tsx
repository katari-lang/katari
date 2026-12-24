"use client";

import Link from "next/link";
import { useCallback, useEffect, useRef, useState } from "react";
import type { Language } from "./book";

/** Only visible text from the current language participates in search. */
type Entry = { href: string; title: string; text: string };

function Magnifier() {
  return (
    <svg viewBox="0 0 24 24" aria-hidden="true">
      <circle cx="10" cy="10" r="7" />
      <path d="m15 15 6 6" />
    </svg>
  );
}

export function Search({ locale, entries }: { locale: Language; entries: Entry[] }) {
  const dialog = useRef<HTMLDialogElement>(null);
  const input = useRef<HTMLInputElement>(null);
  const [shortcutLabel, setShortcutLabel] = useState("");
  const [query, setQuery] = useState("");
  const japanese = locale === "ja";
  const label = japanese ? "ドキュメントを検索" : "Search docs";

  const open = useCallback(() => {
    dialog.current?.showModal();
    input.current?.focus();
    input.current?.select();
  }, []);

  useEffect(() => {
    const apple = /Macintosh|iPhone|iPad|iPod/.test(navigator.userAgent);
    setShortcutLabel(apple ? "⌘ K" : "Ctrl + K");
    function shortcut(event: KeyboardEvent) {
      if (!(event.metaKey || event.ctrlKey) || event.key.toLowerCase() !== "k") return;
      event.preventDefault();
      open();
    }
    window.addEventListener("keydown", shortcut);
    return () => window.removeEventListener("keydown", shortcut);
  }, [open]);

  const term = query.toLowerCase().trim();
  const matches = entries
    .filter(
      ({ title, text }) => title.toLowerCase().includes(term) || text.toLowerCase().includes(term),
    )
    .sort(
      (first, second) =>
        Number(second.title.toLowerCase().includes(term)) -
        Number(first.title.toLowerCase().includes(term)),
    );

  function highlight(text: string, excerpt = false) {
    const index = text.toLowerCase().indexOf(term);
    if (!term || index < 0) return text;
    const start = excerpt ? Math.max(0, index - (japanese ? 6 : 16)) : 0;
    return (
      <>
        {start > 0 && "…"}
        {text.slice(start, index)}
        <mark>{text.slice(index, index + term.length)}</mark>
        {text.slice(index + term.length)}
      </>
    );
  }

  function navigate(event: React.KeyboardEvent<HTMLDialogElement>) {
    if (event.nativeEvent.isComposing) return;
    const links = Array.from(event.currentTarget.querySelectorAll("a"));
    const active = document.activeElement;
    const current = active instanceof HTMLAnchorElement ? links.indexOf(active) : -1;
    switch (event.key) {
      case "Enter":
        if (event.target === input.current) links[0]?.click();
        return;
      case "ArrowDown":
        event.preventDefault();
        links[current + 1]?.focus();
        return;
      case "ArrowUp":
        event.preventDefault();
        (links[current - 1] ?? input.current)?.focus();
    }
  }

  return (
    <>
      <button
        type="button"
        className="search-trigger"
        aria-label={label}
        aria-haspopup="dialog"
        aria-keyshortcuts="Control+k Meta+k"
        onClick={open}
      >
        <Magnifier />
        <kbd>{shortcutLabel}</kbd>
      </button>
      <dialog
        aria-label={label}
        ref={dialog}
        onKeyDown={navigate}
        onClick={(event) => {
          if (event.target === event.currentTarget) dialog.current?.close();
        }}
      >
        <div className="search-input">
          <Magnifier />
          <input
            type="search"
            onKeyDown={(event) => {
              if (event.key === "Escape" && !event.nativeEvent.isComposing) {
                event.preventDefault();
                dialog.current?.close();
              }
            }}
            ref={input}
            aria-label={label}
            value={query}
            onChange={(event) => setQuery(event.target.value)}
            placeholder={label}
          />
          <button
            type="button"
            aria-label={japanese ? "閉じる" : "Close"}
            onClick={() => dialog.current?.close()}
          >
            Esc
          </button>
        </div>
        <div className="search-results">
          {matches.length === 0 && (
            <p role="status">{japanese ? "該当するページがありません" : "No pages found"}</p>
          )}
          {matches.map(({ title, text, href }) => (
            <Link href={href} key={href} onClick={() => dialog.current?.close()}>
              <strong>{highlight(title)}</strong>
              <span>{highlight(text, true)}</span>
            </Link>
          ))}
        </div>
      </dialog>
    </>
  );
}
