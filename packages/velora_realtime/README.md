# velora_realtime

Vendor-neutral HTTP cursor polling runtime. The host app maps endpoint, authentication, and response bodies in `fetch`, and persists cursor state in `readCursor`/`writeCursor`.

```yaml
dependencies:
  velora_realtime:
    path: packages/velora_realtime
```

Select polling explicitly when constructing `VeloraRealtimePoller(transport: VeloraRealtimeTransport.polling, ...)`; this release supports polling only. GET or POST is chosen inside the host `fetch` callback using `VeloraHttpClient`; the core has no HTTP dependency. Call `start()`, `offline()`, `resume()`, and `close()` from the host lifecycle. Polling uses one timer, serial requests, drains pages, and retries with exponential delay bounded by `maxRetryDelay`.

Cursor checkpointing occurs after all events in a page have been accepted. If acceptance succeeds but the checkpoint write fails or the process crashes before it, events can be delivered again. Persist stable event IDs with app data and checkpoint atomically where possible; exactly-once effects across storage boundaries are not guaranteed. Cursor ordering and retention are server contracts.

`flutter test test/poller_test.dart test/http_integration_test.dart` covers deterministic lifecycle/failure behavior and real local HTTP GET/POST integration through `velora_http`.
