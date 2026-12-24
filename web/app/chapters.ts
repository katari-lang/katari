export const chapters = [
  {
    id: "declarative",
    title: "Declarative",
    topic: "Components and instances",
    notes: [
      "A component describes a piece of work you can start more than once. Each time you start it, you get an instance with its own inputs and lifetime.",
      "Imagine a mail app that needs one reply per message. The hollow square represents the parent, the part of the app that manages replies. It uses one reply component for all three messages. The circle, triangle and square identify three different messages and the three instances working on them.",
    ],
    summary: "Describe how AI agents work together.",
    description:
      "Describe how agents depend on each other. Katari can run independent branches in parallel.",
  },
  {
    id: "reactive",
    title: "Reactive",
    topic: "Changes to a running instance",
    notes: [
      "In a mail app, the parent tracks which message each agent is handling. If a message changes, the parent can send its agent a new set of inputs. A revision identifies that update so the parent can tell when the agent has applied it.",
      "When one message replaces another, the parent stops the old agent and starts a new one. In the diagram, the faded shape shows the previous message on the left and its agent on the right. The circle and square keep working.",
    ],
    summary: "Respond to changes as they happen.",
    description:
      "When inputs change, the parts that depend on them can change too. The rest keep running.",
  },
  {
    id: "persistent",
    title: "Persistent",
    topic: "Instance lifetimes",
    notes: [
      "Each instance has its own lifetime. A parent can keep listening for messages while one child finishes, another works and a third waits for a person to respond.",
      "The diamond marks an agent drafting a reply. The hatched part of its timeline shows the wait for approval. Both other agents finish before the reply is approved. The arrow above all three shows the parent continuing to accept new work.",
    ],
    summary: "Keep tasks alive for days or longer.",
    description:
      "Each agent has its own lifetime. One can finish in seconds while another waits for days.",
  },
  {
    id: "distributed",
    title: "Distributed",
    topic: "Sharing access",
    notes: [
      "An endpoint is a participant in the Katari Protocol. The dotted curves separate four endpoints. The hollow square in the center is the parent. Each solid shape is a child on another endpoint. The solid lines show which instances the parent coordinates.",
      "Suppose a remote agent needs to send a draft back. The parent can give it a grant for a sink that accepts drafts. A sink receives events. The grant lets that agent send a draft to that sink without giving it access to the other conversations.",
    ],
    summary: "Connect agents across machines.",
    description:
      "The same relationships hold across machines. Give each agent access only to what it needs.",
  },
];
