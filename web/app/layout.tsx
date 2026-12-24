import type { Metadata } from "next";
import type { ReactNode } from "react";
import "./style.css";

export const metadata: Metadata = {
  title: "Katari — orchestrate everything",
  description:
    "Katari is a language for orchestrating AI agents. Explore the language, toolchain, runtime, and protocol.",
  robots: { index: false, follow: false },
  icons: { icon: "/assets/katari.svg" },
};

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

export default function RootLayout({ children }: { children: ReactNode }) {
  return (
    <html lang="en" data-scroll-behavior="smooth" suppressHydrationWarning>
      <head>
        <script>{`try {
          const theme = localStorage.getItem("katari-theme");
          if (theme === "light" || theme === "dark") document.documentElement.dataset.theme = theme;
        } catch {}`}</script>
      </head>
      <body id="top">
        <Symbols />
        {children}
      </body>
    </html>
  );
}
