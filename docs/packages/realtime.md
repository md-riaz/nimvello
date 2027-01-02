# nimvello_realtime

`nimvello_realtime` has cursor polling and raw live WebSocket connections. It depends on `nimvello_core` for its plugin and has no backend-protocol dependency. Live connections use the exactly pinned `resilient_ws 0.1.0` recovery package; see the [dependency decision](../decisions/realtime-package.md). The polling implementation is unchanged.

## Install

The package is unpublished. If your app uses a path or git source for `nimvello`, `nimvello install nimvello_realtime` derives the sibling `nimvello_realtime` source from that same checkout. With hosted `nimvello`, skip the unavailable hosted lookup first:

```sh
nimvello install --no-pub-get nimvello_realtime
```

Then replace the generated version entry in `pubspec.yaml` with a Git source and resolve it:

```yaml
nimvello_realtime:
  git:
    url: https://github.com/md-riaz/nimvello.git
    ref: main
    path: packages/nimvello_realtime
```

Run `flutter pub get` after adding the source. Pin a reviewed commit when deploying. A local checkout can use a path relative to the app, such as `../../packages/nimvello_realtime` for an app under `examples/`.

## App integration

`nimvello install nimvello_realtime` adds the dependency and passes `NimvelloRealtimePlugin()` to `Nimvello.boot()`. `NimvelloRealtime.realtime` returns `Realtime`, which opens live connections:

```dart
final connection = NimvelloRealtime.realtime.connection(
  endpoint: Uri.parse('wss://example.com/events'),
);
```

A class you test takes `Realtime`, or the `RealtimeConnection` it uses, in its constructor. Where there is no booted app, such as a background isolate, use `const WebSocketRealtime()`.

The poller, the recovery client and the durable sender are not registered: each belongs to one scope and takes the app's callbacks, so construct it in the app and inject it through [constructor injection](../architecture.md). The poller opens no connection of its own and needs no plugin. The app forwards connectivity and resume signals and calls `close()` on logout or quit. Await `close()` for the live connection or client. An app-owned plugin can register this teardown with `context.onBeforeLogout(...)`. See the [plugin lifecycle API](../plugins.md#nimvellocontext-api).

## Cursor polling

Construct `RealtimePoller(transport: RealtimeTransport.polling, ...)` explicitly.

The app owns the GET or POST request through a `RealtimeFetch` callback, including URL, authentication, body/response mapping, and server cursor semantics. Use `ApiHttpClient` there if desired; it is not a core dependency. The app also owns acceptance and cursor persistence callbacks.

`start()` begins immediately and then uses the configured interval. `offline()` cancels the timer and prevents new work; `resume()` schedules an immediate poll, including after any poll already in progress settles. Requests do not overlap. Each poll drains `hasMore` pages before waiting for the next interval. Failures retry with exponential backoff capped by `maxRetryDelay`. Pass `onError` to learn why a poll failed, whether the cursor store, `fetch`, or `accept` threw. `close()` is terminal; an in-flight fetch or cursor checkpoint callback cannot be cancelled and may finish, but no additional event acceptance, checkpoint, or request begins after it settles.

The checkpoint callback runs after all events in a page are accepted. A crash after acceptance but before durable checkpoint can replay that page, so delivery is at-least-once. Use stable event IDs and deduplicate with app-owned durable storage; atomically persist accepted effects and cursor when possible. Exactly-once effects across app and server crashes are not promised. Empty pages with `hasMore` stop draining to avoid a non-progressing server loop; an advancing empty-page cursor is checkpointed so the next scheduled poll can continue past filtered records. Pages containing events must advance the server-owned cursor, including terminal pages; an unchanged terminal empty page is valid. Stalled continuations and cursor cycles within a 64-cursor history are rejected before accepting the invalid page; cursors are compared only for equality, never sorted.

Package integration tests exercise real `ApiHttpClient` GET and POST requests against a local server. Endpoint and wire format stay in the host callback.

## Live connection contract

