import Link from "next/link";
import { notFound } from "next/navigation";
import Markdown, { defaultUrlTransform } from "react-markdown";
import { Mark } from "../mark";
import { Footer } from "../navigation";
import { Directory } from "../packages/directory";
import { ThemeSwitch } from "../theme-switch";
import { type Language, languages, protocolVersion } from "./book";
import { type Article, catalog, mcpHeading, relatedPages, sections, source } from "./catalog";
import { CodeBlock, Connection, CopyPage } from "./copy";
import { contextFor, markdownPath } from "./reading";
import { Search } from "./search";
import { Sidebar } from "./sidebar";
import "./guide.css";

/** Optional path segments beneath a top-level documentation section. */
type Route = { params: Promise<{ slug?: string[] }> };

export function guideRoutes(root: string) {
  function generateStaticParams() {
    return languages.flatMap((locale) =>
      catalog(locale)
        .pages.filter((page) => page.id.split("/")[0] === root)
        .map(({ href }) => ({ slug: href.split("/").slice(2) })),
    );
  }
  async function resolve({ params }: Route): Promise<{ page: Article; locale: Language }> {
    const { slug = [] } = await params;
    const href = ["", root, ...slug].join("/");
    const locale: Language = slug.includes("ja") ? "ja" : "en";
    const page = catalog(locale).pages.find((item) => item.href === href);
    if (!page) notFound();
    return { page, locale };
  }
  async function generateMetadata(route: Route) {
    const { page } = await resolve(route);
    return {
      title: `${page.title} — Katari`,
      alternates: { types: { "text/markdown": markdownPath(page) } },
    };
  }
  async function Page(route: Route) {
    const { page, locale } = await resolve(route);
    return <Guide page={page} locale={locale} />;
  }
  return { generateStaticParams, generateMetadata, Page };
}

function anchor(heading: string) {
  return heading.toLowerCase().replaceAll(" ", "-");
}

function navigationGroups(section: string, locale: Language) {
  const { pages, protocol, get } = catalog(locale);
  const japanese = locale === "ja";
  const items = pages.filter((item) => item.section === section && item.status !== "draft");
  const group = (label: string, links: Article[], project = false) => ({ label, links, project });
  if (section === "examples") {
    const projects = items.filter((item) => item.id.split("/").length === 2);
    return [
      group("Examples", [get("examples")]),
      ...projects.map((project) =>
        group(
          project.title,
          [project, ...items.filter((item) => item.id.startsWith(`${project.id}/`))],
          true,
        ),
      ),
    ];
  }
  if (section === "docs/reference") return [group("Reference", items), group("Protocol", protocol)];
  if (section === "docs") {
    const roots = ["docs/concepts", "docs/guides", "docs/deploy"];
    const help = ["docs/troubleshooting", "docs/migration"];
    const projectOrHelp = (item: Article) =>
      item.id.startsWith("docs/project") || help.includes(item.id);
    const learning = (item: Article) => roots.some((root) => item.id.startsWith(root));
    return [
      group(
        japanese ? "入門" : "Getting started",
        items.filter((item) => !projectOrHelp(item) && !learning(item)),
      ),
      group(japanese ? "学ぶ・運用する" : "Learn and operate", items.filter(learning)),
      group(japanese ? "プロジェクトとヘルプ" : "Project and help", items.filter(projectOrHelp)),
    ];
  }
  return [group("Packages", items)];
}

