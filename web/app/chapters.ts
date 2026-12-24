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
      "Give each message its own AI agent. You describe that relationship once. With three messages, Katari starts three agents that can work in parallel.",
  },
  {
    id: "reactive",
    title: "Reactive",
    topic: "Changes to a running instance",
    notes: [
      "The parent tracks which message each agent is handling. If a message changes, the parent can send its agent a new set of inputs. A revision identifies that update so the parent can tell when the agent has applied it.",
      "Replacing a message is a different operation. In the diagram, the triangular message leaves and the diamond arrives. The parent stops B and starts D. A and C keep their original work, even though the collection has changed.",
    ],
    summary: "Respond to changes as they happen.",
    description:
      "Archive a message and its agent can stop. A new message gets a new agent. The others keep working.",
  },
  {
    id: "persistent",
    title: "Persistent",
    topic: "Instance lifetimes",
    notes: [
      "Each instance has its own lifetime. A parent can keep listening for messages while one child finishes, another works and a third waits for a person to respond.",
      "Follow the hatched bar for D. The agent drafts a reply on Monday and waits for approval until Friday. A and C can finish while D waits. The arrow above all three shows the parent continuing to accept new work.",
    ],
    summary: "Keep tasks alive for days or longer.",
    description:
      "One agent replies on Monday morning. Another waits until Friday for your approval. The parent component keeps listening for new messages after both conversations end.",
  },
  {
    id: "distributed",
    title: "Distributed",
    topic: "Endpoints and grants",
    notes: [
      "An endpoint is a participant in the Katari Protocol. In the diagram, endpoint 1 runs the parent. Endpoints 2, 3 and 4 each run one child. The lines show which instances the parent coordinates, even when they run on different machines.",
      "Suppose D needs to send a draft back. The parent can pass D a grant for a sink that accepts drafts. A sink receives events, and the grant gives D permission to use that particular sink. D can send its draft without getting access to the other conversations.",
    ],
    summary: "Connect agents across machines.",
    description:
      "Each agent can run at a different endpoint. The parent coordinates all three across the network. With the Katari Protocol, you can give each agent access to just the message it needs.",
  },
];
