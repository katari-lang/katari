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

export default function RootLayout({ children }: { children: ReactNode }) {
  return (
    <html lang="en" data-scroll-behavior="smooth">
      <body>{children}</body>
    </html>
  );
}