function Guide({ page, locale }: { page: Article; locale: Language }) {
  const { get, pages, protocol } = catalog(locale);
  const japanese = locale === "ja";
  const isProtocol = page.status === "draft";
  const index = protocol.indexOf(page);
  const previous = protocol[index - 1];
  const next = isProtocol ? protocol[index + 1] : undefined;
  const groups = navigationGroups(page.section, locale);
  const cards = relatedPages(page, locale);
  const related =
    page.id === "docs"
      ? japanese
        ? "ここから始める"
        : "Choose a path"
      : page.id === "examples"
        ? japanese
          ? "プロジェクト"
          : "Projects"
        : page.id === "examples/slack-bot"
          ? japanese
            ? "各段階と関連資料"
            : "Stages and resources"
          : japanese
            ? "関連ページ"
            : "Explore further";
  const [intro, update] = page.id === "docs" ? page.markdown.split("## v0.2") : [page.markdown];
  const headings = Array.from((intro ?? "").matchAll(/^## (.+)$/gm), (match) => match[1] ?? "");
  if (cards.length) headings.push(related);
  if (update) headings.push("v0.2");
  const contents = (
    <nav aria-label={japanese ? "章一覧" : "Chapters"} className="chapter-list">
      {groups.map(({ label, links, project }) => (
        <div key={label}>
          <p className="guide-label">{label}</p>
          {links.map((item, position) => (
            <Link
              key={item.href}
              data-nested={
                (!project && item.id.split("/").length > 2 && item.status !== "draft") || undefined
              }
              href={item.href}
              aria-current={item.href === page.href ? "page" : undefined}
            >
              {project && position === 0 ? (
                <>
                  <span className="project-name">{label} · </span>
                  {japanese ? "概要" : "Overview"}
                </>
              ) : (
                item.title
              )}
            </Link>
          ))}
        </div>
      ))}
    </nav>
  );
  const languageSelector = (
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
  );
  const copyPage = (
    <CopyPage
      key={page.href}
      locale={locale}
      text={contextFor(page, locale)}
      path={markdownPath(page)}
      connection={`${get("docs/ai").href}#${anchor(mcpHeading[locale])}`}
    />
  );
  const label = sections.find(([id]) => id === page.section)?.[1];
  const status =
    page.status === "preview"
      ? japanese
        ? "構成見本"
        : "Preview"
      : isProtocol
        ? japanese
          ? "草案"
          : "Draft"
        : "";
  return (
    <>
      <div className="guide" lang={locale}>
        <header className="guide-header panel">
          <Link href="/" aria-label="Katari" className="guide-logo">
            <Mark />
          </Link>
          <nav aria-label={japanese ? "メイン" : "Main"}>
            {sections.map(([id, name]) => (
              <Link
                key={id}
                href={get(id).href}
                aria-current={page.section === id ? "location" : undefined}
              >
                {name}
              </Link>
            ))}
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
                .trim(),
            }))}
          />
          <ThemeSwitch />
        </header>
        {page.id === "packages" ? (
          <Directory
            locale={locale}
            title={page.title}
            languages={languageSelector}
            copy={copyPage}
            entries={cards.map(({ id, href, title }) => ({ id, href, title }))}
          />
        ) : (
          <div className="guide-grid">
            <Sidebar section={page.section} current={page.href}>
              {page.section === "docs/reference" && (
                <select
                  className="protocol-version panel"
                  aria-label={japanese ? "プロトコルのバージョン" : "Protocol version"}
                >
                  <option value={protocolVersion}>kv {protocolVersion}</option>
                </select>
              )}
              {languageSelector}
              <div className="desktop-index">{contents}</div>
              <details key={page.href}>
                <summary>{japanese ? "目次" : "Contents"}</summary>
                {contents}
              </details>
            </Sidebar>
            <main lang={locale}>
              <div className="guide-tools">
                <p className="guide-label">
                  <Link href={get(page.section).href}>{label}</Link> / v0.2 {status}
                </p>
                {copyPage}
              </div>
              <article>
                <Markdown
                  urlTransform={(url) =>
                    url.startsWith("./") ? new URL(url, source).href : defaultUrlTransform(url)
                  }
                  components={{
                    h1: ({ children }) => (
                      <div className="page-title">
                        <h1>{children}</h1>
                      </div>
                    ),
                    pre: ({ children }) => <CodeBlock locale={locale}>{children}</CodeBlock>,
                    h2: ({ children }) => <h2 id={anchor(String(children))}>{children}</h2>,
                  }}
                >
                  {intro}
                </Markdown>
                {page.id === "docs/ai" && <Connection locale={locale} />}
                {cards.length > 0 && (
                  <>
                    <h2 id={anchor(related)}>{related}</h2>
                    <div className="doc-cards">
                      {cards.map((item) => (
                        <Link key={item.href} className="doc-card panel" href={item.href}>
                          <strong>{item.title}</strong>
                          <svg aria-hidden="true" viewBox="0 0 24 24">
                            <use href="#arrow" />
                          </svg>
                          <span>{item.description}</span>
                        </Link>
                      ))}
                    </div>
                  </>
                )}
                {update && (
                  <>
                    <h2 id="v0.2">v0.2</h2>
                    <Markdown>{update}</Markdown>
                  </>
                )}
              </article>
              <div className="guide-sources">
                <a href={markdownPath(page)}>Markdown ↗</a>
                <Link href={get("docs/ai").href}>{japanese ? "AI 向け資料" : "AI resources"}</Link>
                <Link href={get("docs/project").href}>
                  {japanese ? "プロジェクト情報" : "Project"}
                </Link>
              </div>
              {(previous || next) && (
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
              )}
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
        )}
      </div>
      <Footer protocolHref={get("docs/protocol").href} />
    </>
  );
}
