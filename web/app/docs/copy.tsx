"use client";

import { type ReactNode, useEffect, useRef, useState } from "react";
import { Button } from "../controls";
import type { Language } from "./book";

/** The last clipboard operation on this button determines the temporary feedback. */
type CopyStatus = "idle" | "copied" | "failed";

function CopyButton({
  locale,
  kind,
  read,
}: {
  locale: Language;
  kind: "page" | "code";
  read: () => string;
}) {
  const [status, setStatus] = useState<CopyStatus>("idle");
  const timer = useRef<number | undefined>(undefined);
  const japanese = locale === "ja";
  const action =
    kind === "page"
      ? japanese
        ? "ページをMarkdownでコピー"
        : "Copy page as Markdown"
      : japanese
        ? "コードをコピー"
        : "Copy code";
  const feedback = {
    idle: "",
    copied: japanese ? "コピーしました" : "Copied",
    failed: japanese ? "コピーできませんでした" : "Copy failed",
  };

  useEffect(() => () => window.clearTimeout(timer.current), []);

  async function copy() {
    window.clearTimeout(timer.current);
    try {
      await navigator.clipboard.writeText(read());
      setStatus("copied");
    } catch {
      setStatus("failed");
    }
    timer.current = window.setTimeout(() => setStatus("idle"), 2000);
  }

  return (
    <Button
      className="copy-button"
      data-status={status}
      onClick={copy}
      aria-label={action}
      title={action}
    >
      <svg aria-hidden="true" viewBox="0 0 24 24">
        {status === "copied" ? (
          <path d="m4 12 5 5 11-11" />
        ) : (
          <path d="M8 5H5v16h14V5h-3M8 3h8v4H8z" />
        )}
      </svg>
      {kind === "page" && (japanese ? "コピー" : "Copy")}
      <span role="status">{feedback[status]}</span>
    </Button>
  );
}

export function CopyPage({ locale, markdown }: { locale: Language; markdown: string }) {
  return <CopyButton locale={locale} kind="page" read={() => markdown} />;
}

export function CodeBlock({ locale, children }: { locale: Language; children: ReactNode }) {
  const block = useRef<HTMLPreElement>(null);
  return (
    <div className="code-block">
      <pre ref={block}>{children}</pre>
      <CopyButton
        locale={locale}
        kind="code"
        read={() => block.current?.textContent?.replace(/\n$/, "") ?? ""}
      />
    </div>
  );
}
