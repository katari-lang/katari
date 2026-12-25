# Instance lifetimes

Each Instance has its own lifetime. One reply can wait for approval while another finishes and the mail app continues to accept new messages.

## Request a stop

When the user closes a message, the parent sends `instance/dispose` for that reply. The child acknowledges the request and finishes cleaning up. It then sends a `disposed` event through `instance/report`.

## Release access

The parent tracks the Grants it lent to each Instance. Once the reply has stopped, the parent revokes its outstanding Grants. Other replies can still use their own Grants for the same Sink.
