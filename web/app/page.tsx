const docs = "https://katari-lang.dev/docs/v0.1/getting-started";

const chapters = [
  {
    id: "declare",
    title: "Declare",
    summary: "Describe how your AI\u00a0agents work together.",
    graphic: "brackets",
    description:
      "Give two agents a research question. Let each read a different source, then pass both answers to a third agent. In Katari, you write down who needs which results.",
  },
  {
    id: "toolchain",
    title: "Toolchain",
    summary: "Type-check and compile your code.",
    graphic: "layers",
    description:
      "If a reviewer expects a report and receives a list of links, catch the mismatch before any agent starts. The compiler checks the types and prepares a program for the runtime.",
  },
  {
    id: "runtime",
    title: "Runtime",
    summary: "Run tasks in parallel and resume after a pause.",
    graphic: "run",
    description:
      "Both researchers can work at once. If one needs a human decision, the other can keep reading. The runtime keeps track of progress so the review can resume when the answer arrives.",
  },
  {
    id: "protocol",
    title: "Protocol",
    summary: "Share access between agents on different servers.",
    graphic: "links",
    description:
      "A researcher can run on another server. Give it permission to read one source and a place to send its findings. The Katari Protocol defines how those permissions are shared and when they end.",
  },
];

function GetStarted() {
  return (
    <a className="button primary" href={`${docs}/quickstart`}>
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
      <symbol id="brackets" viewBox="0 0 112 80">
        <path d="m28 12 10 10-18 18 18 18-10 10L0 40Zm56 0L74 22l18 18-18 18 10 10 28-28ZM59 4h15L53 76H38Z" />
      </symbol>
      <symbol id="layers" viewBox="0 0 112 80">
        <path d="M56 1 103 22 56 43 9 22ZM9 40l15-7 32 14.5L88 33l15 7-47 21ZM9 58l15-7 32 14.5L88 51l15 7-47 21Z" />
      </symbol>
      <symbol id="run" viewBox="0 0 112 80">
        <path d="M0 9h23l23 31-23 31H0l23-31Zm32 0h23l23 31-23 31H32l23-31Zm32 0h23l23 31-23 31H64l23-31Z" />
      </symbol>
      <symbol id="links" viewBox="0 0 112 80">
        <path
          id="link"
          d="M53.5 66.5 40 80 0 40 40 0 80 40 66.5 53.5 58.5 45.5 64 40 40 16 16 40 40 64 45.5 58.5Z"
        />
        <use href="#link" transform="rotate(180 56 40)" />
      </symbol>
    </svg>
  );
}

export default function Home() {
  return (
    <main>
      <Symbols />
      <div className="cover" id="top">
        <header>
          <div className="masthead">
            <div className="identity">
              <h1 className="brand">
                <svg className="mark" viewBox="21.74 21.74 76 76" aria-hidden="true">
                  <path
                    transform="rotate(-45 59.74 59.74)"
                    d="M104.288 68.9325L91.5599 56.2046L81.6604 66.1041L85.196 69.6396L91.5599 63.2756L100.752 72.468L91.5599 81.6604C88.0452 85.1751 82.3467 85.1751 78.832 81.6604L59.7401 62.5685L56.2046 66.1041L68.9325 78.832L59.7401 88.0244L53.3762 81.6604L49.8406 85.196L59.7401 95.0955L72.468 82.3675L81.6604 91.5599L59.7401 113.48L37.8198 91.5599C34.3051 88.0452 34.3051 82.3467 37.8198 78.832L50.5477 66.1041L34.2843 49.8406L24.3848 59.7401L27.9203 63.2756L34.2843 56.9117L43.4767 66.1041L27.9203 81.6604L6 59.7401L27.9203 37.8198C31.435 34.3051 37.1335 34.3051 40.6482 37.8198L59.033 56.2046L62.5685 52.669L37.8198 27.9203L47.0122 18.7279L75.2965 47.0122L68.9325 53.3762L72.468 56.9117L82.3675 47.0122L76.0036 40.6482L85.196 31.4558L113.48 59.7401L104.288 68.9325ZM72.468 37.1127L50.5477 15.1924L59.7401 6L81.6604 27.9203L72.468 37.1127Z"
                  />
                </svg>
                <span className="wordmark">KATARI</span>
              </h1>
              <p className="tagline">orchestrate everything</p>
            </div>
          </div>

          <div className="actions">
            <GetStarted />
            <a className="button" href={docs}>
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
      {chapters.map(({ id, title, graphic, description }) => (
        <section
          key={id}
          className="chapter frame"
          id={id}
          tabIndex={-1}
          aria-labelledby={`${id}-title`}
        >
          <svg className="graphic" aria-hidden="true">
            <use href={`#${graphic}`} />
          </svg>
          <div>
            <h2 id={`${id}-title`}>{title}</h2>
            <p>{description}</p>
            <GetStarted />
          </div>
        </section>
      ))}
      <footer className="frame">
        <span>Katari v0.2</span>
        <a href="#top">
          Back to top{" "}
          <svg aria-hidden="true">
            <use href="#arrow" />
          </svg>
        </a>
      </footer>
    </main>
  );
}
