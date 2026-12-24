import { InboxGraph } from "./inbox-graph";
import { Story } from "./story";
import "./story.css";

const documentation = "https://katari-lang.dev/docs/v0.1";
const gettingStarted = `${documentation}/getting-started`;
const repository = "https://github.com/katari-lang/katari";

const chapters = [
  {
    id: "declarative",
    title: "Declarative",
    summary: "Describe how AI agents work together.",
    description:
      "Give every message in your inbox its own AI agent. In Katari, you describe how components fit together. The agents can work in parallel, and the whole inbox becomes a component you can reuse.",
  },
  {
    id: "reactive",
    title: "Reactive",
    summary: "Respond to changes as they happen.",
    description:
      "Archive a message and its agent can stop. When a new message arrives, the inbox starts an agent for it. The others keep working.",
  },
  {
    id: "persistent",
    title: "Persistent",
    summary: "Keep tasks alive for days or longer.",
    description:
      "One agent replies on Monday morning. Another waits until Friday for your approval. The inbox stays active long after both conversations end.",
  },
  {
    id: "distributed",
    title: "Distributed",
    summary: "Connect agents across machines.",
    description:
      "Keep the inbox on your laptop and run the agents on a server. With the Katari Protocol, you can give each remote agent access to just the message it needs.",
  },
];

function GetStarted() {
  return (
    <a className="button primary" href={`${gettingStarted}/quickstart`}>
      Get Started{" "}
      <svg aria-hidden="true">
        <use href="#arrow" />
      </svg>
    </a>
  );
}

function Symbols() {
  return (
    <svg xmlns="http://www.w3.org/2000/svg" className="symbols" aria-hidden="true">
      <symbol id="arrow" viewBox="0 0 24 24">
        <path d="M2 12h19M12 3l9 9-9 9" stroke="currentColor" strokeWidth="1.6" fill="none" />
      </symbol>
      <symbol id="book" viewBox="0 0 24 24">
        <path
          d="M12 6c-3-2-6-2-10-2v14c4 0 7 0 10 2 3-2 6-2 10-2V4c-4 0-7 0-10 2Zm0 0v14"
          stroke="currentColor"
          strokeWidth="1.5"
          fill="none"
        />
      </symbol>
    </svg>
  );
}

function Mark() {
  return (
    <svg className="mark" viewBox="21.74 21.74 76 76" aria-hidden="true">
      <path
        transform="rotate(-45 59.74 59.74)"
        d="M104.288 68.9325L91.5599 56.2046L81.6604 66.1041L85.196 69.6396L91.5599 63.2756L100.752 72.468L91.5599 81.6604C88.0452 85.1751 82.3467 85.1751 78.832 81.6604L59.7401 62.5685L56.2046 66.1041L68.9325 78.832L59.7401 88.0244L53.3762 81.6604L49.8406 85.196L59.7401 95.0955L72.468 82.3675L81.6604 91.5599L59.7401 113.48L37.8198 91.5599C34.3051 88.0452 34.3051 82.3467 37.8198 78.832L50.5477 66.1041L34.2843 49.8406L24.3848 59.7401L27.9203 63.2756L34.2843 56.9117L43.4767 66.1041L27.9203 81.6604L6 59.7401L27.9203 37.8198C31.435 34.3051 37.1335 34.3051 40.6482 37.8198L59.033 56.2046L62.5685 52.669L37.8198 27.9203L47.0122 18.7279L75.2965 47.0122L68.9325 53.3762L72.468 56.9117L82.3675 47.0122L76.0036 40.6482L85.196 31.4558L113.48 59.7401L104.288 68.9325ZM72.468 37.1127L50.5477 15.1924L59.7401 6L81.6604 27.9203L72.468 37.1127Z"
      />
    </svg>
  );
}

function Footer() {
  return (
    <footer>
      <div className="frame">
        <div className="footer-links">
          <div className="signature">
            <Mark />
            <p>Katari v0.2</p>
          </div>
          <nav aria-label="Project">
            <h2>Project</h2>
            <a href={repository}>GitHub</a>
            <a href={`${repository}/blob/main/LICENSE`}>License</a>
          </nav>
          <nav aria-label="Documentation for v0.1">
            <h2>Docs v0.1</h2>
            <a href={gettingStarted}>Getting Started</a>
            <a href={`${gettingStarted}/why-katari`}>Why Katari?</a>
            <a href={`${documentation}/concepts/effects-and-handlers`}>Concepts</a>
            <a href={`${documentation}/toolchain/cli`}>Toolchain</a>
          </nav>
          <nav aria-label="Community">
            <h2>Community</h2>
            <a href={`${repository}/issues`}>Issues</a>
            <a href={`${repository}/pulls`}>Pull requests</a>
          </nav>
        </div>
        <div className="colophon">
          <span>© 2026 yukikurage</span>
          <a href="#top">
            Back to top{" "}
            <svg aria-hidden="true">
              <use href="#arrow" />
            </svg>
          </a>
        </div>
      </div>
    </footer>
  );
}

export default function Home() {
  return (
    <>
      <main>
        <Symbols />
        <div className="cover" id="top">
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
              <a className="button" href={gettingStarted}>
                Docs{" "}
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
            {chapters.map(({ id, title, description }) => (
              <section
                key={id}
                className="chapter"
                id={id}
                tabIndex={-1}
                aria-labelledby={`${id}-title`}
              >
                <h2 id={`${id}-title`}>{title}</h2>
                <p>{description}</p>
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
