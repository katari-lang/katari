# Katari Protocol

Katari Protocol defines how **endpoints** start and update work, exchange events, and end a task. Consider two endpoints, a mail app and a service that drafts replies.

## Start a task

The service offers a **Component** for drafting replies. For each message, the app starts a separate **Instance** of that Component with `instance/init`.

The app passes the message, the instructions, and a reference to a **Sink** where it wants the draft delivered. The reference identifies a **Grant** that lets the service send events to that Sink.

## Update the instructions

The user adds “Keep it short” and then “Include Friday’s deadline.” Each `instance/revise` carries all the inputs and a revision number. Revision 2 contains both instructions, so the agent can apply it directly and report revision 2 through `instance/report`.

## Receive the draft

The agent sends the draft as an event with `sink/emit`. A successful response means the Sink accepted the draft. The user can review it before sending the email.

## Stop the task

When the user closes the message, the app requests shutdown with `instance/dispose`. The service finishes cleanup and reports `disposed`. The app revokes the Grant it lent for this Instance. Other messages keep their own Grants.

[Quint scenarios](./quint/scenarios.qnt) · [JSON Schema](./schema/katari-protocol.schema.json)
