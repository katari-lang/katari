import type { Metadata } from "next";
import Link from "next/link";
import { chapters } from "../../chapters";
import "./concepts.css";

export const metadata: Metadata = {
  title: "Concepts | Katari v0.2",
  description:
    "Follow three messages through the Katari model, from creating agent instances to granting access across endpoints.",
};

export default function Concepts() {
  return (
    <main className="concepts frame">
      <header>
        <Link className="home-link" href="/">
          KATARI
        </Link>
        <p>v0.2 · Design preview</p>
        <h1>Concepts</h1>
        <nav aria-label="Concepts">
          {chapters.map(({ id, title }) => (
            <a key={id} href={`#${id}`}>
              {title}
            </a>
          ))}
        </nav>
      </header>
      <div>
        {chapters.map(({ id, title, topic, notes }) => (
          <section key={id} id={id} aria-labelledby={`${id}-heading`}>
            <p className="category">{title}</p>
            <h2 id={`${id}-heading`}>{topic}</h2>
            {notes.map((note) => (
              <p key={note}>{note}</p>
            ))}
            <Link href={`/#${id}`}>View the diagram</Link>
          </section>
        ))}
      </div>
    </main>
  );
}
