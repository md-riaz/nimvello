# nimvello_realtime

Vendor-neutral cursor polling, raw live WebSocket connections, and missed-event recovery coordination. The host injects backend protocols, authentication, history, acceptance and persistence. See the [package guide](../../docs/packages/realtime.md) and [dependency decision](../../docs/decisions/realtime-package.md).

```yaml
dependencies:
  nimvello_realtime:
    path: packages/nimvello_realtime
```

Select polling explicitly when constructing `NimvelloRealtimePoller(transport: NimvelloRealtimeTransport.polling, ...)`. GET or POST is chosen inside the host `fetch` callback using `NimvelloHttpClient`; the poller has no HTTP dependency. Call `start()`, `offline()`, `resume()`, and `close()` from the host lifecycle; resume during an in-flight poll triggers another poll after it settles. Polling uses one timer, serial requests, drains pages, and retries with exponential delay bounded by `maxRetryDelay`. An advancing empty-page cursor is checkpointed before the drain stops so filtered records do not stall the next poll.

Cursor checkpointing occurs after all events in a page have been accepted. Pages containing events must advance the server-owned cursor, including terminal pages; an unchanged terminal empty page is valid. Stalled continuations and cycles within a 64-cursor history are rejected before that page is accepted or checkpointed; cursors are compared only for equality. If acceptance succeeds but the checkpoint write fails or the process crashes before it, events can be delivered again. Closing cannot cancel a fetch or cursor checkpoint callback that is already in flight; it prevents any further page work after that callback settles. Persist stable event IDs with app data and checkpoint atomically where possible; exactly-once effects across storage boundaries are not guaranteed. Cursor ordering and retention are server contracts.

For live native connections, construct `NimvelloRealtimeConnection(endpoint: uri, tokenProvider: readCurrentToken)`, listen to `states`, `messages` and `errors`, then call `connect()`. `resilient_ws 0.1.0` owns sockets and automatic bounded retries; Nimvello maps state and safe error categories, pauses offline, forces a fresh socket on resume, and refreshes bearer credentials before each attempt. `send` accepts text or binary frames only while connected and never queues. Explicit close and terminal failures require a new instance.

For missed-event recovery, construct `NimvelloRealtimeClient` with an exclusively owned connection, immutable scope, `NimvelloRealtimeCheckpointStore`, `NimvelloRealtimeReconciler`, frame decoder and awaited `accept` callback. It reconciles after each connection, buffers live frames behind history, and suppresses recently accepted stable IDs. Only ordered history advances checkpoints, after acceptance; live delivery alone cannot prove contiguous coverage. The host supplies durable ID uniqueness, pagination and retention handling. Recovery/delivery/backlog failures stop delivery until the next connection; explicit `reconnect()` retries without adding a timer. See the guide for bounds, lifecycle fencing, and crash semantics.

This is a recovery slice of #56, not completion of #59: subscription protocols, heartbeat configuration, endpoint replacement and real Windows sleep/resume evidence remain outside this release. Header authentication is native-only. Unknown handshake failures (including HTTP 401/403) receive at most `maxAttempts` consecutive attempts (default 5); structured authentication rejection is supported through the credential provider and post-upgrade 4401/4403 close codes. The selected dependency is recently maintained but young; see the decision record for audit evidence and limitations.

Run `dart analyze` and `flutter test` here. Live unit tests use fake time and the dependency's connector seam; socket and HTTP integration tests use loopback only. The polling implementation and contract remain unchanged.
