import type { Language } from "./book";
import {
  type Article,
  catalog,
  relatedPages,
  schemaPath,
  source,
  version,
  withLinks,
} from "./catalog";

// Next uses localhost for the loopback server even when opened through 127.0.0.1.
export function siteOrigin(request: Request) {
  const url = new URL(request.url);
  const host = request.headers.get("host");
  if (url.hostname === "localhost" && host?.split(":")[0] === "127.0.0.1")
    url.hostname = "127.0.0.1";
  return url.origin;
}

export function markdownPath(page: Article) {
  return `/markdown/${version}${page.href}.md`;
}

export function contextFor(page: Article, locale: Language) {
  const japanese = locale === "ja";
  const warning =
    page.status === "preview"
      ? japanese
        ? "構成見本です。記載された手順やパッケージは候補です。構文、API、実行結果を推測せず実装前に確認してください。"
        : "Navigation preview only. Do not infer working syntax, packages, commands or APIs from this outline."
      : page.status === "draft"
        ? japanese
          ? "Protocol 草案です。"
          : "Protocol draft."
        : japanese
          ? "開発中の案内です。"
          : "Development guide.";
  const article = withLinks(page, locale)
    .replaceAll("](./", `](${source}`)
    .replaceAll("](/", "]({origin}/");
  return [
    `Katari ${version} · ${locale} · ${page.status}`,
    warning,
    ...(page.section === "examples" && page.id.split("/").length === 3
      ? [
          japanese
            ? "作業の前に、対象の段階、必要な権限、成功を確認する方法を整理してください。実装例が未掲載ならその旨を明示し、秘密情報の共有を求めないでください。"
            : "Identify the project stage, required permissions and how to check success. Flag missing source code and never request secrets.",
        ]
      : []),
    `{origin}${page.href}`,
    article,
    ...(page.id === "docs/ai" ? ["MCP · {origin}/mcp"] : []),
    ...(page.status === "draft" ? [`JSON Schema · {origin}${schemaPath}`] : []),
    ...relatedPages(page, locale).map(
      (item) => `${item.title} [${item.status}] · {origin}${markdownPath(item)}`,
    ),
  ].join("\n\n");
}
export function readPage(page: Article, locale: Language, origin: string) {
  return contextFor(page, locale).replaceAll("{origin}", origin);
}

export function languageOf(request: Request) {
  return new URL(request.url).searchParams.get("lang") === "ja" ? "ja" : "en";
}

export function listing(page: Article, origin: string) {
  return {
    title: page.title,
    description: page.description,
    status: page.status,
    section: page.section,
    path: page.href,
    url: origin + page.href,
    markdown: origin + markdownPath(page),
  };
}
export function indexResponse(request: Request, format: "index" | "full" | "json") {
  const locale = languageOf(request);
  const origin = siteOrigin(request);
  const { pages } = catalog(locale);
  const records = pages.map((page) => listing(page, origin));
  if (format === "json")
    return Response.json({
      version,
      locale,
      mcp: `${origin}/mcp`,
      schema: origin + schemaPath,
      pages: records,
    });
  const lines = [
    `# Katari ${version} (${locale})`,
    locale === "ja"
      ? "> 開発中です。preview は構成見本、draft は Protocol 草案です。"
      : "> In development. Preview pages describe proposed workflows. Draft pages document the protocol draft.",
    `[JSON Schema](${origin}${schemaPath})`,
    `[English](${origin}/llms.txt) · [日本語](${origin}/llms.txt?lang=ja) · [MCP](${origin}/mcp) · [JSON](${origin}/llms.json?lang=${locale}) · [Full text](${origin}/llms-full.txt?lang=${locale})`,
  ];
  if (format === "full")
    lines.push(
      ...pages.map((page) => readPage(page, locale, origin)).map((text) => `---\n\n${text}`),
    );
  else
    for (const section of new Set(records.map((page) => page.section))) {
      lines.push(
        `## ${section}`,
        records
          .filter((page) => page.section === section)
          .map(
            (page) => `- [${page.title}](${page.markdown}) — ${page.status} · ${page.description}`,
          )
          .join("\n"),
      );
    }
  return new Response(`${lines.join("\n\n")}\n`, {
    headers: { "Content-Type": "text/plain; charset=utf-8" },
  });
}
