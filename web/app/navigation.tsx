import { Mark } from "./mark";
import { ThemeSwitch } from "./theme-switch";

const documentation = "https://katari-lang.dev/docs/v0.1";
const gettingStarted = `${documentation}/getting-started`;
const repository = "https://github.com/katari-lang/katari";

export function GetStarted() {
  return (
    <a className="button primary" href={`${gettingStarted}/quickstart`}>
      Get Started{" "}
      <svg aria-hidden="true">
        <use href="#arrow" />
      </svg>
    </a>
  );
}

export function Footer({ protocolHref = "/docs/protocol" }: { protocolHref?: string }) {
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
            <a href={protocolHref}>Protocol</a>
            <a href={repository}>GitHub</a>
            <a href={`${repository}/blob/main/LICENSE`}>License</a>
          </nav>
          <nav aria-label="Documentation for v0.1">
            <h2>Docs v0.1</h2>
            <a href={gettingStarted}>Getting Started</a>
            <a href={`${gettingStarted}/why-katari`}>Why Katari?</a>
            <a href={`${documentation}/concepts/effects-and-handlers`}>Effects and handlers</a>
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
          <div className="footer-controls">
            <ThemeSwitch />
            <a href="#top">
              Back to top{" "}
              <svg aria-hidden="true">
                <use href="#arrow" />
              </svg>
            </a>
          </div>
        </div>
      </div>
    </footer>
  );
}
