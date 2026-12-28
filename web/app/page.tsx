import Image from "next/image";
import { chapters } from "./chapters";
import { ButtonLink, CardLink } from "./controls";
import { InboxGraph } from "./inbox-graph";
import { Masthead } from "./masthead";
import { Footer, GetStarted } from "./navigation";
import { Story } from "./story";
import { TrimMarks } from "./trim-marks";
import "./story.css";

const authorProfiles = [
  { name: "GitHub", href: "https://github.com/yukikurage" },
  { name: "Twitter", href: "https://x.com/yukikurage_2019" },
];

function DecorativeKnot() {
  return (
    <svg aria-hidden="true" viewBox="0 0 325 76" preserveAspectRatio="none">
      <path d="M100 26H310M100 50H310" stroke="var(--quiet)" strokeOpacity=".35" />
      <path
        d="M0 38H141L177 2 213 38 177 74 141 38M177 38L201 14 225 38 201 62 177 38H325"
        stroke="var(--accent)"
      />
    </svg>
  );
}

export default function Home() {
  return (
    <>
      <main>
        <div className="cover">
          <div className="cover-top">
            <Masthead>
              <div className="actions">
                <GetStarted />
                <ButtonLink href="/docs" icon="book">
                  Documents
                </ButtonLink>
              </div>
            </Masthead>
            <a className="announcement" href="/docs#v0.2">
              v0.2 in development
            </a>
          </div>
          <nav className="cards" aria-label="Explore Katari">
            {chapters.map(({ id, title, summary }) => (
              <CardLink key={id} href={`#${id}`} title={title}>
                {summary}
              </CardLink>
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
          <div className="author-portrait">
            <DecorativeKnot />
            <Image src="/assets/yukikurage.png" width={640} height={640} alt="" unoptimized />
            <DecorativeKnot />
          </div>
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
