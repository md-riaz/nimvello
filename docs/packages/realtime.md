# velora_realtime

`velora_realtime` is a standalone Dart polling runtime. Its core has no transport, backend, or Velora framework dependency. Add it to a host app and construct `VeloraRealtimePoller(transport: VeloraRealtimeTransport.polling, ...)`; polling is the only shipped transport in this release.

## Install

The package is unpublished. If your app uses a path or git source for `velora`, `velora install velora_realtime` derives the sibling `velora_realtime` source from that same checkout. With hosted `velora`, skip the unavailable hosted lookup first:

```sh
velora install --no-pub-get velora_realtime
```

Then replace the generated version entry in `pubspec.yaml` with a Git source and resolve it:

```yaml
velora_realtime:
  git:
    url: https://github.com/md-riaz/velora-flutter.git
    ref: 9ee019d8ce942853fa08c27b0d6380bc41ae0ad1
    path: packages/velora_realtime
```

This immutable ref installs the currently GitHub-published package from merge #113. It does not include the terminal cursor replay fix described below; that behavior becomes available only after these local follow-up commits are published.

Run `flutter pub get` after adding the source. A local checkout can use a path relative to the app, such as `../../packages/velora_realtime` for an app under `examples/`.

The app owns the GET or POST request through a `VeloraRealtimeFetch` callback, including URL, authentication, body/response mapping, and server cursor semantics. Use `VeloraHttpClient` there if desired; it is not a core dependency. The app also owns acceptance and cursor persistence callbacks.

`start()` begins immediately and then uses the configured interval. `offline()` cancels the timer and prevents new work; `resume()` schedules an immediate poll, including after any poll already in progress settles. Requests do not overlap. Each poll drains `hasMore` pages before waiting for the next interval. Failures retry with exponential backoff capped by `maxRetryDelay`. `close()` is terminal; an in-flight fetch or cursor checkpoint callback cannot be cancelled and may finish, but no additional event acceptance, checkpoint, or request begins after it settles.

The checkpoint callback runs after all events in a page are accepted. A crash after acceptance but before durable checkpoint can replay that page, so delivery is at-least-once. Use stable event IDs and deduplicate with app-owned durable storage; atomically persist accepted effects and cursor when possible. Exactly-once effects across app and server crashes are not promised. Empty pages with `hasMore` stop draining to avoid a non-progressing server loop; an advancing empty-page cursor is checkpointed so the next scheduled poll can continue past filtered records. Pages containing events must advance the server-owned cursor, including terminal pages; an unchanged terminal empty page is valid. Stalled continuations and cursor cycles within a 64-cursor history are rejected before accepting the invalid page; cursors are compared only for equality, never sorted.

Package integration tests exercise real `VeloraHttpClient` GET and POST requests against a local server. Endpoint and wire format stay in the host callback.
