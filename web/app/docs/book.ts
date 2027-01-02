import overviewJapanese from "../../../spec/protocol.ja.md";
import overview from "../../../spec/protocol.md";
import eventsJapanese from "../../../spec/protocol-events.ja.md";
import events from "../../../spec/protocol-events.md";
import grantsJapanese from "../../../spec/protocol-grants.ja.md";
import grants from "../../../spec/protocol-grants.md";
import instancesJapanese from "../../../spec/protocol-instances.ja.md";
import instances from "../../../spec/protocol-instances.md";
import lifetimesJapanese from "../../../spec/protocol-lifetimes.ja.md";
import lifetimes from "../../../spec/protocol-lifetimes.md";
import revisionsJapanese from "../../../spec/protocol-revisions.ja.md";
import revisions from "../../../spec/protocol-revisions.md";
import schema from "../../../spec/schema/katari-protocol.schema.json";
import languageJapanese from "./language.ja.md";
import language from "./language.md";

const sources = [
  { slug: "instances", en: instances, ja: instancesJapanese },
  { slug: "revisions", en: revisions, ja: revisionsJapanese },
  { slug: "events", en: events, ja: eventsJapanese },
  { slug: "grants", en: grants, ja: grantsJapanese },
  { slug: "lifetimes", en: lifetimes, ja: lifetimesJapanese },
];

export const protocolVersion = schema.$defs.tokenClaims.properties.kv.const;
export const languages = ["en", "ja"] as const;

/** Language of a documentation page and its search index. */
export type Language = (typeof languages)[number];

export function book(locale: Language) {
  function article(section: string, markdown: string, slug = "") {
    const title = /^# (.+)$/m.exec(markdown)?.[1];
    if (!title) throw new Error(`Missing page title for ${section}/${slug}`);
    function path(language: Language) {
      return section + (language === "ja" ? "/ja" : "") + (slug ? `/${slug}` : "");
    }
    return { href: path(locale), path, title, markdown };
  }

  const docs = article("/docs", locale === "ja" ? languageJapanese : language);
  const section = "/docs/protocol";
  const protocol = article(section, locale === "ja" ? overviewJapanese : overview);
  const chapters = [
    protocol,
    ...sources.map((source) => article(section, source[locale], source.slug)),
  ];
  return { locale, docs, protocol, chapters, pages: [docs, ...chapters] };
}
