# Revisions

A **revision** describes the complete inputs for an Instance at a point in time. The initial inputs have revision number `rev` 0.

## Replace the inputs

The parent sends `instance/revise` each time the instructions change. The message includes the full set of arguments, including type arguments.

1. Revision 1 asks for a short reply.
2. Revision 2 asks for a short reply that mentions Friday’s deadline.

The child can apply revision 2 directly, even if revision 1 is still in transit.

## Track the applied revision

The child sends a `revised` event through `instance/report` with the number it applied. The parent can now distinguish the inputs it requested from those the child has applied.

When the child applies revision 2, it sends these parameters with `instance/report`.

```json
{
  "instanceId": "0191e7a0-7c3a-7b1e-8d2f-3a4b5c6d0003",
  "event": {
    "kind": "revised",
    "rev": 2
  }
}
```
