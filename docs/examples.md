# Example apps

**What you'll find here:** four full apps in `examples/`, built entirely on shipped Nimvello packages, that show what a real app looks like end to end rather than isolated snippets.

---

## expense_book — generated, with login, offline and two languages

`examples/expense_book` is the one to start with. Four commands wrote most of it, and it talks to a real HTTP API that is included:

```bash
nimvello new expense_book
nimvello make:auth
nimvello make:module expenses --offline name amount:number spent_on:date
nimvello make:lang bn
```

Its [README](https://github.com/md-riaz/nimvello/tree/main/examples/expense_book) lists what was written by hand after that, and how to run it on an emulator or a phone. CI goes through the app on an Android emulator: login, create, edit, airplane mode, the sync afterwards, Bangla, and a token that expires while a change waits.

---

## nimvello_chat — offline-first messaging demo

`examples/nimvello_chat` is a WhatsApp-style chat app: a conversations list and a per-conversation message thread, both backed by a local reactive database and an offline write outbox instead of a live backend. It exists to show how [`nimvello_db`](packages/db.md) and [`nimvello_offline`](packages/offline.md) fit together in a shape you'd actually ship — reactive reads, optimistic writes, a write outbox that survives disconnects, and PWA support — not how to call each package's API in isolation.

### Schema

One `DbMigration` creates both tables the app needs:

```dart
class CreateChatSchema extends DbMigration {
  @override
  int get version => 1;

  @override
  Future<void> up(DbMigrationContext context) async {
    await context.execute('''
      CREATE TABLE conversations (
        id TEXT PRIMARY KEY,
        title TEXT NOT NULL,
        last_message TEXT,
        last_at INTEGER,
        unread INTEGER NOT NULL DEFAULT 0
      )
    ''');
    await context.execute('''
      CREATE TABLE messages (
        id TEXT PRIMARY KEY,
        conversation_id TEXT NOT NULL,
        body TEXT NOT NULL,
        outgoing INTEGER NOT NULL,
        status TEXT NOT NULL,
        created_at INTEGER NOT NULL
      )
    ''');
  }
}
```

No `build_runner`, no generated table classes — `Conversation` and `Message` are plain classes with a `fromMap`/`toMap` pair, same as every other `nimvello_db` table.

### Reactive reads

The conversations list and the message thread both bind directly to a `watchQuery` stream — no manual refresh, no pull-to-reload:

```dart
// ConversationsController — newest activity first.
_subscription = _table
    .watchQuery(_table.query().orderBy('last_at', desc: true))
    .listen((rows) => conversations.assignAll(rows));

// ChatController — one conversation's thread, oldest first.
_subscription = _messages
    .watchQuery(
      _messages.query().where('conversation_id', conversationId).orderBy('created_at'),
    )
    .listen((rows) => messages.assignAll(rows));
```

Every insert/update anywhere in the app — a locally-sent message, a simulated incoming reply, an outbox flush marking a message `sent` — flows straight through these streams into the UI, because they all go through the same `nimvello_db` write path that notifies `watch*` listeners.

### Optimistic sends + the write outbox

Sending a message goes through `nimvello_offline`'s `OfflineFirstRepository`, not a raw API call:

```dart
final messagesRepo = NimvelloOffline.offlineFirst<Message, String>(
  table: messagesTable(),
  endpoint: 'messages',
);

Future<void> send(String text) async {
  final message = Message(
    id: const Uuid().v4(), // client-generated — see offline.md
    conversationId: conversationId,
    body: text,
    outgoing: true,
    status: 'pending',
    createdAt: DateTime.now(),
  );
  await messagesRepo.store(message.toMap());
}
```

`store()` writes the message to `nimvello_db` first — instantly, with `status: 'pending'` — then enqueues it onto the offline write outbox. If the app is online, a flush kicks off immediately; if not, the message just sits in the outbox (visible as a badge on the conversations list) until connectivity returns.

### The connectivity toggle

Real device connectivity is hard to demo reliably, so the app ships a `ToggleConnectivitySource` — a `ConnectivitySource` the UI can flip directly:

```dart
class ToggleConnectivitySource implements ConnectivitySource {
  bool _online;
  final _controller = StreamController<bool>.broadcast();

  ToggleConnectivitySource({bool online = true}) : _online = online;

  @override
  Future<bool> isConnected() async => _online;

  @override
  Stream<bool> get onConnectivityChanged => _controller.stream;

  void setOnline(bool online) {
    if (_online == online) return;
    _online = online;
    _controller.add(online);
  }

  void dispose() => _controller.close();
}
```

Passed to `NimvelloOfflinePlugin(source: toggleSource)` at boot, this is exactly the same seam `nimvello_offline`'s own tests use — see [Testing without platform plugins](packages/offline.md#testing-without-platform-plugins) — reused here as an in-app demo control instead of a test fake. Flipping the conversations page's `Switch` drives the real `ConnectivityService`, which flushes the outbox on the same offline → online transition a dropped-then-restored network connection would trigger.

### The mock server: what it does, and what it deliberately doesn't

There's no backend behind this demo. A `MockChatServerInterceptor` (a `ApiInterceptor`) stands in for one, registered once after boot:

```dart
Nimvello.api.addInterceptor(MockChatServerInterceptor());
```

It short-circuits any `POST` to a path containing `messages`: after a short delay (so the `'pending'` state is visible in the UI), it writes `status: 'sent'` back into the local `messages` table and resolves the request — instead of ever reaching the network. Every third outgoing message, it also simulates the other side of the conversation replying, inserting an incoming message straight into `nimvello_db`.

This is deliberately a simplification worth calling out: **`nimvello_offline`'s outbox only delivers a write; the answer isn't written back.** In a real app, the server would receive the queued request, and `OfflineFirstRepository.pull()` or a websocket would write the updated row back into `nimvello_db`, as this interceptor does by hand. See the [offline-first section](packages/offline.md#offline-first-reactive-local-store--write-sync) of these docs.

### PWA

`nimvello_chat` is PWA-enabled the same way any Nimvello web app is:

```bash
cd examples/nimvello_chat
nimvello make:pwa
```

This writes `web/manifest.json` and `web/service_worker.js` and registers the worker in `web/index.html` — see [Web & PWA](pwa.md) for what the generated service worker caches and how to test it offline.

### Running it

```bash
cd examples/nimvello_chat
flutter pub get
flutter run -d chrome   # or any connected device
```

Toggle the `Switch` in the app bar to offline, send a message (it shows a clock icon while `'pending'`), then toggle back online and watch it flip to a check mark as the mock server acknowledges it — with an outbox badge counting down as pending writes flush.

---

## nimvello_catalog — network-first catalog/reader demo

`examples/nimvello_catalog` is the network-first counterpart to `nimvello_chat` above: a catalog/reader app — a list of articles and a per-article reading view — backed by `nimvello_db`'s `CachedRepository` instead of a reactive local store. Where `nimvello_chat` treats the local database as the source of truth (reactive reads, optimistic writes, an outbox that survives disconnects), `nimvello_catalog` treats the **remote API as the source of truth**: every read always tries the network first, and the local `nimvello_db` table is just a read-through cache it falls back to when that fails.

### Which do I use?

| | `nimvello_offline` (nimvello_chat) | `nimvello_db`'s `CachedRepository` (nimvello_catalog) |
|---|---|---|
| Source of truth | Local database | Remote API |
| Reads | Reactive (`watchQuery` stream) | One-shot (`index()`/`show()` per call) |
| Writes while offline | Queued in a write outbox, replayed on reconnect | Not supported — `store`/`update`/`destroy` always hit the remote directly |
| Best for | Chat, drafts, anything the user must be able to keep writing to while offline | Catalogs, feeds, reference data — content you read, that's fine to see slightly stale when offline |

If your app needs to *write* while offline, reach for `nimvello_offline`. If it only needs to keep *reading* something reasonable when the network drops, `CachedRepository` is the simpler tool — no outbox, no conflict resolution, just "try the network, fall back to what's cached." Nothing stops composing both in a larger app (different data has different needs), but neither package depends on the other.

### The repository

The whole pattern is one line at the composition root — a `CachedRepository<Article, String>` wrapping a mock remote data source and a `nimvello_db` table:

```dart
Repository<Article, String> articlesRepository(
  ToggleConnectivitySource toggleSource,
) {
  return CachedRepository<Article, String>(
    remote: MockArticlesRemoteDataSource(toggleSource),
    cache: articlesTable(),
  );
}
```

`toggleSource` is passed in explicitly by each module's factory (which resolves it once via `Get.find`, since `main.dart` registers it with `Get.put` at boot) rather than the data layer reaching for `Get.find` itself -- plain constructor injection all the way down, the same way `nimvello_chat` passes its toggle source into its controllers.

`index()`/`show(id)` always call `remote` first. On success, the cache is refreshed and the remote result is returned. If `remote` throws an error that `defaultIsOfflineError` classifies as "offline" -- a `DioException` of type `connectionError`, `connectionTimeout`, `receiveTimeout`, or `sendTimeout`; an `ApiException` with `isConnectionError` set; a `SocketException`; or a `TimeoutException` -- the cache is served instead. Everything else (e.g. a `DioException` of type `badResponse`, such as a real 404/500 that *did* reach the server) is rethrown as-is, never masked by a stale cache read. See `defaultIsOfflineError`'s dartdoc in [`nimvello_db`](packages/db.md) for the exact rule.

### The mock remote: simulating "unreachable"

`MockArticlesRemoteDataSource` stands in for a real REST API. It holds a fixed in-memory list of seeded articles and, on every call, checks the same `ToggleConnectivitySource` the catalog page's `Switch` drives:

```dart
Future<void> _throwIfOffline(String path) async {
  if (_connectivity.isOnline) return;
  throw DioException(
    requestOptions: RequestOptions(path: path),
    type: DioExceptionType.connectionError,
    error: 'No route to host (simulated by ToggleConnectivitySource).',
  );
}

@override
Future<List<Article>> index() async {
  await _simulateLatency();
  await _throwIfOffline('/articles');
  return List.unmodifiable(_seedArticles);
}
```

That `DioExceptionType.connectionError` is exactly the shape `CachedRepository`'s default offline check recognizes — flip the toggle off and `index()`/`show()` transparently start serving whatever was last cached, with no other code path change. `store`/`update`/`destroy` all throw `UnsupportedError` — this demo is a read-only reader, so `CachedRepository`'s write-through-to-remote path is intentionally left unexercised.

### One-shot reads, not reactive

`CatalogController.load()` calls `_repository.index()` once (via `NimvelloController.run` for loading/error bookkeeping) and pushes the result into an `.obs` list — there's no `watchQuery` stream to bind to, because `CachedRepository` isn't a reactive local store. Pull-to-refresh just re-runs the same one-shot fetch. This is the deliberate contrast with `nimvello_chat`'s controllers, which never explicitly "load" anything.

### Running it

```bash
cd examples/nimvello_catalog
flutter pub get
flutter run -d chrome   # or any connected device
```

Toggle the `Switch` in the app bar offline and pull to refresh (or reopen the app) — the list keeps showing whatever was cached from the last successful online fetch, with a banner explaining why. Toggle back online and refresh again to see it re-fetch from the (mock) network.

---

## claude_clone — theming & core reference app

`examples/claude_clone` is the other example app in this repo: a Claude-style AI chat UI demonstrating Nimvello's *core* DX layer — a brand-specific `ThemeExtension` system, light/dark mode persistence, auth guards, attachments, and the module/controller/page structure every Nimvello app follows. Where `nimvello_chat` and `nimvello_catalog` are the offline/local-data references, `claude_clone` is the theming/core reference — read it for how to structure routes, controllers, and app-owned mock data sources before swapping in a real backend.

---

**See also:** [nimvello_db →](packages/db.md) and [nimvello_offline →](packages/offline.md) for the packages these apps wire together, and [Web & PWA →](pwa.md) for what `make:pwa` generates.
