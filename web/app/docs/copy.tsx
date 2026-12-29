"use client";

import Link from "next/link";
import { type ReactNode, useEffect, useId, useRef, useState } from "react";
import { Button } from "../controls";
import type { Language } from "./book";

function useClipboard(locale: Language) {
  const [kind, setKind] = useState<"idle" | "copied" | "failed" | "blocked">("idle");
  const timer = useRef<number | undefined>(undefined);
  const japanese = locale === "ja";
  const message = {
    idle: "",
    copied: japanese ? "コピーしました" : "Copied",
    failed: japanese ? "コピーできませんでした" : "Copy failed",
    blocked: japanese ? "コピー済み・新しいタブを開けません" : "Copied. Pop-up blocked.",
  }[kind];
  useEffect(() => () => window.clearTimeout(timer.current), []);
  async function copy(text: string, destination?: string) {
    window.clearTimeout(timer.current);
    let tab: Window | null = null;
    try {
      const writing = navigator.clipboard.writeText(text);
      // Open inside the click gesture, but leave the tab empty until the copy succeeds.
      if (destination) {
        tab = window.open("about:blank", "_blank");
        if (tab) tab.opener = null;
      }
      await writing;
      if (destination && tab) tab.location.replace(destination);
      setKind(destination && !tab ? "blocked" : "copied");
    } catch {
      tab?.close();
      setKind("failed");
    }
    timer.current = window.setTimeout(() => setKind("idle"), 2400);
  }
  return { copy, status: { kind, message } };
}

function CopyIcon({ copied }: { copied: boolean }) {
  return (
    <svg aria-hidden="true" viewBox="0 0 24 24">
      {copied ? <path d="m4 12 5 5 11-11" /> : <path d="M8 5H5v16h14V5h-3M8 3h8v4H8z" />}
    </svg>
  );
}

export function CodeBlock({ locale, children }: { locale: Language; children: ReactNode }) {
  const block = useRef<HTMLPreElement>(null);
  const { copy, status } = useClipboard(locale);
  const label = locale === "ja" ? "コードをコピー" : "Copy code";
  return (
    <div className="code-block">
      <pre ref={block}>{children}</pre>
      <Button
        className="copy-button"
        data-status={status.kind}
        aria-label={label}
        title={label}
        onClick={() => void copy(block.current?.textContent?.replace(/\n$/, "") ?? "")}
      >
        <CopyIcon copied={status.kind === "copied"} />
        <span role="status">{status.message}</span>
      </Button>
    </div>
  );
}

const providers = [
  ["ChatGPT", "https://chatgpt.com/"],
  ["Claude", "https://claude.ai/new"],
] as const;

function chatLink(base: string, documentUrl: string, japanese: boolean) {
  const target = new URL(base);
  target.searchParams.set(
    "q",
    japanese
      ? `Katari の次の資料を読み、このページについての質問に日本語で答えられるようにしてください。資料を取得できなければ、本文の貼り付けを依頼してください。\n${documentUrl}`
      : `Read this Katari document so I can ask questions about it. If you cannot access it, ask me to paste the text.\n${documentUrl}`,
  );
  return target.href;
}

export function CopyPage({
  locale,
  text,
  path,
  connection,
}: {
  locale: Language;
  text: string;
  path: string;
  connection: string;
}) {
  const japanese = locale === "ja";
  const group = useRef<HTMLDivElement>(null);
  const toggle = useRef<HTMLButtonElement>(null);
  const menuId = useId();
  const [open, setOpen] = useState(false);
  const [publicUrl, setPublicUrl] = useState("");
  const { status, copy } = useClipboard(locale);
  const read = () => text.replaceAll("{origin}", location.origin);
  const label = japanese ? "ページをMarkdownでコピー" : "Copy page as Markdown";

  useEffect(() => {
    if (!open) return;
    function dismiss(event: Event) {
      if (event.target instanceof Node && !group.current?.contains(event.target)) setOpen(false);
    }
    function dismissOnEscape(event: KeyboardEvent) {
      if (event.key === "Escape") {
        setOpen(false);
        toggle.current?.focus();
      }
    }
    document.addEventListener("pointerdown", dismiss);
    document.addEventListener("focusin", dismiss);
    document.addEventListener("keydown", dismissOnEscape);
    return () => {
      document.removeEventListener("pointerdown", dismiss);
      document.removeEventListener("focusin", dismiss);
      document.removeEventListener("keydown", dismissOnEscape);
    };
  }, [open]);

  function showOptions() {
    const { protocol, hostname, origin } = location;
    const publicHost =
      protocol === "https:" &&
      hostname.includes(".") &&
      !/(?:\.(?:local|localhost|internal|test)|\.\d+)$/.test(hostname);
    setPublicUrl(publicHost ? origin + path : "");
    setOpen(!open);
  }
  function close() {
    setOpen(false);
    toggle.current?.focus();
  }
  function copyPage() {
    setOpen(false);
    void copy(read());
  }

  return (
    <div className="guide-copy" ref={group}>
      <Button
        className="copy-button"
        data-status={status.kind}
        onClick={copyPage}
        aria-label={label}
        title={label}
      >
        <CopyIcon copied={status.kind === "copied"} />
        {japanese ? "コピー" : "Copy"}
        <span role="status">{status.message}</span>
      </Button>
      <button
        type="button"
        className="panel copy-toggle"
        aria-label={japanese ? "コピーと共有のオプション" : "Copy and share options"}
        aria-expanded={open}
        aria-controls={menuId}
        ref={toggle}
        onClick={showOptions}
      >
        <svg aria-hidden="true" viewBox="0 0 16 16">
          <path d="m3 6 5 5 5-5" fill="none" stroke="currentColor" strokeWidth="1.5" />
        </svg>
      </button>
      <div className="copy-options" id={menuId} hidden={!open}>
        <button
          type="button"
          onClick={() => {
            close();
            copyPage();
          }}
        >
          {japanese ? "Markdown をコピー" : "Copy as Markdown"}
        </button>
        <a href={path} target="_blank" rel="noopener noreferrer" onClick={close}>
          {japanese ? "Markdown を表示" : "View as Markdown"}
          <span aria-hidden="true">↗</span>
        </a>
        <div className="copy-providers">
          {providers.map(([name, base]) =>
            publicUrl ? (
              <a
                key={name}
                href={chatLink(base, publicUrl, japanese)}
                target="_blank"
                rel="noopener noreferrer"
                onClick={close}
              >
                {japanese ? `${name} で開く` : `Open in ${name}`}
                <span aria-hidden="true">↗</span>
              </a>
            ) : (
              <button
                key={name}
                type="button"
                onClick={() => {
                  close();
                  void copy(read(), base);
                }}
              >
                {japanese ? `コピーして ${name} を開く` : `Copy and open ${name}`}
                <span aria-hidden="true">↗</span>
              </button>
            ),
          )}
          <p>
            {publicUrl
              ? japanese
                ? "公開ページの URL を渡します。"
                : "Shares the public page URL."
              : japanese
                ? "開いたチャットに本文を貼り付けてください。"
                : "Paste the copied page into the new chat."}
          </p>
        </div>
        <Link href={connection} onClick={close}>
          {japanese ? "MCP の接続方法" : "Connect MCP"}
          <span aria-hidden="true">→</span>
        </Link>
      </div>
    </div>
  );
}

export function Connection({ locale }: { locale: Language }) {
  const [origin, setOrigin] = useState("");
  useEffect(() => setOrigin(location.origin), []);
  return (
    <CodeBlock locale={locale}>
      <code>{`${origin}/mcp`}</code>
    </CodeBlock>
  );
}
