# nimvello_offline

The outbox sends through the `ApiClient` that `Nimvello.boot` registered, and
keeps its writes in the database of [`nimvello_db`](db.md).

**What you'll do:** Install the first official Nimvello package, wire it into `Nimvello.boot`, and use it to detect connectivity and to send writes made while offline.

---

## What it does

`nimvello_offline` is the reference implementation of a [Nimvello plugin](../plugins.md): a self-contained package that proves the plugin contract end-to-end. It adds two things to a booted app:

- **`ConnectivityService`** — a reactive `isOnline` flag backed by `connectivity_plus`, plus an `onOnline` hook that fires exactly once per offline → online transition.
- **`Outbox`** — writes (`POST`/`PUT`/`PATCH`/`DELETE`) that are stored in the app's database together with the local change they belong to, and sent when there is a connection.

A write goes through the outbox only when you put it there, with `outbox.commit` or an [`OfflineFirstRepository`](#offline-first-reactive-local-store--write-sync). A plain `api.post` made offline throws an `ApiException` with `isConnectionError`, like without the plugin; `run()` turns it into a `NetworkFailure`, or a `TimeoutFailure` on a timeout.

## Install

```bash
nimvello install nimvello_offline
```

This adds `nimvello_offline` and `nimvello_db`, and wires both plugins into `Nimvello.boot()`. On the web, `nimvello_db` needs its [two files in `web/`](db.md#cross-platform). Connectivity is first checked after the first frame, and until then the app counts as online. Writes from an earlier run are sent then, also when the check fails.

For a list that also opens and changes without a connection, run `nimvello make:module notes --offline` instead. It installs what it needs and writes the table, the pages, and the sync. See [Offline-first](#offline-first-reactive-local-store--write-sync).

## Boot

```dart
import 'package:nimvello/nimvello.dart';
import 'package:nimvello_db/nimvello_db.dart';
import 'package:nimvello_offline/nimvello_offline.dart';

await Nimvello.boot(
  config: myConfig,
  plugins: [NimvelloDbPlugin(), NimvelloOfflinePlugin()],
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

// A write, stored with the local change: both happen, or neither.
await NimvelloOffline.outbox.commit(
  local: () => notes.upsert(data),
  op: OutboxOp.post('notes', body: data, record: 'notes/${data['id']}'),
);

// What still waits, and what the server refused.
final waiting = await NimvelloOffline.outbox.entries(state: OutboxState.pending);
await NimvelloOffline.outbox.flush(); // send now
```

`local` must write to the app's database. It must not call `commit`, `logout`, `signIn` or `me`, and don't call `commit` inside a transaction of your own: each would wait for the other. The body must be JSON and is stored as plain text, so it must not carry a password or a token. `record` names the local row as `"<table>/<primary key>"`. `userScoped: false` sends a write without the session's token.

## Sending

The outbox sends one write at a time, oldest first, and never throws. What the server answers decides what happens to the write:

| Answer | Write |
|---|---|
| `2xx`, unless `success` is `false` | deleted |
| no connection, timeout, `408`, `429`, `5xx` | stays pending; sending stops and is tried again after 5 seconds, then 10, and so on up to every 5 minutes, and at a reconnect |
| `401` | stays pending and sending stops; see [the session](#sessions-and-logout) |
| another `4xx`, or `success: false` | kept as failed until you call `retry` or `discard` |

A failed write holds back the later writes of the same `record`, so that they don't reach the server out of order. Writes of other records go on. With an `ApiHttpClient`, a receive timeout shorter than 2 minutes (`receiveTimeout` of the outbox) is raised to that for its writes; a longer or disabled one stays as it is. Another `ApiClient` keeps its own timeouts.

### Tell the user about a refused write

The user saw "saved", but the server can still refuse the write later, for example with a `422`. Watch the outbox and say so:

```dart
listenStream(NimvelloOffline.outbox.watch(state: OutboxState.failed), (failed) {
  for (final entry in failed) {
    // Answers true once for each refusal, however often the page opens.
    if (!NimvelloOffline.outbox.markReported(entry.id)) continue;
    Nimvello.feedback.error(entry.failure!.message);
  }
});
```

`entry.failure` has the `status`, the `message` and the field `errors`. Don't discard the write there: a refused create would lose what the user typed. Let the user choose:

- `outbox.retry(entry.id)` sends it again.
- `outbox.discard(entry.id)` deletes this write only. The writes that it held back are sent next, and the local change stays until the next `pull()` brings the server's version back.
- `outbox.discardWhere((op) => op.record == record)` deletes every write of a record without sending one in between.
- `OfflineFirstRepository.discard(id)` does that and then pulls. Use it for a refused create, whose later writes must not reach a server that never had the record: it also removes the local row, without a connection too.

`OfflineFirstRepository.watchRefused()` gives the refused write of each record of a repository by its id. A later save of such a record waits behind the refused write, so don't offer to edit it before the user has chosen. Without any listener, a refused write stays in the database and nothing is shown.

The pages of [`make:module --offline`](../scaffolding.md) do all this for their own records: the list marks a record as not saved, and the page that would edit it shows the server's message with Retry and Discard instead of the form. A refused delete, whose row is gone, is listed above the table.

### Your server must apply a write only once

A connection can fail after the server applied a write, and the outbox then sends it again. So every write has a UUID, which is sent as the `Idempotency-Key` header with every attempt, also the first one.

Your server has to use it: remember the key, per user, with the response, and answer a repeated key with that response without applying the write again. While the first attempt is still running, answer `429`, which the outbox retries. A `409` or another `4xx` marks the write as failed. Keep keys for as long as a device can stay offline. Without this on the server, a write can be applied twice.

For a web app on another origin, add `Idempotency-Key` to `Access-Control-Allow-Headers`, otherwise the browser blocks every write. If you can't change the server, use a header that it already allows, or send none:

```dart
NimvelloOfflinePlugin(idempotencyHeader: 'X-Request-Id') // another name
NimvelloOfflinePlugin(idempotencyHeader: null) // no header
```

Without the header, a write can be applied twice. The header is added when the app's client is an [`ApiHttpClient`](http.md#contract-and-fake).

## Sessions and logout

A write belongs to the user who made it, `AuthService.userId`, and is only sent in their session. Writes made as a guest are sent by whoever is signed in. `entries` and `watch` show the writes of the signed-in user and of guests.

| What happens | The user's writes |
|---|---|
| `logout()`, or the server ends the session | deleted |
| the [token expires](../auth.md#when-the-token-expires) | kept, and sent when the same user signs in again |
| another user signs in | deleted, never sent |

With a custom `ApiClient`, a driver must not change the user of a session in place (`AuthSink.update` with another user): only `ApiHttpClient` can cancel a queued write when the token is read.

A guest's writes stay. After the server ended a session, a write made before the next sign-in still counts as that user's, unless it is `userScoped: false`: a page can save while it closes. If the app was restarted before the cleanup of that session finished, the outbox doesn't know the user, and such a `commit` throws an `OutboxClosedException` until someone signs in. After `logout()` it is a guest's, and is sent by whoever signs in next, so stop autosaves before you log out. While a session is ending, `commit` writes nothing and throws an `OutboxClosedException`. For a signed-in user without an id it throws a `StateError`: set `AuthConfig(userIdExtractor: ...)` if your user model has neither `id` nor `uuid`.

A `401` that ends the session stops the sending. The first write after a sign-in that gets one is marked as failed, so that it doesn't end every new session. With an [auth driver](../auth.md#custom-drivers) whose `http` is `null`, the app signs these requests itself: a `401` leaves the write pending, and `flush()` sends it once you have a new credential.

Tables in `NimvelloDbPlugin(clearOnLogout: ...)` are cleared on an expired token too: their rows are gone from the device until you load them again, but the waiting writes are still sent.

## Updating from the queue of an earlier version

At the first start, the writes that the earlier queue kept in storage move into the outbox, with the same `Idempotency-Key`. See the [migration guide](../migration/v-next.md).

## Offline-first: reactive local store + write sync

`nimvello_offline` bundles [`nimvello_db`](db.md) as its reactive local store engine, and layers an **offline-first repository** on top: `OfflineFirstRepository<T, ID>`. This is the offline-first (Dexie-in-a-browser-style) pattern, as opposed to the read-through cache pattern `nimvello_db`'s `CachedRepository` implements on its own (see the contrast below).

- **Reads are reactive and local-first.** The bound `DbTable` is the source of truth for every read — `watchAll()` / `watchQuery(...)` / `watchFind(id)` return Streams that emit immediately and re-emit on every local write, so UI bound to them updates instantly and works fully offline.
- **Writes are optimistic-local, then synced.** `store` / `update` / `destroy` change the local table (so the UI updates immediately) and put the write into the [outbox](#sending) in the same transaction, so that neither can happen without the other. It is delivered over the usual REST routes rooted at an `endpoint` you supply: create → `POST {endpoint}`, update → `PUT {endpoint}/{id}`, delete → `DELETE {endpoint}/{id}`.

- **`pull()` brings the server's records.** It sends the waiting writes, then makes the local table match `GET {endpoint}`. A record with a write that still waits, or that the server refused, is left as it is.

### Generate it

```bash
nimvello make:module notes --offline title body:text:nullable
```

This writes a module whose list, create, edit, and delete work without a connection, and the migration for its table. See [what it writes](../scaffolding.md#a-module-that-works-offline). The rest of this section explains the parts, for apps that write them by hand.

### Write it by hand

Building one requires both `NimvelloDbPlugin()` and `NimvelloOfflinePlugin()` to have booted, since it resolves a `DbTable` (from `nimvello_db`) alongside the `Outbox` / `ConnectivityService` this package registers:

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
- **`pull()` deletes local records that the server doesn't list.** `GET {endpoint}` therefore has to answer all records of the user, as a list or under `data`. If it answers in pages, override `fetch()` and collect them. A record with a write in the outbox is left alone.
- **The last write wins.** Two devices that edit the same record offline overwrite each other's fields.
- **`toMap` returns every column, also when it is `null`.** `pull()` keeps the value of a column that the map leaves out, so a field that the server cleared would stay. See [`upsert`](db.md).

`pull()` waits for the first connectivity check, so a page that opens during startup can call it. It does nothing while offline and throws when the request fails, so call it inside `run()`. For live updates, write what a websocket brings into the same `DbTable`; every open `watch*` stream shows it.

Compare with `nimvello_db`'s `CachedRepository`: that one is **network-first**, read-through caching — reads always try the remote API first and fall back to the local cache only when offline. `OfflineFirstRepository` is the opposite — local-first for both reads and writes — so reach for it when the local store, not the server, should be what the UI renders.

## Testing without platform plugins

`nimvello_offline` is unit-testable without `connectivity_plus`'s platform channels: `NimvelloOfflinePlugin(source: ...)` accepts any `ConnectivitySource`, so tests can inject a fake that pushes connectivity events on demand instead of touching a real device radio.

The package ships one ready-made: `ToggleConnectivitySource`, a `ConnectivitySource` you flip programmatically with `setOnline(bool)`. Reach for it in tests, in demos/previews that simulate connectivity drops, or in a real app that exposes a manual "work offline" toggle — `NimvelloOfflinePlugin(source: ToggleConnectivitySource())` wires it in just like any other source.

Give the test a database in memory: `AppDatabase.inMemory(appSchema)`. In a widget test, call `await pumpEventQueue()` after `Nimvello.actingAs(...)` in `setUp`: signing in starts database work, which a widget test would otherwise wait for without an end.

---

**See also:** [Plugins →](../plugins.md) for the `NimvelloPlugin` / `NimvelloContext` contract this package implements, and [API Client →](../api-client.md) for `ApiInterceptor`.
