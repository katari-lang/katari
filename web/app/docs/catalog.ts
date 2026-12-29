import { book, type Language } from "./book";
import definitions from "./pages.json";

export const version = "v0.2";
export const source = "https://github.com/katari-lang/katari/blob/v0.2/spec/";
export const schemaPath = `/markdown/${version}/protocol.schema.json`;
export const sections = [
  ["docs", "Docs"],
  ["examples", "Examples"],
  ["docs/reference", "Reference"],
  ["packages", "Packages"],
] as const;

function sectionFor(id: string) {
  if (id.startsWith("examples")) return "examples";
  if (id.startsWith("packages")) return "packages";
  if (
    id.startsWith("docs/protocol") ||
    definitions.find((item) => item.id === "docs/reference")?.related.includes(id) ||
    id.startsWith("docs/sdk") ||
    id === "docs/reference"
  )
    return "docs/reference";
  return "docs";
}

export const mcpHeading = { ja: "MCP で調べる", en: "Connect with MCP" };

function body(id: string, locale: Language) {
  const japanese = locale === "ja";
  switch (id) {
    case "docs/quickstart":
    case "docs/install":
      return japanese
        ? "## 今すぐ試す\n\nv0.2 は開発中です。現在実行できる手順は [v0.1 のセットアップ](https://katari-lang.dev/docs/v0.1/getting-started/installation) と [クイックスタート](https://katari-lang.dev/docs/v0.1/getting-started/quickstart) を参照してください。"
        : "## Try it today\n\nv0.2 is in development. For a runnable project, use the [v0.1 installation guide](https://katari-lang.dev/docs/v0.1/getting-started/installation) and [quickstart](https://katari-lang.dev/docs/v0.1/getting-started/quickstart).";
    case "docs/why-katari":
      return japanese
        ? "## 仕事が途中で変わるとき\n\n返信を書いている途中に条件が増えたら、何をやり直し、何を続けますか。Katari では、処理の依存関係と寿命をプログラムの中で扱います。\n\n## 言語とプロトコル\n\n言語で仕事の関係を記述し、プロトコルで異なる実行先が依頼や変更を伝え合います。"
        : "## When work changes\n\nIf the instructions for an email change mid-draft, what needs to run again? Katari lets you describe dependencies and lifetimes as part of your program.\n\n## Language and protocol\n\nThe language describes how tasks fit together. The protocol lets endpoints exchange requests and updates.";
    case "docs/ai":
      return japanese
        ? `## ページを渡す

「コピー」で対象版、資料の状態、出典、本文、関連リンクを Markdown としてコピーできます。隣のメニューから ChatGPT や Claude を開くと、公開ページの Markdown の URL が渡ります。ローカルではコピーした本文をチャットに貼り付けてください。構成見本の作例には実行可能なコードや確定した API は含まれません。

## まとめて読む

[索引](/llms.txt?lang=ja) · [全文](/llms-full.txt?lang=ja) · [JSON 目録](/llms.json?lang=ja) · [Protocol スキーマ](${schemaPath})

## ${mcpHeading.ja}

クライアントの HTTP 接続先に下の URL を指定します。ローカルの URL は、このサーバーに接続できる環境で使えます。

- **onboarding** で利用方法を取得します。
- **search_docs** に language を ja、query を「監視対象」として渡します。
- **read_page** の path に検索結果のパスを指定すると本文が返ります。
- **list_packages** は掲載候補を返します。公開済みの一覧ではありません。`
        : `## Share a page

Copy includes the version, status, source, page text and related links in Markdown. The adjacent menu opens ChatGPT or Claude with the public Markdown URL. On localhost, paste the copied text into the new chat. Preview pages do not define working code or package APIs.

## Read in bulk

[Index](/llms.txt) · [Full text](/llms-full.txt) · [JSON catalog](/llms.json) · [Protocol schema](${schemaPath})

## ${mcpHeading.en}

Use the URL below in a client that supports HTTP. Local URLs require access to this server.

- **onboarding** returns this guide.
- **search_docs** accepts a query such as “Watch channels” and an optional language (en or ja).
- **read_page** takes the path from a search result and returns the page text.
- **list_packages** returns proposed packages. Availability is unconfirmed.`;
    case "docs/project":
    case "docs/project/support":
    case "docs/project/contributing":
      return "## GitHub\n\n[Katari](https://github.com/katari-lang/katari) · [Issues](https://github.com/katari-lang/katari/issues) · [Pull requests](https://github.com/katari-lang/katari/pulls)";
    case "examples/slack-bot":
      return japanese
        ? "## プロジェクトの進め方\n\n最小版から始めるか、完成版を直接開けます。会話版の次は 03A と 03B のどちらにも進めます。"
        : "## Project stages\n\nStart with the smallest bot or jump to the full project. After step 02, explore 03A and 03B in either order.";
    default:
      return "";
  }
}

function createCatalog(locale: Language) {
  const guide = book(locale);
  const entries = definitions.map((item) => {
    const { id, related } = item;
    const [title, description] = item[locale];
    if (!title || !description) throw Error(`Missing translation for ${id}`);
    const path = (language: Language) =>
      `/${language === "ja" ? id.replace(/^[^/]+/, "$&/ja") : id}`;
    const markdown =
      id === "docs"
        ? guide.docs.markdown
        : [`# ${title}`, description, body(id, locale)].filter(Boolean).join("\n\n");
    const status = id === "docs" || id === "docs/ai" ? "guide" : "preview";
    return {
      id,
      section: sectionFor(id),
      title,
      description,
      related,
      href: path(locale),
      path,
      markdown,
      status,
    };
  });
  const protocol = guide.chapters.map((chapter, index) => ({
    ...chapter,
    id: chapter.path("en").slice(1),
    section: "docs/reference",
    description:
      index === 0
        ? locale === "ja"
          ? "エンドポイント間で依頼、変更、終了を伝える通信仕様。"
          : "How endpoints request work, update instructions and end a task."
        : (chapter.markdown.split("\n\n")[1]?.replaceAll("**", "").slice(0, 100) ?? ""),
    status: "draft",
    related: index === 0 ? ["docs/sdk", "docs/reference"] : [],
  }));
  const pages = [...entries, ...protocol];
  function get(id: string) {
    const page = pages.find((candidate) => candidate.id === id);
    if (!page) throw Error(`Unknown route ${id}`);
    return page;
  }
  return { pages, get, protocol, locale };
}

const catalogs = { en: createCatalog("en"), ja: createCatalog("ja") };
export function catalog(locale: Language) {
  return catalogs[locale];
}
/** A localized, addressable document shared by the site and its machine-readable views. */
export type Article = ReturnType<typeof catalog>["pages"][number];

export function relatedPages(page: Article, locale: Language) {
  return page.related.map(catalog(locale).get);
}
export function withLinks(page: Article, locale: Language) {
  const links = relatedPages(page, locale);
  if (!links.length) return page.markdown;
  return (
    page.markdown +
    "\n\n## " +
    (locale === "ja" ? "関連ページ" : "Related pages") +
    "\n\n" +
    links.map((target) => `- [${target.title}](${target.href})`).join("\n")
  );
}
