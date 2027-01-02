import schema from "../../../../spec/schema/katari-protocol.schema.json";
import { languages } from "../../docs/book";
import { catalog, schemaPath } from "../../docs/catalog";
import { markdownPath, readPage, siteOrigin } from "../../docs/reading";

export function GET(request: Request) {
  const { pathname } = new URL(request.url);
  const origin = siteOrigin(request);
  if (pathname === schemaPath) return Response.json(schema);
  for (const locale of languages) {
    const page = catalog(locale).pages.find((item) => markdownPath(item) === pathname);
    if (page)
      return new Response(readPage(page, locale, origin), {
        headers: { "Content-Type": "text/markdown; charset=utf-8" },
      });
  }
  return new Response("Unknown document", { status: 404 });
}
