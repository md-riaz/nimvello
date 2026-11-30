# velora_realtime

`velora_realtime` is a standalone Dart polling runtime. Its core has no transport, backend, or Velora framework dependency. Add it to a host app and construct `VeloraRealtimePoller(transport: VeloraRealtimeTransport.polling, ...)`; polling is the only shipped transport in this release.

The app owns the GET or POST request through a `VeloraRealtimeFetch` callback, including URL, authentication, body/response mapping, and server cursor semantics. Use `VeloraHttpClient` there if desired; it is not a core dependency. The app also owns acceptance and cursor persistence callbacks.

`start()` begins immediately and then uses the configured interval. `offline()` cancels the timer and prevents new work; `resume()` schedules an immediate poll. Requests do not overlap. Each poll drains `hasMore` pages before waiting for the next interval. Failures retry with exponential backoff capped by `maxRetryDelay`. `close()` is terminal; an in-flight fetch or cursor checkpoint callback cannot be cancelled and may finish, but no additional event acceptance, checkpoint, or request begins after it settles.

The checkpoint callback runs after all events in a page are accepted. A crash after acceptance but before durable checkpoint can replay that page, so delivery is at-least-once. Use stable event IDs and deduplicate with app-owned durable storage; atomically persist accepted effects and cursor when possible. Exactly-once effects across app and server crashes are not promised. Empty pages with `hasMore` stop draining to avoid a non-progressing server loop. Stalled cursors and cursor cycles within a 64-cursor history are rejected before accepting the invalid page; cursors are compared only for equality, never sorted.

Package integration tests exercise real `VeloraHttpClient` GET and POST requests against a local server. Endpoint and wire format stay in the host callback.
