import { chapters } from "./chapters";
import { InboxGraph } from "./inbox-graph";
import { Mark } from "./mark";
import { Footer, GetStarted } from "./navigation";
import { Story } from "./story";
import "./story.css";

export default function Home() {
  return (
    <>
      <main>
        <div className="cover">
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
          <nav className="cards" aria-label="Explore Katari">
            {chapters.map(({ id, title, summary }) => (
              <a key={id} className="card" href={`#${id}`}>
                <strong>{title}</strong>
                <span>{summary}</span>
                <svg className="down" aria-hidden="true">
                  <use href="#arrow" />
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
      </main>
      <Footer />
    </>
  );
}
