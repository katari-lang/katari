# Components and instances

A **Component** describes a task an endpoint can start. An **Instance** is one run of that Component.

## Start a reply

A mail app calls `instance/init` with a reference to a reply Component, a new `instanceId` and the inputs for one message. The app acts as the **parent**. The service running the reply agent acts as the **child**.

## Keep replies separate

Open a second message and the app can start another Instance of the same Component. Each reply has its own instructions and lifetime. Closing the first message leaves the second reply running.

The parent chooses each `instanceId`. The child identifies an Instance by the parent’s identity and that ID together.
