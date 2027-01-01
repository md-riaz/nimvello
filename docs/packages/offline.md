# nimvello_offline

The queue accepts a `ApiHttpClient`, including the umbrella's
`NimvelloApiService`, and uses `NimvelloStorage` for persistence. The
plugin resolves the shared HTTP client registered by `Nimvello.boot`.

**What you'll do:** Install the first official Nimvello package, wire it into `Nimvello.boot`, and use it to detect connectivity and queue writes made while offline.

---

## What it does

`nimvello_offline` is the reference implementation of a [Nimvello plugin](../plugins.md): a self-contained package that proves the plugin contract end-to-end. It adds two things to a booted app:

- **`ConnectivityService`** — a reactive `isOnline` flag backed by `connectivity_plus`, plus an `onOnline` hook that fires exactly once per offline → online transition.
- **`OfflineRequestQueue`** — persists write requests (`POST`/`PUT`/`PATCH`/`DELETE`) that fail with a connection-level error, and replays them in order once connectivity returns.

The two are wired together automatically: an `OfflineQueueInterceptor` on the shared `NimvelloApiService` queues failed writes, and the queue flushes whenever `ConnectivityService` reports a reconnect.

## Install

```bash
nimvello install nimvello_offline
```

This adds the dependency and wires `NimvelloOfflinePlugin()` into `Nimvello.boot()`. Connectivity is first checked after the first frame, and until then the app counts as online. Queued writes from an earlier run are sent then, also when the check fails. Any write that fails with a connection error is queued for replay.