```dart
final connection = NimvelloRealtime.realtime.connection(
  endpoint: Uri.parse('wss://example.com/events'),
  tokenProvider: readCurrentToken, // FutureOr<String?>; called for every attempt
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

Hiding a window does not call `offline()` or close the connection.

`connection()` is lazy. `connect()` starts once; control methods return immediately, so observe `state`/`states` for completion. Streams are broadcast and do not replay prior values. States are `disconnected`, `connecting`, `connected`, `reconnecting`, `paused`, `unauthorized`, and `closed`. `connected` means the WebSocket upgrade succeeded, not that an application session or subscription has been accepted. `messages` carries `String` or immutable `List<int>` frames, without JSON decoding or vendor types. `send(frame)` throws a [`RealtimeException`](#failures) if disconnected or the frame is invalid, never queues, and provides no delivery acknowledgement. There is no automatic switch between polling and live transport.

`offline()` immediately invalidates the old socket and any pending credential/handshake result, and pauses the dependency's retries. Repeated offline/online signals are harmless. `online()` permits an immediate attempt if started; it does not prove reachability. `resume()` forces a new socket and new credentials when started and online; duplicate resume signals coalesce until that attempt opens or fails. Resume does not override offline state. `reconnect()` does nothing until the first explicit `connect()`; after startup it explicitly replaces even an in-flight attempt and is the credential-replacement seam. Resolve endpoint changes by closing the old instance and constructing a new one.

The dependency owns jittered exponential retry (default 1 second, doubling to a 30-second cap with 20% jitter), a 10-second handshake timeout, and consecutive attempt counting. By default it retries without limit, so an outage of any length ends when the server returns. Set `maxAttempts` to a positive number to give up after that many consecutive failures; success resets the count. Credential providers must bound their own asynchronous work. No Nimvello timer, heartbeat engine, outgoing queue, backend wire format, or second automatic reconnect loop is added.

Credentials are optional native bearer headers. Use `wss` for authenticated remote services; browsers do not support these headers. Return `null` only when anonymous connection is intended, or throw `const RealtimeUnauthorized()` to terminally reject a session. Post-upgrade close codes 4401/4403 yield `unauthorized`; policy close 1008 and an exhausted `maxAttempts` yield `closed`. Unknown upgrade errors, including HTTP 401/403, are indistinguishable from network errors and are retried like them, so reject a dead session through the token provider or a 4401/4403 close, or set `maxAttempts`. No exception-string parsing is used. Terminal states cannot be revived by connectivity or lifecycle signals; create a new instance after session recovery. `close()` is idempotent and terminal, and closes the streams; an unauthorized outcome remains visible.

`errors` exposes only `RealtimeFailure.connection`, `.unauthorized`, `.retryLimit`, or `.protocol`. Endpoint, token, raw error, stack trace and close reason are never included. Application frames deliberately contain application data; do not log them as diagnostics.

## Failures

`send` and a poll whose cursor does not advance throw or report a `RealtimeException`. Its `failure` is a `RealtimeFailure`, and it maps to a [`NimvelloFailure`](core.md#failures-and-results) without carrying a cause, so no endpoint or credential reaches a log. Errors of your own callbacks reach `RealtimePoller.onError` as they were thrown. Background failures of a connection, client or sender arrive on their `errors` stream.

## Test

`FakeRealtime` from `package:nimvello_realtime/testing.dart` opens no socket:

```dart
final realtime = FakeRealtime();
await Nimvello.testBoot(
  plugins: [NimvelloRealtimePlugin(realtime: realtime)],
);
```

Each connection it returns is a `FakeRealtimeConnection`, listed in `realtime.connections`: `open()` accepts the attempt, `receive(frame)` delivers a frame, `fail(failure)` reports one (`unauthorized` and `retryLimit` end the connection, as on a real one), and `sent` holds what was sent. The client and the sender work over it as over a real one.

## Durable outgoing mutations

Raw `RealtimeConnection.send` remains connected-only and unchanged. Apps that need durable outgoing delivery can opt into `DurableRealtimeSender` with an app-owned transactional `DurableRealtimeStore` and application-protocol encoder/ACK decoder:

```dart
final sender = DurableRealtimeSender(
  connection: connection,
  store: realtimeStore,
  createId: createCryptographicallyRandomId,
  encode: (mutation) => jsonEncode({
    'type': 'mutation',
    'scope': mutation.scope,
    'id': mutation.id,
    'payload': mutation.payload,
  }),
  decodeAck: (frame) {
    final value = jsonDecode(frame as String) as Map<String, Object?>;
    if (value['type'] != 'mutation_committed') return null;
    return RealtimeCommitAck(
      scope: value['scope']! as String,
      id: value['id']! as String,
    );
  },
);

