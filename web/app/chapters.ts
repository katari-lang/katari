export const chapters = [
  {
    id: "declarative",
    title: "Declarative",
    topic: "Components and instances",
    href: "/docs/protocol/instances",
    summary: "Describe how AI agents work together.",
    description:
      "Describe how agents depend on each other. Katari can run independent branches in parallel.",
  },
  {
    id: "reactive",
    title: "Reactive",
    topic: "Revisions",
    href: "/docs/protocol/revisions",
    summary: "Respond to changes as they happen.",
    description:
      "When inputs change, the parts that depend on them can change too. The rest keep running.",
  },
  {
    id: "persistent",
    title: "Persistent",
    topic: "Instance lifetimes",
    href: "/docs/protocol/lifetimes",
    summary: "Keep tasks alive for days or longer.",
    description:
      "Each agent has its own lifetime. One can finish in seconds while another waits for days.",
  },
  {
    id: "distributed",
    title: "Distributed",
    topic: "Grants and delegation",
    href: "/docs/protocol/grants",
    summary: "Connect agents across machines.",
    description:
      "The same relationships hold across machines. Give each agent access only to what it needs.",
  },
];
