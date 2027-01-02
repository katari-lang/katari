"use client";

import Link from "next/link";
import { type ReactNode, useEffect, useState } from "react";
import type { Language } from "../docs/book";
import { fallback, type Snapshot } from "./registry";
import "./directory.css";

const registry = "https://github.com/katari-lang/katari-registry";

export function Directory({
  locale,
  title,
  languages,
  copy,
  entries,
}: {
  locale: Language;
  title: string;
  languages: ReactNode;
  copy: ReactNode;
  entries: { id: string; href: string; title: string }[];
}) {
  const japanese = locale === "ja";
  const [search, setSearch] = useState("");
  const [result, setResult] = useState<Snapshot | "pending" | "offline">("pending");
  useEffect(() => {
    const request = new AbortController();
    fetch("/api/registry", { signal: request.signal })
      .then(async (response) => {
        if (!response.ok) throw Error("Registry unavailable");
        const snapshot: Snapshot = await response.json();
        if (!request.signal.aborted) setResult(snapshot);
      })
      .catch(() => {
        if (!request.signal.aborted) setResult("offline");
      });
    return () => request.abort();
  }, []);
  const snapshot = typeof result === "string" ? fallback : result;
  const query = search.trim().toLowerCase();
  const groups = [
    { official: true, label: japanese ? "公式" : "Official" },
    { official: false, label: japanese ? "コミュニティ" : "Community" },
  ];
  const searchLabel = japanese ? "パッケージ名・公開者で検索" : "Search by package or publisher";
  const guides = entries.filter(
    (item) => item.id.startsWith("docs/") || item.id === "packages/publishing",
  );
  return (
    <main className="directory">
      <div className="directory-nav">
        {languages}
        <div>
          {guides.map((item) => (
            <Link key={item.id} href={item.href}>
              {item.title} →
            </Link>
          ))}
        </div>
      </div>
      <div className="directory-heading">
        <h1>{title}</h1>
        <label className="directory-search panel">
          <svg
            aria-hidden="true"
            viewBox="0 0 24 24"
            fill="none"
            stroke="currentColor"
            strokeWidth="1.6"
          >
            <circle cx="10" cy="10" r="7" />
            <path d="M15 15l6 6" />
          </svg>
          <input
            type="search"
            aria-label={searchLabel}
            placeholder={searchLabel}
            value={search}
            onChange={(event) => setSearch(event.target.value)}
          />
        </label>
      </div>
      <div className="directory-source">
        <a href={registry}>Katari Registry ↗</a>
        <span>Katari v{snapshot.compiler}</span>
        <a href={`${registry}/blob/main/package-sets/snapshots/${snapshot.name}.toml`}>
          {snapshot.name.slice(9, 19)} ↗
        </a>
        <span role="status">
          {result === "offline"
            ? japanese
              ? "更新できなかったため保存版を表示中"
              : "Update failed. Showing saved snapshot."
            : result === "pending"
              ? japanese
                ? "更新を確認中…"
                : "Checking for updates…"
              : ""}
        </span>
      </div>
      {groups.map(({ official, label }) => {
        const packages = snapshot.entries.filter(({ id, repository }) => {
          const owner = repository.split("/")[3] ?? "";
          return (
            (owner.toLowerCase() === "katari-lang") === official &&
            `${id} ${owner}`.toLowerCase().includes(query)
          );
        });
        return (
          <section key={label} aria-label={label}>
            <h2>
              {label} <span>{packages.length}</span>
            </h2>
            {packages.length ? (
              <div className="directory-grid">
                {packages.map(({ id, repository, version }) => (
                  <a className="package-entry panel" key={id} href={repository}>
                    <strong>{id}</strong>
                    <span>v{version}</span>
                    <small>{repository.split("/")[3]} ↗</small>
                  </a>
                ))}
              </div>
            ) : (
              <p>
                {query
                  ? japanese
                    ? "検索条件に合うパッケージがありません。"
                    : "No matching packages."
                  : japanese
                    ? "この版にはまだ登録がありません。"
                    : "No packages in this snapshot yet."}
              </p>
            )}
          </section>
        );
      })}
      <section className="directory-preview">
        <div className="guide-tools">
          <h2>{japanese ? "v0.2 ドキュメントの構成見本" : "v0.2 documentation preview"}</h2>
          {copy}
        </div>
        <div>
          {entries
            .filter((item) => !guides.includes(item))
            .map((item) => (
              <Link key={item.id} href={item.href}>
                {item.title} →
              </Link>
            ))}
        </div>
      </section>
    </main>
  );
}