await sender.start(sessionScope);
final mutationId = await sender.enqueue(jsonEncode(appPayload));
```

`enqueue` copies text or binary payloads and atomically persists the scope, generated stable ID, and immutable payload before sending. The store defines FIFO order within each scope. The sender loads only the oldest row, permits one in flight, and deletes it only after the decoded commit ACK matches both scope and ID. A disconnect leaves the row intact; the next connected generation sends the same ID and payload again. `errors` reports only `store`, `protocol`, or `transport`; an enqueue storage failure is also returned to its caller. Call `retry()` after a failure or when a commit ACK is overdue on an open socket. It resends the same unacknowledged mutation. If the ACK already arrived and removal failed, `retry()` attempts removal again without resending that mutation.

The backend contract is mandatory: `(scope, id)` is an idempotency key; committing the domain write and recording that key must be one server transaction; a duplicate request returns the same commit ACK without applying the write again; and the ACK is emitted only after commit. A socket write, receipt ACK, or optimistic echo is not a commit ACK. Without that backend transaction, retries after a lost ACK can duplicate effects.

The sender has a local session generation. `stop()` fences old callbacks, waits for already-queued sender/store work, and retains unacknowledged rows. `close()` also stops the sender and releases its subscriptions. Create a fresh sender and connection for the next authenticated session. To discard queued work during logout, clear the current scope after the sender has stopped:

```dart
context.onBeforeLogout('realtime_outbox', () async {
  try {
    await sender.close();
    await realtimeStore.clearScope(sessionScope);
  } finally {
    await connection.close();
  }
});
```

Late ACKs from an old account cannot delete the new account's row because scope and ID must both match the current in-flight mutation. Do not reuse the HTTP offline outbox for this contract: HTTP completion is not a correlated server commit ACK and its request ID is not automatically a realtime idempotency key.

### SQLite store shape

Keep the database adapter in the app layer so the app owns migrations and serialization. A `nimvello_db` migration can create this minimal table, and a store backed by `SqlDatabase.transaction`, `customStatement`, and `customSelect` can implement the three atomic methods:

```sql
CREATE TABLE realtime_outbox (
  sequence INTEGER PRIMARY KEY AUTOINCREMENT,
  scope TEXT NOT NULL,
  mutation_id TEXT NOT NULL,
  payload_kind INTEGER NOT NULL,
  payload TEXT NOT NULL,
  UNIQUE(scope, mutation_id)
);
CREATE INDEX realtime_outbox_scope_fifo
  ON realtime_outbox(scope, sequence);