For a list that also opens and changes without a connection, run `nimvello make:module notes --offline` instead. It installs what it needs and writes the table, the pages, and the sync. See [Offline-first](#offline-first-reactive-local-store--write-sync).

## Boot

```dart
import 'package:nimvello/nimvello.dart';
import 'package:nimvello_offline/nimvello_offline.dart';

await Nimvello.boot(
  config: myConfig,
  plugins: [NimvelloOfflinePlugin()],
);
```

## Using it

```dart
import 'package:nimvello_offline/nimvello_offline.dart';

// Reactive: rebuild a widget whenever connectivity changes.
Obx(() => NimvelloOffline.isOnline
    ? const Icon(Icons.cloud_done)
    : const Icon(Icons.cloud_off));

// One-shot check.
if (!NimvelloOffline.isOnline) {
  showSnackBar('You are offline — changes will sync automatically.');
}

// Inspect or manipulate the queue directly.
final pendingCount = NimvelloOffline.queue.pending.length;
await NimvelloOffline.queue.flush(); // force a replay attempt
```

Queued writes persist across app restarts (backed by `NimvelloStorage`), and are cleared when the user logs out.

### When the token expires

Nobody chose to log out when a [token expires](../auth.md#when-the-token-expires), so the queued writes stay on the device, also when the app restarts. What happens next depends on who signs in:

- **The same user:** the writes are sent, in order.
- **Another user:** the writes of the first user are dropped and never sent.
- **Nobody:** they wait, and `flush()` leaves them alone.

Each write remembers `AuthService.userId`, which is `id` or `uuid` in the user's `toJson()`. If your user model has neither, set `AuthConfig(userIdExtractor: ...)`. The id can also arrive later, with `Nimvello.auth.me()`: kept writes wait until it is known. Without an id, nothing tells two users apart, so the writes are dropped when the token expires.

With an [auth driver](../auth.md#custom-drivers) whose `http` is `null`, the app signs these requests itself. A write that gets a 401 stays queued and the flush stops there; call `NimvelloOffline.queue.flush()` once you have a new credential.

A write that gets a 401 right after a login is discarded, because the new token can't be the reason. That 401 still ends the session once more. Tables in `NimvelloDbPlugin(clearOnLogout: ...)` are cleared on an expired token too: their rows are gone from the device until you load them again, but the queued writes are still sent.

## How replay works

`OfflineRequestQueue.flush()` replays queued requests strictly in order, through the same `NimvelloApiService` used everywhere else in the app (so auth headers and interceptors still apply). It never throws, and it never reorders the writes of one user. A write that waits for its user doesn't hold back what a guest writes. A transient failure — no connectivity, a 5xx server error, or a `408`/`429` response — halts the flush immediately and leaves that item and everything behind it queued. While there is a connection, the queue tries again after 5 seconds, then 10, and so on up to every 5 minutes; a reconnect tries at once. A logout stops the retries. Set `retryDelay` and `maxRetryDelay` on an `OfflineRequestQueue` that you make yourself. A call during a replay waits for it. An answer with `success: false` is a refusal, also with a 2xx status. A permanent `4xx` response (any other client error except a [401 that ends the session](#when-the-token-expires) — the request can never succeed as-is, a "poison pill") is discarded, and the flush continues with the next item.

A replay waits up to 2 minutes for the answer, or `receiveTimeout` if that is longer. After a timeout the timer tries again up to 3 more times. The write then stays queued, and the next `flush()` sends it: a reconnect, the next offline-first write, or the next app start. Set `replayTimeout` and `maxTimeoutRetries` on an `OfflineRequestQueue` that you make yourself. A replay runs your interceptors again, with the path that the write was made with.

A write whose body isn't JSON, for example with a `DateTime`, or that can't be saved, is not queued: `enqueue` throws, and `OfflineFirstRepository` undoes the local change. A write that you make while a replay runs is queued like any other.

### Requests that are never queued

The login, logout, and `me` endpoints, and every request sent with `userScoped: false`, are not queued: a registration, a password reset, or a token refresh carries secrets, and the queue stores bodies as plain text. They fail like without the plugin, so let the user try again. Neither is a write made while a sign-in runs, because a [custom driver's](../auth.md#custom-drivers) sign-in request can carry a password.

To queue one that carries no secret, name its path: `NimvelloOfflinePlugin(unscopedPathsToQueue: {'/feedback'})`. It is replayed with `userScoped: false` too, so without the token. A request that you send with `api.dio` is user-scoped unless you pass `options: Options(extra: {ApiHttpClient.userScopedExtra: false})`.

### Your server must apply a write only once

A connection can fail after the server applied a write, and the queue then sends it again. So the queue gives each write a UUID, saves it with the write, and sends it as the `Idempotency-Key` header with every attempt, also the first one.

Your server has to use it: remember the key, per user, with the response, and answer a repeated key with that response without applying the write again. While the first attempt is still running, answer `429`, which the queue retries. A `409` or another `4xx` drops the write. Keep keys for as long as a device can stay offline. Without this on the server, a write can be applied twice.

The header that the queue adds doesn't make `RetryInterceptor` repeat a write. A header that you set yourself does, and the write is still queued once.

For a web app on another origin, add `Idempotency-Key` to `Access-Control-Allow-Headers`, otherwise the browser blocks every write. If you can't change the server, use a header that it already allows, or send none:

```dart
NimvelloOfflinePlugin(idempotencyHeader: 'X-Request-Id') // another name
NimvelloOfflinePlugin(idempotencyHeader: null) // no header
```

Without the header, a write can be applied twice.

### Tell the user about a refused write

The user saw "saved", but the server can still refuse the write later, for example with a 422. Say so with `onRejected`; without it, the only trace is a line in the debug console. `make:module --offline` wires this:

```dart
NimvelloOfflinePlugin(
  onRejected: (request, error) => Nimvello.feedback.error(error.toFailure().message),
)
```

## Offline-first: reactive local store + write sync

`nimvello_offline` bundles [`nimvello_db`](db.md) as its reactive local store engine, and layers an **offline-first repository** on top: `OfflineFirstRepository<T, ID>`. This is the offline-first (Dexie-in-a-browser-style) pattern, as opposed to the read-through cache pattern `nimvello_db`'s `CachedRepository` implements on its own (see the contrast below).

- **Reads are reactive and local-first.** The bound `DbTable` is the source of truth for every read — `watchAll()` / `watchQuery(...)` / `watchFind(id)` return Streams that emit immediately and re-emit on every local write, so UI bound to them updates instantly and works fully offline.
- **Writes are optimistic-local, then synced.** `store` / `update` / `destroy` write to the local table *first* (so the UI updates immediately), then enqueue the write onto the same `OfflineRequestQueue` this package already ships, so it's delivered to the server over the usual REST routes rooted at an `endpoint` you supply: create → `POST {endpoint}`, update → `PUT {endpoint}/{id}`, delete → `DELETE {endpoint}/{id}`. If already online, a flush is kicked off immediately; otherwise it waits for the next reconnect, exactly like any other queued write.

- **`pull()` brings the server's records.** It sends the waiting writes, then makes the local table match `GET {endpoint}`.

### Generate it

```bash
nimvello make:module notes --offline title body:text:nullable
```

This writes a module whose list, create, edit, and delete work without a connection, and the migration for its table. See [what it writes](../scaffolding.md#a-module-that-works-offline). The rest of this section explains the parts, for apps that write them by hand.

### Write it by hand

Building one requires both `NimvelloDbPlugin()` and `NimvelloOfflinePlugin()` to have booted, since it resolves a `DbTable` (from `nimvello_db`) alongside the `OfflineRequestQueue` / `ConnectivityService` this package registers:

```dart
import 'package:flutter/material.dart';
import 'package:nimvello/nimvello.dart';
import 'package:nimvello_db/nimvello_db.dart';
import 'package:nimvello_offline/nimvello_offline.dart';

await Nimvello.boot(
  config: myConfig,
  plugins: [
    NimvelloDbPlugin(migrations: [CreateTodosTable()]),
    NimvelloOfflinePlugin(),
  ],
);

final todos = NimvelloOffline.offlineFirst<TodoModel, String>(
  table: NimvelloDb.table<TodoModel, String>(
    table: 'todos',
    fromMap: TodoModel.fromJson,
    toMap: (todo) => todo.toJson(),
  ),
  endpoint: 'todos',
);

// Bind straight to the reactive stream -- this is the whole point.
StreamBuilder<List<TodoModel>>(
  stream: todos.watchAll(),
  builder: (context, snapshot) {
    final items = snapshot.data ?? const [];
    return ListView(children: [for (final t in items) Text(t.title)]);
  },
);

// Saved here and shown at once, sent when there is a connection. store() adds
// a UUID as the id.
await todos.store({'title': 'Buy milk'});

// When the list opens, and on a refresh.
await todos.pull();
```

Five things to keep in mind:

- **`fromMap` reads both the table and the server's JSON.** SQLite has no booleans, so read one as `row['done'] == 1 || row['done'] == true`, and write it as 1 or 0.
- **The app makes the ids**, because the server can't give one to a record that is made offline. `store()` adds a UUID when the id type is `String`. Your API has to accept the `id` it receives. With another id type, put the id in the data yourself.
- **`pull()` deletes local records that the server doesn't list.** `GET {endpoint}` therefore has to answer all records of the user, as a list or under `data`. If it answers in pages, override `fetch()` and collect them. A record with a write that still waits is left alone.
- **The last write wins.** Two devices that edit the same record offline overwrite each other's fields.
- **`toMap` returns every column, also when it is `null`.** `pull()` keeps the value of a column that the map leaves out, so a field that the server cleared would stay. See [`upsert`](db.md).

`pull()` waits for the first connectivity check, so a page that opens during startup can call it. It does nothing while offline and throws when the request fails, so call it inside `run()`. For live updates, write what a websocket brings into the same `DbTable`; every open `watch*` stream shows it.

Compare with `nimvello_db`'s `CachedRepository`: that one is **network-first**, read-through caching — reads always try the remote API first and fall back to the local cache only when offline. `OfflineFirstRepository` is the opposite — local-first for both reads and writes — so reach for it when the local store, not the server, should be what the UI renders.

## Testing without platform plugins

`nimvello_offline` is unit-testable without `connectivity_plus`'s platform channels: `NimvelloOfflinePlugin(source: ...)` accepts any `ConnectivitySource`, so tests can inject a fake that pushes connectivity events on demand instead of touching a real device radio.

The package ships one ready-made: `ToggleConnectivitySource`, a `ConnectivitySource` you flip programmatically with `setOnline(bool)`. Reach for it in tests, in demos/previews that simulate connectivity drops, or in a real app that exposes a manual "work offline" toggle — `NimvelloOfflinePlugin(source: ToggleConnectivitySource())` wires it in just like any other source.

---

**See also:** [Plugins →](../plugins.md) for the `NimvelloPlugin` / `NimvelloContext` contract this package implements, and [API Client →](../api-client.md) for `ApiInterceptor`.
