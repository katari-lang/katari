import type { ComponentProps, ReactNode } from "react";

export function Button({ className = "", ...props }: ComponentProps<"button">) {
  return <button type="button" className={`panel ${className}`} {...props} />;
}

/** A navigation action with a trailing symbol from the site's icon set. */
type ButtonLinkProps = {
  href: string;
  icon: "book" | "arrow";
  primary?: boolean;
  children: ReactNode;
};

export function ButtonLink({ href, icon, primary, children }: ButtonLinkProps) {
  return (
    <a className={primary ? "panel button primary" : "panel button"} href={href}>
      {children}{" "}
      <svg aria-hidden="true">
        <use href={`#${icon}`} />
      </svg>
    </a>
  );
}

/** An in-page destination with a short description. */
type CardLinkProps = {
  href: `#${string}`;
  title: string;
  children: ReactNode;
};

export function CardLink({ href, title, children }: CardLinkProps) {
  return (
    <a className="panel card" href={href}>
      <strong>{title}</strong>
      <span>{children}</span>
      <svg className="down" aria-hidden="true" viewBox="0 0 24 14">
        <path d="M2 2l10 10L22 2" fill="none" stroke="currentColor" strokeWidth="1.4" />
      </svg>
    </a>
  );
}
