# velora_realtime

Vendor-neutral HTTP cursor polling runtime. The host app maps endpoint, authentication, and response bodies in `fetch`, and persists cursor state in `readCursor`/`writeCursor`.

```yaml
dependencies:
  velora_realtime:
    path: packages/velora_realtime
```

Select polling explicitly when constructing `VeloraRealtimePoller(transport: VeloraRealtimeTransport.polling, ...)`; this release supports polling only. GET or POST is chosen inside the host `fetch` callback using `VeloraHttpClient`; the core has no HTTP dependency. Call `start()`, `offline()`, `resume()`, and `close()` from the host lifecycle; resume during an in-flight poll triggers another poll after it settles. Polling uses one timer, serial requests, drains pages, and retries with exponential delay bounded by `maxRetryDelay`. An advancing empty-page cursor is checkpointed before the drain stops so filtered records do not stall the next poll.

Cursor checkpointing occurs after all events in a page have been accepted. Pages containing events must advance the server-owned cursor, including terminal pages; an unchanged terminal empty page is valid. Stalled continuations and cycles within a 64-cursor history are rejected before that page is accepted or checkpointed; cursors are compared only for equality. If acceptance succeeds but the checkpoint write fails or the process crashes before it, events can be delivered again. Closing cannot cancel a fetch or cursor checkpoint callback that is already in flight; it prevents any further page work after that callback settles. Persist stable event IDs with app data and checkpoint atomically where possible; exactly-once effects across storage boundaries are not guaranteed. Cursor ordering and retention are server contracts.

`flutter test test/poller_test.dart test/http_integration_test.dart` covers deterministic lifecycle/failure behavior and real local HTTP GET/POST integration through `velora_http`.
