import Image from "next/image";
import { chapters } from "./chapters";
import { InboxGraph } from "./inbox-graph";
import { Layers } from "./layers";
import { Mark } from "./mark";
import { Footer, GetStarted } from "./navigation";
import { Story } from "./story";
import { TrimMarks } from "./trim-marks";
import "./story.css";

const authorProfiles = [
  { name: "GitHub", href: "https://github.com/yukikurage" },
  { name: "Twitter", href: "https://x.com/yukikurage_2019" },
];

export default function Home() {
  return (
    <>
      <main>
        <div className="cover">
          <div className="cover-top">
            <header>
              <div className="masthead">
                <div className="identity">
                  <h1 className="brand">
                    <Mark />
                    <span className="wordmark">KATARI</span>
                  </h1>
                  <p className="tagline">orchestrate everything</p>
                </div>
              </div>

              <div className="actions">
                <GetStarted />
                <a className="button" href="/docs">
                  Documents{" "}
                  <svg aria-hidden="true">
                    <use href="#book" />
                  </svg>
                </a>
              </div>
            </header>
            <Layers />
            <a className="announcement" href="/docs#v0.2">
              v0.2 in development
            </a>
          </div>
          <nav className="cards" aria-label="Explore Katari">
            {chapters.map(({ id, title, summary }) => (
              <a key={id} className="card" href={`#${id}`}>
                <strong>{title}</strong>
                <span>{summary}</span>
                <svg className="down" aria-hidden="true" viewBox="0 0 24 14">
                  <path d="M2 2l10 10L22 2" fill="none" stroke="currentColor" strokeWidth="1.4" />
                </svg>
              </a>
            ))}
          </nav>
        </div>
        <Story>
          <InboxGraph />
          <div className="chapters">
            {chapters.map(({ id, title, description, topic, href }) => (
              <section
                key={id}
                className="chapter"
                id={id}
                tabIndex={-1}
                aria-labelledby={`${id}-title`}
              >
                <h2 id={`${id}-title`}>{title}</h2>
                <p>{description}</p>
                <a
                  className="topic"
                  href={href}
                  target="_blank"
                  rel="noopener"
                  aria-label={`${topic} (opens in a new tab)`}
                >
                  <span>{topic}</span>
                  <svg aria-hidden="true">
                    <use href="#arrow" />
                  </svg>
                </a>
                <GetStarted />
              </section>
            ))}
          </div>
        </Story>
        <section id="author" className="author" aria-labelledby="author-title">
          <svg aria-hidden="true">
            <TrimMarks />
          </svg>
          <h2 id="author-title">
            <span>Developed by</span>
            Yukikurage <span className="separator">/</span> Kosei Matsuyama
          </h2>
          <Image src="/assets/yukikurage.png" width={640} height={640} alt="" unoptimized />
          <p>
            My master’s research explored how to keep components alive as long as other components
            need them. Katari applies that idea to AI agents.
          </p>
          <nav aria-label="Author profiles">
            {authorProfiles.map(({ name, href }) => (
              <a className="topic" key={href} href={href}>
                <span>{name}</span>
                <svg aria-hidden="true">
                  <use href="#arrow" />
                </svg>
              </a>
            ))}
          </nav>
        </section>
      </main>
      <Footer />
    </>
  );
}
