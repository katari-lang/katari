# Sinks and events

A **Sink** receives events. The endpoint that provides it decides what type of value each event carries.

## Send a draft

The parent passes a reference to a draft Sink when it starts the reply agent. The agent uses `sink/emit` to send the text of a reply. A successful response means the Sink accepted the event. The user can still edit the draft before sending the email.

## Choose what crosses the boundary

An event can carry a value such as text or bytes. References to resources travel through Instance arguments. This keeps the parent in control of which resources the child can use.