```

`add` inserts one complete row in a transaction. `readOldest` selects `WHERE scope = ? ORDER BY sequence LIMIT 1`. `remove` deletes `WHERE scope = ? AND mutation_id = ?`. Store strings directly and encode binary payloads as base64 with `payload_kind` distinguishing them. Never overwrite a duplicate ID. If logout policy clears account-local queued work, call `sender.stop()` first and delete only that scope; otherwise retain the rows for the next authenticated session of the same account.

## Missed-event recovery client

`RealtimeClient` exclusively owns an injected `RealtimeConnection`
and serializes ordered history and live delivery for one immutable `scope`.
Construct it before connecting; use its lifecycle methods and close it on logout.
Use a separate scope and client for each account/tenant/history cursor domain.
Do not share the connection or checkpoint scope with another active client.

```dart
final client = RealtimeClient(
  connection: NimvelloRealtime.realtime.connection(endpoint: endpoint),
  scope: sessionScope,
  checkpoints: checkpointStore, // implements RealtimeCheckpointStore
  reconciler: historyAdapter, // implements RealtimeReconciler
  decode: decodeFrame, // Object -> RealtimeMessage?; null for control frames
  accept: persistEvent, // Future<void>; completes after durable acceptance
  onSubscribe: subscribeOnServer, // completes when subscription is ready
  onUnsubscribe: unsubscribeOnServer,
);
client.errors.listen(onSafeClientFailure);
await client.subscribe('orders', parameters: {'region': 'west'});
client.connect();
// Connectivity: client.offline(); client.online();
// OS resume: client.resume(); credentials changed: client.reconnect();
// Logout/quit: await client.close();
```

The dependency-free message envelope carries `id`, `topic`, `data`, and optional
`cursor`. IDs must be nonempty, stable, and unique across topics within the scope;
topics must be nonempty. The host owns payload validation and must not mutate
messages during delivery. The decoder owns wire formats and control frames.
Application delivery uses the awaited `accept` callback, not a broadcast stream:
stream listeners cannot acknowledge durable acceptance.

Each transition to `connected`, including initial connect, reconnect and resume,
reads `checkpoints.read(scope)` and calls `reconciler.fetchAfter(scope:, cursor:)`.
The reconciler must return complete ordered history after that cursor, supply a
non-null advancing cursor per event, and handle pagination, retention gaps, and
retention errors. Opaque cursors are compared
only for equality; null or repeated history cursors fail before that event is
accepted. A thrown retention error stops recovery rather than skipping history.
`connected` still describes the transport, not completion of reconciliation.

Live frames received during recovery wait behind history. A bounded ID cache
suppresses duplicate history/live acceptance (default `deduplicationCapacity:
1024`). History checkpoints are written after acceptance, including when the ID
was already accepted live. **Live frames never advance the checkpoint**: live
arrival does not establish contiguous history coverage. This intentionally
replays history on the next connection. Durable application ID uniqueness remains
required for cache eviction, restarts, and crashes between acceptance and cursor
persistence; this is not an exactly-once guarantee. `accept` must successfully
complete for an already durably applied ID too.

Read, fetch, acceptance, and checkpoint work is serial even across reconnects.
Lifecycle transitions invalidate stale work; an already running callback cannot
be cancelled. No later callback or checkpoint starts for that stale session.
`close()` is terminal and idempotent, detaches listeners and closes the owned
connection without waiting for host callbacks; a callback already in flight can
still finish, so the host must bound callbacks and scope their storage safely.

The optional `onSubscribe(topic, parameters)` and `onUnsubscribe(topic)` callbacks
own the backend protocol. Provide both to use `subscribe` and `unsubscribe`;
they may use the owned connection to send frames. The subscribe callback must
complete only when the subscription is ready, including any server acknowledgement
needed to avoid a history/live gap. Handle acknowledgements directly from the
connection stream: client delivery waits for readiness. The client tracks topics
in memory, restores them once on each connection, and waits for restoration before
fetching history. Calls made while connected are serialized with restoration;
disconnected changes take effect on the next connection. Parameters are shallowly
copied. Topics must be nonempty and unique; unsubscribe before replacing one.
Unsubscribing an unknown topic is a no-op. An in-flight callback cannot be cancelled.
Subscription callback failures stop delivery for that session and emit a safe
`subscription` error; explicit calls also complete with the original exception.
The desired topic set remains in effect for the next connection. A completed call
while disconnected, or invalidated by a connection change, does not acknowledge a
server operation.

Client `errors` carries only `transport`, `subscription`, `recovery`, `delivery`, or `overflow`
categories, never callback errors, payloads or credentials. A history failure,
live decode/accept failure, or inbound backlog exceeding `maxPendingFrames`
(default 256) stops delivery for that connection session. No cursor skips the
failed event. Fix the host failure, then explicitly `reconnect()` to retry from
the durable checkpoint, or let the next transport connection trigger recovery.
There is no client retry timer or outgoing mutation queue. Pass an optional
`RealtimeHeartbeat` to `connection(...)` to enable
application-level ping/pong idle-dead-connection detection (defaulting to
`{"type":"ping"}` every 25s and a 10s timeout; any inbound frame proves
liveness and `isPong` frames are consumed without reaching `messages`).
All limits must be positive. The host must bound history response size.

## Evidence and remaining scope

`dart analyze` and `flutter test` in `packages/nimvello_realtime` cover the polling regressions, eleven deterministic live-contract cases using fake time, and public native socket send/receive, bearer replacement and resume against loopback. Unit tests do not access the network or sleep; integration tests wait on events, not timing assumptions.

Client tests additionally use fake transports, completers and microtask flushing
to cover history/live overlap, acceptance/checkpoint failures, stale recovery,
serialized reconnect, bounded backlog, cursor validation and terminal close.

The `examples/desktop_readiness` app runs an isolated, in-memory client scenario
alongside its existing simulated work-item transport. Its simulation controls
stage events and forward connectivity and resume signals to the client; the
diagnostics view records subscription restoration and accepted events. Tests
exercise recovery and subscription restoration without a network. The scenario's
checkpoint and event history are in memory and are not the work-item store.

These slices establish transport/lifecycle/credential and missed-event recovery
seams needed by #59. A heartbeat policy and the broader #56 protocol API remain
open. No Windows hardware sleep/resume claim is made. Polling remains independently available.
Dependency selection and reused historical spike results are recorded in the
[ADR](../decisions/realtime-package.md).
