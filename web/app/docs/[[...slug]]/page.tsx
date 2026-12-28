import Link from "next/link";
import { notFound } from "next/navigation";
import Markdown, { defaultUrlTransform } from "react-markdown";
import { Mark } from "../../mark";
import { Footer } from "../../navigation";
import { ThemeSwitch } from "../../theme-switch";
import { book, languages, protocolVersion } from "../book";
import { CodeBlock, CopyPage } from "../copy";
import { Search } from "../search";
import "../guide.css";

/** Paths below /docs identify the section, language and chapter. */
type Route = { params: Promise<{ slug?: string[] }> };

export const dynamicParams = false;

export function generateStaticParams() {
  return languages.flatMap((locale) =>
    book(locale).pages.map(({ href }) => ({ slug: href.split("/").slice(2) })),
  );
}

function resolvePage({ slug = [] }: { slug?: string[] }) {
  const href = ["/docs", ...slug].join("/");
  const locale = slug.includes("ja") ? "ja" : "en";
  const guide = book(locale);
  const page = guide.pages.find((item) => item.href === href);
  if (!page) notFound();
  return { guide, page };
}

export async function generateMetadata({ params }: Route) {
  const { page } = resolvePage(await params);
  return { title: `${page.title} — Katari Documents` };
}

function resolveLink(url: string) {
  return url.startsWith("./")
    ? new URL(url, "https://github.com/katari-lang/katari/blob/v0.2/spec/").href
    : defaultUrlTransform(url);
}

function anchor(heading: string) {
  return heading.toLowerCase().replaceAll(" ", "-");
}

export default async function Documentation({ params }: Route) {
  const { page, guide } = resolvePage(await params);
  const { locale, docs, protocol, chapters, pages } = guide;
  const japanese = locale === "ja";
  const isProtocol = page !== docs;
  const position = pages.indexOf(page);
  const previous = page === protocol ? undefined : pages[position - 1];
  const next = pages[position + 1];
  const headings = Array.from(page.markdown.matchAll(/^## (.+)$/gm), (match) => match[1] ?? "");
  const navigation = isProtocol
    ? chapters
    : [
        docs,
        {
          href: "https://katari-lang.dev/docs/v0.1/getting-started/installation",
          title: japanese ? "インストール ↗" : "Installation ↗",
        },
        {
          href: "https://katari-lang.dev/docs/v0.1/getting-started/quickstart",
          title: japanese ? "クイックスタート ↗" : "Quickstart ↗",
        },
      ];
  const contents = (
    <nav aria-label={japanese ? "章一覧" : "Chapters"} className="chapter-list">
      {navigation.map((item) => (
        <Link
          key={item.href}
          href={item.href}
          aria-current={item.href === page.href ? "page" : undefined}
        >
          {item.title}
        </Link>
      ))}
    </nav>
  );
  return (
    <>
      <div className="guide" lang={locale}>
        <header className="guide-header panel">
          <Link href="/" aria-label="Katari" className="guide-logo">
            <Mark />
          </Link>
          <nav aria-label={japanese ? "メイン" : "Main"}>
            <Link href={docs.href} aria-current={!isProtocol ? "page" : undefined}>
              Documents
            </Link>
            <Link href={protocol.href} aria-current={isProtocol ? "location" : undefined}>
              Protocol
            </Link>
            <a href="https://katari-lang.dev/packages">Packages</a>
          </nav>
          <Search
            locale={locale}
            entries={pages.map(({ href, title, markdown }) => ({
              href,
              title,
              text: markdown
                .replace(/^# .+\n/, "")
                .replace(/\[(.*?)\]\(.*?\)/g, "$1")
                .replace(/[#*`]/g, "")
                .replace(/\s+/g, " ")
                .trim(),
            }))}
          />
          <ThemeSwitch />
        </header>
        <div className="guide-grid">
          <aside className="guide-index">
            {isProtocol && (
              <select
                className="protocol-version panel"
                aria-label={japanese ? "プロトコルのバージョン" : "Protocol version"}
              >
                <option value={protocolVersion}>kv {protocolVersion}</option>
              </select>
            )}
            <nav className="languages" aria-label={japanese ? "言語" : "Language"}>
              {languages.map((language) => (
                <Link
                  key={language}
                  href={page.path(language)}
                  lang={language}
                  hrefLang={language}
                  aria-current={language === locale ? "page" : undefined}
                >
                  {language === "ja" ? "日本語" : "English"}
                </Link>
              ))}
            </nav>
            <div className="desktop-index">
              <p className="guide-label">
                {isProtocol ? "Protocol" : japanese ? "はじめに" : "Getting started"}
              </p>
              {contents}
            </div>
            <details key={page.href}>
              <summary>{japanese ? "目次" : "Contents"}</summary>
              {contents}
            </details>
          </aside>
          <main lang={locale}>
            <p className="guide-label">
              {isProtocol ? (japanese ? "v0.2 草案" : "v0.2 Draft") : "Documents"}
            </p>
            <article>
              <Markdown
                urlTransform={resolveLink}
                components={{
                  h1: ({ children }) => (
                    <div className="page-title">
                      <h1>{children}</h1>
                      <CopyPage locale={locale} markdown={page.markdown} />
                    </div>
                  ),
                  pre: ({ children }) => <CodeBlock locale={locale}>{children}</CodeBlock>,
                  h2: ({ children }) => <h2 id={anchor(String(children))}>{children}</h2>,
                }}
              >
                {page.markdown}
              </Markdown>
            </article>
            <nav aria-label={japanese ? "前後の章" : "Pagination"} className="pagination">
              {previous && (
                <Link href={previous.href}>
                  <span>← {japanese ? "前へ" : "Previous"}</span>
                  {previous.title}
                </Link>
              )}
              {next && (
                <Link className="next" href={next.href}>
                  <span>{japanese ? "次へ" : "Next"} →</span>
                  {next.title}
                </Link>
              )}
            </nav>
          </main>
          <nav className="outline" aria-label={japanese ? "ページ内目次" : "On this page"}>
            <p className="guide-label">{japanese ? "このページの内容" : "On this page"}</p>
            {headings.map((heading) => (
              <a key={heading} href={`#${anchor(heading)}`}>
                {heading}
              </a>
            ))}
          </nav>
        </div>
      </div>
      <Footer protocolHref={protocol.href} />
    </>
  );
}
