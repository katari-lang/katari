import { catalog, version } from "../docs/catalog";
import { listing, readPage, siteOrigin } from "../docs/reading";

const language = { type: "string", enum: ["en", "ja"], description: "Defaults to English." };
const tools = [
  {
    name: "onboarding",
    description: "How to use Katari v0.2 docs with a coding assistant.",
    inputSchema: { type: "object", properties: { language }, additionalProperties: false },
  },
  {
    name: "search_docs",
    description:
      "Search titles and text. Preview pages are proposed examples, not API specifications.",
    inputSchema: {
      type: "object",
      properties: { language, query: { type: "string", minLength: 1, maxLength: 200 } },
      required: ["query"],
      additionalProperties: false,
    },
  },
  {
    name: "read_page",
    description: "Read one page from its exact site path, such as /docs/protocol/ja/events.",
    inputSchema: {
      type: "object",
      properties: { path: { type: "string" } },
      required: ["path"],
      additionalProperties: false,
    },
  },
  {
    name: "list_packages",
    description: "List proposed package pages. This is not a registry of released packages.",
    inputSchema: { type: "object", properties: { language }, additionalProperties: false },
  },
];
function object(value: unknown): value is Record<string, unknown> {
  return typeof value === "object" && value !== null && !Array.isArray(value);
}

function call(name: string, args: Record<string, unknown>, origin: string) {
  if (args.language !== undefined && args.language !== "ja" && args.language !== "en") return;
  const locale = args.language === "ja" ? "ja" : "en";
  const { get, pages } = catalog(locale);
  switch (name) {
    case "onboarding":
      return readPage(get("docs/ai"), locale, origin);
    case "search_docs": {
      if (typeof args.query !== "string" || !args.query.trim() || args.query.length > 200) return;
      const term = args.query.trim().toLowerCase();
      const results = pages
        .filter((page) => page.markdown.toLowerCase().includes(term))
        .sort(
          (a, b) =>
            Number(b.title.toLowerCase().includes(term)) -
            Number(a.title.toLowerCase().includes(term)),
        )
        .slice(0, 12);
      return JSON.stringify(results.map((page) => listing(page, origin)));
    }
    case "read_page": {
      if (typeof args.path !== "string") return;
      const language = args.path.split("/").includes("ja") ? "ja" : "en";
      const page = catalog(language).pages.find((item) => item.href === args.path);
      return page ? readPage(page, language, origin) : undefined;
    }
    case "list_packages":
      return JSON.stringify(
        pages
          .filter(
            (page) =>
              page.section === "packages" &&
              page.id.split("/").length === 2 &&
              page.id !== "packages/publishing",
          )
          .map((page) => listing(page, origin)),
      );
  }
}

const revisions = ["2025-11-25", "2025-06-18", "2025-03-26"];
export async function POST(request: Request) {
  const origin = siteOrigin(request);
  const caller = request.headers.get("origin");
  if (caller && caller !== origin) return new Response(null, { status: 403 });
  if (request.headers.get("content-type")?.split(";")[0]?.trim() !== "application/json")
    return new Response(null, { status: 415 });
  const jsonrpc = "2.0";
  const error = (id: unknown, code: number, message: string, status = 200) =>
    Response.json({ jsonrpc, id, error: { code, message } }, { status });
  let message: unknown;
  try {
    message = await request.json();
  } catch {
    return error(null, -32700, "Parse error", 400);
  }
  if (!object(message) || message.jsonrpc !== jsonrpc || typeof message.method !== "string")
    return error(null, -32600, "Invalid Request", 400);
  const { id, method } = message;
  if (id === undefined) return new Response(null, { status: 202 });
  if (typeof id !== "number" && typeof id !== "string")
    return error(null, -32600, "Invalid id", 400);
  const params = message.params ?? {};
  if (!object(params)) return error(id, -32602, "Invalid params");
  const result = (value: unknown) => Response.json({ jsonrpc, id, result: value });
  switch (method) {
    case "initialize": {
      const requested = params.protocolVersion;
      return result({
        protocolVersion:
          typeof requested === "string" && revisions.includes(requested) ? requested : revisions[0],
        serverInfo: { name: "katari-docs", version },
        capabilities: { tools: {} },
      });
    }
    case "ping":
      return result({});
    case "tools/list":
      return result({
        tools: tools.map((tool) => ({
          ...tool,
          annotations: { readOnlyHint: true, openWorldHint: false },
        })),
      });
    case "tools/call": {
      const tool = tools.find((item) => item.name === params.name);
      const args = params.arguments ?? {};
      if (
        !tool ||
        !object(args) ||
        Object.keys(args).some((key) => !Object.hasOwn(tool.inputSchema.properties, key))
      )
        return error(id, -32602, "Unknown tool or invalid arguments");
      const text = call(tool.name, args, origin);
      if (text === undefined)
        return error(id, -32602, "Check the arguments and use an exact catalog path.");
      return result({ content: [{ type: "text", text }] });
    }
    default:
      return error(id, -32601, "Method not found");
  }
}
