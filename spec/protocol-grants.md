# Grants and delegation

A **Grant** lets one endpoint use a resource such as a Component or a Sink. A reference to that resource carries the Grant’s URI.

## Give an agent access

A mail app gives its reply agent a Grant for a draft Sink. The agent is the **holder**. It can send drafts to that Sink while the Grant is valid.

## Delegate to another endpoint

Suppose a storage service hosts the Sink and has already given the app access. The app can pass access on to the agent.

1. The app chooses a new `grantId` and calls `grant/derive` on the storage service, naming the agent as holder.
2. The service registers the derived Grant. The app gives the agent its URI.
3. The agent sends drafts directly to the service using `sink/emit`.

Revoking the original Grant also invalidates the Grants derived from it.
