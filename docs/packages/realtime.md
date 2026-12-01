# velora_realtime

`velora_realtime` is a standalone Dart runtime with cursor polling and raw live WebSocket connections. It has no Velora framework or backend-protocol dependency. Live connections use the exactly pinned `resilient_ws 0.1.0` recovery package; see the [dependency decision](../decisions/realtime-package.md). The polling implementation is unchanged.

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
    ref: main
    path: packages/velora_realtime
```

Run `flutter pub get` after adding the source. Pin a reviewed commit when deploying. A local checkout can use a path relative to the app, such as `../../packages/velora_realtime` for an app under `examples/`.

## Cursor polling

Construct `VeloraRealtimePoller(transport: VeloraRealtimeTransport.polling, ...)` explicitly.

The app owns the GET or POST request through a `VeloraRealtimeFetch` callback, including URL, authentication, body/response mapping, and server cursor semantics. Use `VeloraHttpClient` there if desired; it is not a core dependency. The app also owns acceptance and cursor persistence callbacks.

`start()` begins immediately and then uses the configured interval. `offline()` cancels the timer and prevents new work; `resume()` schedules an immediate poll, including after any poll already in progress settles. Requests do not overlap. Each poll drains `hasMore` pages before waiting for the next interval. Failures retry with exponential backoff capped by `maxRetryDelay`. `close()` is terminal; an in-flight fetch or cursor checkpoint callback cannot be cancelled and may finish, but no additional event acceptance, checkpoint, or request begins after it settles.

The checkpoint callback runs after all events in a page are accepted. A crash after acceptance but before durable checkpoint can replay that page, so delivery is at-least-once. Use stable event IDs and deduplicate with app-owned durable storage; atomically persist accepted effects and cursor when possible. Exactly-once effects across app and server crashes are not promised. Empty pages with `hasMore` stop draining to avoid a non-progressing server loop; an advancing empty-page cursor is checkpointed so the next scheduled poll can continue past filtered records. Pages containing events must advance the server-owned cursor, including terminal pages; an unchanged terminal empty page is valid. Stalled continuations and cursor cycles within a 64-cursor history are rejected before accepting the invalid page; cursors are compared only for equality, never sorted.

Package integration tests exercise real `VeloraHttpClient` GET and POST requests against a local server. Endpoint and wire format stay in the host callback.

## Live connection contract

```dart
final connection = VeloraRealtimeConnection(
  endpoint: Uri.parse('wss://example.com/events'),
  tokenProvider: readCurrentToken, // FutureOr<String?>; called for every attempt
  maxAttempts: 5,
);
final states = connection.states.listen(onConnectionState);
final frames = connection.messages.listen(onApplicationFrame);
final errors = connection.errors.listen(onSafeFailure);
connection.connect();
// On credential replacement: connection.reconnect();
// On loss/return of connectivity: connection.offline(); connection.online();
// On OS resume: connection.resume();
// On logout/quit: await connection.close(); then cancel host subscriptions.
```

Inject the `VeloraRealtimeConnection` interface into an app service or data source using the existing [constructor injection architecture](../architecture.md). The host owns lifecycle registration and logout teardown; the package imports no desktop plugin, GetX, or umbrella package. Hiding a window does not call `offline()` or close the connection.

The factory is lazy. `connect()` starts once; control methods return immediately, so observe `state`/`states` for completion. Streams are broadcast and do not replay prior values. States are `disconnected`, `connecting`, `connected`, `reconnecting`, `paused`, `unauthorized`, and `closed`. `connected` means the WebSocket upgrade succeeded, not that an application session or subscription has been accepted. `messages` carries `String` or immutable `List<int>` frames, without JSON decoding or vendor types. `send(frame)` throws if disconnected or the frame is invalid, never queues, and provides no delivery acknowledgement. There is no automatic switch between polling and live transport.

`offline()` immediately invalidates the old socket and any pending credential/handshake result, and pauses the dependency's retries. Repeated offline/online signals are harmless. `online()` permits an immediate attempt if started; it does not prove reachability. `resume()` forces a new socket and new credentials when started and online; duplicate resume signals coalesce until a connection opens. Resume does not override offline state. `reconnect()` does nothing until the first explicit `connect()`; after startup it explicitly replaces even an in-flight attempt and is the credential-replacement seam. Resolve endpoint changes by closing the old instance and constructing a new one.

The dependency owns jittered exponential retry (default 1 second, doubling to a 30-second cap with 20% jitter), a 10-second handshake timeout, and consecutive attempt counting. `maxAttempts` must be positive and defaults to 5; success resets the failure count. Credential providers must bound their own asynchronous work. No Velora timer, heartbeat engine, outgoing queue, backend wire format, or second automatic reconnect loop is added.

Credentials are optional native bearer headers. Use `wss` for authenticated remote services; browsers do not support these headers. Return `null` only when anonymous connection is intended, or throw `const VeloraRealtimeUnauthorized()` to terminally reject a session. Post-upgrade close codes 4401/4403 yield `unauthorized`; policy close 1008 and exhausted attempts yield `closed`. Unknown upgrade errors, including HTTP 401/403, are indistinguishable from network errors and retry only up to the configured limit. No exception-string parsing is used. Terminal states cannot be revived by connectivity or lifecycle signals; create a new instance after session recovery. `close()` is idempotent and terminal, and closes the streams; an unauthorized outcome remains visible.

`errors` exposes only `VeloraRealtimeFailure.connection`, `.unauthorized`, `.retryLimit`, or `.protocol`. Endpoint, token, raw error, stack trace and close reason are never included. Application frames deliberately contain application data; do not log them as diagnostics.

## Evidence and remaining scope

`dart analyze` and `flutter test` in `packages/velora_realtime` cover the polling regressions, eleven deterministic live-contract cases using fake time, and public native socket send/receive, bearer replacement and resume against loopback. Unit tests do not access the network or sleep; integration tests wait on events, not timing assumptions.

This slice establishes the transport/lifecycle/credential seam needed by #59. It does not ship the larger `VeloraRealtimeClient` protocol API proposed in #56, subscription restoration, a heartbeat policy, live reconciliation/checkpoints/deduplication, or desktop-readiness sample integration. No Windows hardware sleep/resume claim is made. Those release gates remain open; polling remains independently available. Dependency selection and reused historical spike results are recorded in the [ADR](../decisions/realtime-package.md).
