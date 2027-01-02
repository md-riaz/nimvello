# nimvello_db

**What you'll do:** Install `nimvello_db`, wire it into `Nimvello.boot`, define a table with a migration, query it through the Eloquent-style facade, and bind a `watch()` stream to your UI for live-updating reads — on native and Web, and in tests without a device.

---

## What it does

`nimvello_db` is a cross-platform, **reactive** local database plugin: a [drift](https://drift.simonbinder.eu/)-backed store with an Eloquent-style query API, built on the same [Nimvello plugin](../plugins.md) contract as `nimvello_offline`. It adds:

- **`AppDatabase`** — opens and owns a versioned, reactive drift database, applying a list of `DbMigration`s deterministically on create/upgrade.
- **`QueryBuilder`** — an immutable, fluent, allowlisted query builder (`where`, `whereOp`, `orderBy`, `limit`, `offset`) that always binds values as parameters, never interpolates them. Its terminal `watch()` method turns any compiled query into a live stream.
- **`DbTable<T, ID>`** — maps rows of a single table to/from a model type, with `all`/`find`/`where`/`insert`/`create`/`upsert`/`update`/`delete`/`deleteWhere`/`deleteAll`/`count`, plus the reactive `watchAll`/`watchQuery`/`watchFind`.
- **`DbRepository<T, ID>`** — adapts a `DbTable` to Nimvello's `Repository` contract, so a local table is a drop-in repository alongside remote-backed ones.
- **`CachedRepository<T, ID>`** — a network-first, read-through cache: wraps a remote data source with a `DbTable` cache so reads still work offline. See [Offline reads](#offline-reads-read-through-cache) below.

It works identically on native (drift's `NativeDatabase`, backed by `package:sqlite3`) and Web (drift's `WasmDatabase`, persisting to OPFS/IndexedDB) — see [Cross-platform](#cross-platform) below.

### Why drift, and why no codegen

drift is normally used with generated table classes (`@DriftDatabase(tables: [...])` + `build_runner`). `nimvello_db` deliberately does **not** do that: there are no drift-generated table classes anywhere in this package or in apps that use it. Every table is created by a plain `DbMigration` running raw SQL (`CREATE TABLE ...`), and every read/write goes through drift's untyped `customSelect`/`customStatement` APIs. This keeps the exact same map-based `DbTable<T, ID>` API sqflite-backed `nimvello_db` always had — **no `build_runner`, ever, for apps using this package** — while gaining drift's connection management and, especially, its stream-invalidation primitives (`tableUpdates`/`notifyUpdates`), which is what makes reactive queries possible at all.

## Install

```yaml
dependencies:
  nimvello_db:
    path: packages/nimvello_db # or the pub.dev version once published
```

Or let the CLI do it:

```bash
nimvello install nimvello_db
```

This adds the dependency, adds the import, and wires `NimvelloDbPlugin(location: DbLocation.applicationSupport)` into your `Nimvello.boot(plugins: [...])` call. If the app has a `web/` directory, it also gets the two files that the database needs there.

Then make a table:

```bash
nimvello make:migration create_todos
```

The first migration also writes `lib/database/schema.dart` with a `DbSchema` named `appSchema`, and makes `lib/main.dart` open it. Later ones are added to it with the next free version. Version 1 is the empty database from before the first migration, so migrations start at 2.

**Native platforms (iOS/Android/macOS/Windows/Linux):** nothing manual to do. `nimvello_db` depends on [`sqlite3`](https://pub.dev/packages/sqlite3) 3.x, whose build hook bundles a native SQLite build for each of those platforms automatically -- no separate plugin needed (drift's older `sqlite3_flutter_libs` companion package is now end-of-life and obsolete as of `sqlite3` 3.x; see [Cross-platform](#cross-platform) below). There is no equivalent of the old sqflite native setup step.

**Web only:** drift needs two static assets served alongside your app — see [Cross-platform](#cross-platform) below for exactly what they are and where they go. `nimvello install nimvello_db` copies them into `web/`. After `flutter pub upgrade` moves drift to a new version, delete the two files and run the command again.

## Boot

Define a shared `DbSchema` once and pass it to `NimvelloDbPlugin.fromSchema(...)` in `main.dart` (and reuse the exact same schema in tests with `AppDatabase.inMemory(schema)`):

```dart
import 'package:nimvello/nimvello.dart';
import 'package:nimvello_db/nimvello_db.dart';

class CreateTodosTable extends DbMigration {
  @override
  int get version => 1;

  @override
  Future<void> up(DbMigrationContext context) async {
    await context.execute('''
      CREATE TABLE todos (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        title TEXT NOT NULL,
        done INTEGER NOT NULL DEFAULT 0
      )
    ''');
  }
}

final appDbSchema = DbSchema.fromMigrations(
  databaseName: 'app.db',
  location: DbLocation.applicationSupport,
  migrations: [CreateTodosTable()],
);

await Nimvello.boot(
  config: myConfig,
  plugins: [NimvelloDbPlugin.fromSchema(appDbSchema)],
);
```

The database opens with its first query, so that it doesn't delay the first frame. Its migrations run then, and a failed one makes that query and every later one throw; the next launch tries again. Pass `eagerOpen: true` to the plugin (or to `fromSchema`) to open and migrate during boot instead, so that a failure fails the boot.

`AppDatabase.inMemory(appDbSchema)` opens an isolated in-memory SQLite database on native platforms (Dart VM / Flutter tests) with the same version and migrations; on Web it throws `UnsupportedError`.

`DbSchema.fromMigrations(...)` derives the schema version from the highest migration version, with a minimum of 1. Use `DbSchema(version: ..., migrations: ...)` to retain an existing database version that was set independently of its migration list. Switching to a different version on an existing database can trigger an upgrade or downgrade.

The direct `NimvelloDbPlugin()` constructor defaults to `'app.db'`, version `1`, an empty migration list, and `DbLocation.documents`. Each `DbMigration.version` must be unique. Migrations run in ascending version order (`up()` for every migration on create, and only the migrations whose version falls in `(oldVersion, newVersion]` on upgrade).

`DbMigration.up`/`down` receive a `DbMigrationContext` rather than a raw database handle — a thin, engine-agnostic wrapper exposing `execute(sql, [args])`, `hasColumn(table, column)`, and `addColumnIfMissing(table, column, definition)`. Schema changes are plain SQL strings; migrations never need to know they're running on drift.

### Failed and interrupted migrations

Each upgrade step runs in one transaction together with `PRAGMA user_version`. If a statement throws, or the app is killed in the middle of a step, neither the step's changes nor its version are kept. `open()` rethrows the error, and the next launch resumes at the last completed step without running the earlier ones again. The same holds for downgrades, where the version is set to one below the reverted migration. On the first launch, all steps and the version are one transaction, so a failure leaves an empty database.

This has been tested with the native executor, not with the Web one.

The transaction protects only upgrades that run from now on. A database that an earlier `nimvello_db` version left half upgraded, with a schema change committed but `user_version` not raised, stays that way, and the step runs again. Existing steps that such a database may meet still need `addColumnIfMissing` or `IF NOT EXISTS`, as in [Retry-safe schema changes](#retry-safe-schema-changes).

SQLite refuses or ignores some statements inside a transaction: `VACUUM`, `PRAGMA journal_mode`, `PRAGMA foreign_keys`, and `BEGIN`. Put them in a migration of their own that opts out:

```dart
class CompactDatabase extends DbMigration {
  @override
  int get version => 3;

  @override
  bool get transactional => false;

  @override
  Future<void> up(DbMigrationContext context) => context.execute('VACUUM');
}
```

Such a step is not atomic. If it is interrupted, it runs again on the next launch, so write it to be safe to repeat. On the first launch it also splits the single transaction: the steps before it are committed with their version, and a later failure resumes from there as an upgrade. `SAVEPOINT` works inside a transactional step.

### Retry-safe schema changes

SQLite has no `ADD COLUMN IF NOT EXISTS`, so adding a column that is already there fails, and `open()` fails with it on every launch. That can be the state of a database upgraded by an earlier `nimvello_db` version, which ran migrations outside a transaction, and of a non-transactional step that was interrupted. Where a migration may meet such a database, check first:

```dart
class AddNotesToTodos extends DbMigration {
  @override
  int get version => 2;

  @override
  Future<void> up(DbMigrationContext context) async {
    await context.execute(
      'CREATE TABLE IF NOT EXISTS tags (id INTEGER PRIMARY KEY, name TEXT)',
    );
    await context.addColumnIfMissing('todos', 'note', "TEXT NOT NULL DEFAULT ''");

    // Guard other changes with the same check.
    if (await context.hasColumn('todos', 'done')) {
      await context.execute('ALTER TABLE todos RENAME COLUMN done TO completed');
    }
  }
}
```

`hasColumn` returns `false` when the column or the table is missing, and ignores case, as SQLite does. `addColumnIfMissing` does not compare the type or default of a column that already exists. Table and column names must be plain identifiers, otherwise an `ArgumentError` is thrown. The `definition` is inserted into the SQL as written, so never build it from user or server input.

## Where the database file lives

`location` decides where a relative `databaseName` is stored on native platforms. Set it on `NimvelloDbPlugin`, `DbSchema`, or `AppDatabase`.

| `location` | Directory | Use it for |
|---|---|---|
| `DbLocation.applicationSupport` | `getApplicationSupportDirectory()`: the app's private data | Internal app data. `nimvello install nimvello_db` wires this one. |
| `DbLocation.documents` | `getApplicationDocumentsDirectory()`: user-visible on desktop | A database the user is meant to find or export |

The constructors default to `documents`, because that is where earlier versions stored the file. Changing the default would make an existing app open a new, empty database.

An absolute `databaseName` is used as given, whatever `location` says. Web ignores `location`, since the browser owns the storage. Pass `directoryResolver` to choose the directory yourself, for example a temporary one in a test:

```dart
AppDatabase(
  databaseName: 'app.db',
  version: 1,
  migrations: [CreateTodosTable()],
  directoryResolver: (location) async => temporaryDirectory.path,
);
```

### Move an existing database

Nimvello never moves a database for you. When you switch a released app to `applicationSupport`, copy the file before `Nimvello.boot()`, while nothing has it open. After a crash, SQLite needs the files next to the database to bring it back to a correct state, so they have to travel with it:

```dart
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

Future<void> moveDatabaseToAppSupport(String name) async {
  final from = p.join((await getApplicationDocumentsDirectory()).path, name);
  final to = p.join((await getApplicationSupportDirectory()).path, name);
  if (File(to).existsSync() || !File(from).existsSync()) return;

  await Directory(p.dirname(to)).create(recursive: true);
  for (final sidecar in ['-journal', '-wal', '-shm']) {
    final source = File('$from$sidecar');
    final target = File('$to$sidecar');
    // One left by an interrupted copy may no longer match the database.
    if (target.existsSync()) await target.delete();
    if (source.existsSync()) await source.copy(target.path);
  }
  // The database goes last, under its final name only once it is complete, so
  // an interrupted copy starts again on the next launch.
  final partial = await File(from).copy('$to.partial');
  await partial.rename(to);
}
```

Keep the old files until a release has opened the new location successfully, then delete the database and its sidecar files. Until then, the old copy still holds the data of whoever was signed in: `clearOnLogout` only reaches the open database, so on a shared device delete the old files at logout too. If the app can run twice at once, claim the single instance before you copy.

### Windows and MSIX

`applicationSupport` resolves under the user's roaming `AppData` folder, in a directory named after the company and product in `Runner.rc`. Keep those two names stable across releases, since changing either one changes the path.

A Microsoft Store or other MSIX build sees the same path, but Windows redirects new files to storage private to the package, under `%LOCALAPPDATA%\Packages\<Package Family Name>\LocalCache`. The Package Family Name ends in a suffix derived from the publisher, so a build signed by a different publisher gets different storage. Windows removes that storage when the user uninstalls the app. Never put the database next to the executable: `C:\Program Files\WindowsApps` is read-only and replaced by each update.

## Define a table & query it

A `DbMigration` creates the schema; `NimvelloDb.table` (or a `DbRepository`) binds a model to it:

```dart
class Todo {
  final int? id;
  final String title;
  final bool done;

  const Todo({this.id, required this.title, this.done = false});

  factory Todo.fromMap(Map<String, dynamic> row) => Todo(
    id: row['id'] as int?,
    title: row['title'] as String,
    done: row['done'] == 1 || row['done'] == true, // SQLite or JSON
  );

  Map<String, dynamic> toMap() => {
    if (id != null) 'id': id,
    'title': title,
    'done': done ? 1 : 0,
  };
}

final todos = NimvelloDb.table<Todo, int>(
  table: 'todos',
  fromMap: Todo.fromMap,
  toMap: (todo) => todo.toMap(),
);

final all = await todos.all();
final one = await todos.find(1);
final pending = await todos.where('done', 0);
final created = await todos.create(const Todo(title: 'Buy milk').toMap());
await todos.update(created.id!, {'done': 1});
await todos.delete(created.id!);
```

For finer-grained filtering than `where`'s single equality check, drop down to `todos.query()`, which returns a `QueryBuilder` supporting `whereOp` (comparison operators like `>`, `LIKE`, `IS NOT`), `orderBy`, `limit`, and `offset`.

Use `await todos.deleteWhere('done', 1)` to delete matching rows or `await todos.deleteAll()` to empty the table. Both return the number of rows deleted and refresh watchers on that table when rows are removed. Pass `null` to `deleteWhere` to match SQL `NULL`. `await todos.replaceAll(rows)` makes the table hold exactly these rows, as one change for the watchers.

`insert` and `create` use `INSERT OR REPLACE` by default: SQLite deletes a row with the same primary key first, so its `ON DELETE` actions run and columns you don't pass revert to their default. `upsert(data)` updates that row in place instead, and `replaceAll` does the same. Both still replace a row that conflicts on another unique column, and need `primaryKey` to be the primary key or a unique column.

Because absent columns keep their value, `toMap` must return every column that the server can clear, with `null` as its value. A map that leaves `null` fields out, such as `if (note != null) 'note': note` or `json_serializable` with `includeIfNull: false`, keeps the old value after `upsert`, `replaceAll`, a `CachedRepository` refresh or an offline-first `pull()`.

Table and primary key names must be plain identifiers, otherwise `DbTable` and `QueryBuilder` throw an `ArgumentError`.

Wrap the table in a `DbRepository` to use it anywhere a `Repository<T, ID>` is expected (`index`/`show`/`store`/`update`/`destroy`):

```dart
final todoRepository = DbRepository<Todo, int>(todos);
final all = await todoRepository.index();
final created = await todoRepository.store(const Todo(title: 'Walk dog').toMap());
```

## Reactive queries (live data)

Writes through `DbTable` and `CachedRepository`'s batched cache refresh mark their table as changed when they affect rows. Subscribe to one of the three `DbTable` watch methods and it re-emits the current result set when the table changes.

```dart
final todos = NimvelloDb.table<Todo, int>(
  table: 'todos',
  fromMap: Todo.fromMap,
  toMap: (todo) => todo.toMap(),
);

// The whole table, live.
Stream<List<Todo>> allTodos = todos.watchAll();

// A filtered, ordered, live query -- same QueryBuilder you'd pass to .get().
Stream<List<Todo>> pending = todos.watchQuery(
  todos.query().where('done', 0).orderBy('title'),
);

// A single row, live -- emits null if the row doesn't exist (yet, or anymore).
Stream<Todo?> one = todos.watchFind(created.id!);
```

Bind any of these directly to a `StreamBuilder`:

```dart
StreamBuilder<List<Todo>>(
  stream: todos.watchAll(),
  builder: (context, snapshot) {
    final items = snapshot.data ?? const <Todo>[];
    return ListView(children: [for (final t in items) Text(t.title)]);
  },
);
```

Or, in a GetX controller, feed a stream into an `Rx` and bind with `Obx`:

```dart
class TodosController extends GetxController {
  final todos = <Todo>[].obs;
  StreamSubscription<List<Todo>>? _sub;

  @override
  void onInit() {
    super.onInit();
    _sub = NimvelloDb.table<Todo, int>(
      table: 'todos',
      fromMap: Todo.fromMap,
      toMap: (todo) => todo.toMap(),
    ).watchAll().listen((rows) => todos.assignAll(rows));
  }

  @override
  void onClose() {
    _sub?.cancel();
    super.onClose();
  }
}

// In a widget:
Obx(() => ListView(children: [for (final t in controller.todos) Text(t.title)]));
```

Because the stream re-emits on *any* write to the table — not just ones made through this exact `DbTable` instance — a background sync job, another screen's repository call, or `CachedRepository` refreshing its cache after a network fetch, all make every bound widget update automatically. This is the same mental model as [Dexie's `liveQuery`](https://dexie.org/docs/liveQuery()) or Room's `Flow`/`LiveData` queries: you write once, read reactively, and never manually re-fetch after a mutation.

Every stream returned by `watchAll`/`watchQuery`/`watchFind` is broadcast (each `.listen()` call gets its own independent subscription and initial emission) and cancels its internal subscription cleanly when your `StreamSubscription` is cancelled — always cancel in `dispose()`/`onClose()` as shown above. If your controller extends `NimvelloController` (see [Architecture](../architecture.md)), skip the manual `StreamSubscription` field entirely and bind with `listenStream(todos.watchAll(), items.assignAll)` — it cancels automatically on `onClose`.

## Offline reads (read-through cache)

`nimvello_offline` handles offline **writes** — it stores them with the local change and sends them when there is a connection. It does not cache reads. `CachedRepository` is the read counterpart: a **network-first** `Repository` that tries your remote data source first and falls back to a local `DbTable` cache when (and only when) the request looks like it never reached the server.

`nimvello_offline` depends on `nimvello_db`, not the other way round: `CachedRepository` never imports `nimvello_offline`; it decides "offline" purely via a pluggable error predicate.

```dart
import 'package:nimvello/nimvello.dart';
import 'package:nimvello_db/nimvello_db.dart';

final todoCache = NimvelloDb.table<Todo, int>(
  table: 'todos',
  fromMap: Todo.fromMap,
  toMap: (todo) => todo.toMap(),
);

final todoRepository = CachedRepository<Todo, int>(
  remote: myTodoRemoteDataSource, // a RemoteDataSource<Todo, int>
  cache: todoCache,
);

final all = await todoRepository.index(); // remote when online, cache when offline
final one = await todoRepository.show(1);
```

Behavior, method by method:

- **`index()` / `show(id)`** — try the remote source first. On success, the result is used to refresh the cache (upserted row by row, in a single batched write; columns the response doesn't have keep their value) and returned as-is. If the remote call throws an error that looks like "never reached the server" (see below), the cache is served instead — `index()` returns `cache.all()`, `show(id)` returns `cache.find(id)` if that row was ever cached, or rethrows the original error if it wasn't. Any *other* error — e.g. a 404 or 500 that the server actually returned — is rethrown untouched; it is not treated as offline, so a real API error never gets silently swallowed into a stale cache read.
- **`store(data)` / `update(id, data)` / `destroy(id)`** — always delegate straight to the remote source (the source of truth for writes), then update the cache best-effort. A cache write failure here never masks or replaces the already-successful remote result. This class does **not** keep offline writes — that's what `nimvello_offline`'s `OfflineFirstRepository` is for.

Because cache refreshes go through the same `notifyUpdates` mechanism as any other write, any `watchAll`/`watchQuery`/`watchFind` stream bound to `cache` (or an equivalent `DbTable` on the same table) re-emits automatically whenever `index()`/`show()` refreshes it — including a network-only refresh with no local user action at all.

"Looks like never reached the server" is decided by `isOfflineError`, which defaults to `defaultIsOfflineError`: `true` for a `DioException` with type `connectionError`, `connectionTimeout`, `receiveTimeout`, or `sendTimeout`, or for a `SocketException`/`TimeoutException`; `false` for everything else (including `DioException(type: badResponse)`, i.e. a response the server actually sent). Override it if your remote data source surfaces offline conditions differently:

```dart
CachedRepository<Todo, int>(
  remote: myTodoRemoteDataSource,
  cache: todoCache,
  isOfflineError: (error) => error is MyCustomOfflineSignal || defaultIsOfflineError(error),
);
```

`toCacheMap` defaults to the cache table's own `toMap`; pass it explicitly only if the shape you want cached differs from the table's normal serialization.

**MVP caveat:** cache refresh is an upsert per row from the latest response, not a full replace — rows that were cached previously but are absent from the latest `index()` response (e.g. something deleted server-side) are not automatically evicted from the cache. Plan around this (e.g. periodic full resyncs, or a TTL/version column) if staleness matters for your data.

## Clearing user data on logout

The database **connection** is app-lifetime — `NimvelloDbPlugin` opens it once and never closes it on logout. But some of the **data** in it can be user-scoped (a permission cache, cached message history, etc.) and shouldn't leak to the next account on a shared device. Two hooks run during the logout `beforeLogout` phase for exactly that, deleting rows without touching the schema or connection:

```dart
NimvelloDbPlugin(
  databaseName: 'app.db',
  version: 1,
  migrations: [CreateTodosTable()],
  // Blanket `DELETE FROM <table>` for simple whole-table wipes.
  clearOnLogout: ['messages', 'permission_cache'],
  // Anything more selective -- a WHERE clause, a VACUUM -- via a callback,
  // which runs after clearOnLogout's deletes. Receives the underlying
  // SqlDatabase, whose customStatement/customSelect run raw SQL.
  onLogout: (db) async {
    await db.customStatement(
      'DELETE FROM notes WHERE user_scoped = ?',
      [1],
    );
  },
);
```

## Cross-platform

`AppDatabase` opens its connection through a drift `QueryExecutor`, resolved by a conditional-import seam so the same `NimvelloDbPlugin`/`NimvelloDb`/`DbTable` API works everywhere:

- **Native** (iOS/Android/macOS/Windows/Linux): a drift `NativeDatabase` running in a background isolate, backed by `package:sqlite3`. For a real app, there's no manual native setup step at all: on a real device or desktop build, the native SQLite library it opens is bundled automatically by `package:sqlite3` 3.x's own build hook -- no companion plugin required, and no `hooks.user_defines` config needed in your app's `pubspec.yaml`. (Older drift setups depended on a separate `sqlite3_flutter_libs` package for this; that package is now discontinued -- its pub.dev listing marks it end-of-life as of its `0.6.0+eol` release, which says outright "update to version 3.x of `package:sqlite3` instead" -- and starting with drift 2.32.0 / `sqlite3` 3.x, native bundling needs no extra dependency at all, so `nimvello_db` doesn't depend on it.) If you want a fully offline/deterministic build instead of letting the hook download a prebuilt binary -- which is what this repo does for its own packages/examples -- vendor the SQLite amalgamation and point the hook at it with `hooks.user_defines.sqlite3: {source: source, path: <path>/sqlite3.c}`; see [Testing without a device](#testing-without-a-device) and `third_party/sqlite3/README.md` for the details of that setup. That pin only ever applies when the package declaring it is the root package being built/tested -- `hooks.user_defines` is read from the *root* package's `pubspec.yaml`, never a dependency's, so it's invisible to apps that merely depend on `nimvello_db`.
- **Web**: a drift `WasmDatabase`, opened via `WasmDatabase.open(...)`, which probes the browser for the best available persistence backend (OPFS when available, falling back to IndexedDB) and runs the database in a Web Worker. This needs two static assets in your app's `web/` directory. `nimvello install nimvello_db` copies them from the drift package that the app uses; by hand:
  - **`sqlite3.wasm`** — the compiled SQLite WebAssembly module, published as an asset of the `sqlite3` package. Copy it from `.dart_tool/pub/deps/... /sqlite3-<version>/example/web/sqlite3.wasm` (or the version drift's own example ships), or fetch the matching release asset directly — see the [drift Web docs](https://drift.simonbinder.eu/web/) for the current recommended source. **Deployment note:** your web server/hosting config must serve this file with the `Content-Type: application/wasm` header -- browsers refuse to `instantiateStreaming`/compile a `.wasm` module served with the wrong MIME type (e.g. a static-file server defaulting to `application/octet-stream`), which breaks the database at runtime even though the file itself is correct.
  - **`drift_worker.dart.js`** — the worker script that hosts the database. drift can generate this: `dart run drift_dev make-worker`. This is a one-time, optional dev-time step for apps that want the worker (not required by `nimvello_db`'s own tests, and not `build_runner` codegen for your app's *schema* -- there is none) — see the same drift Web docs page for the exact command and output location.

No code changes are needed between platforms — only these two files an app has to add for Web.

## Testing without a device

`Nimvello.reset()` and a boot that fails close the database the plugin opened, after `nimvello_offline` has stored the answer of the write it is sending. `reset()` therefore waits for that request, as long as its connect, send and receive timeouts allow. A client without timeouts, such as a fake, can hold `reset()` forever, so a test that holds a request must answer it before it resets. An `executor` that you pass in stays open, so that you can boot with it again.

Pass `NimvelloDbPlugin.inMemory(appSchema)` to `testBoot` for an app's own tests:

```dart
setUp(() => Nimvello.testBoot(plugins: [NimvelloDbPlugin.inMemory(appSchema)]));
```

Or inject drift's own in-memory `NativeDatabase` to run entirely headless, without any platform channel:

```dart
import 'package:drift/native.dart';

test('todos round-trip', () async {
  final plugin = NimvelloDbPlugin(
    databaseName: ':memory:', // unused when executor is injected
    version: 1,
    migrations: [CreateTodosTable()],
    executor: NativeDatabase.memory(),
  );
  await plugin.register(context);

  final todos = NimvelloDb.table<Todo, int>(
    table: 'todos',
    fromMap: Todo.fromMap,
    toMap: (todo) => todo.toMap(),
  );
  final created = await todos.create(const Todo(title: 'test').toMap());
  expect(created.id, isNotNull);
});
```

`NativeDatabase.memory()` keeps each test isolated and fast — no file ever touches disk, and reactive `watch()` streams work exactly the same as in a real app (see `nimvello_db`'s own `test/nimvello_reactive_test.dart` for `watchAll`/`watchQuery`/`watchFind` examples).

**For a real app, none of this is needed.** `package:sqlite3`'s build hook bundles a prebuilt native SQLite automatically, on-device and in host tests alike, with zero `pubspec.yaml` config -- the default behavior described above under Cross-platform.

**Why this repo's own packages/examples configure a hook anyway.** This repo's build environments (sandbox/CI) block the network call that hook makes to download its prebuilt binary. So every package/example here (`nimvello_db`, `nimvello_offline`, `nimvello_chat`, `nimvello_catalog`) vendors the official SQLite amalgamation source at `third_party/sqlite3/` (see its `README.md` for provenance and update steps) and points the hook at it instead:

```yaml
hooks:
  user_defines:
    sqlite3:
      source: source
      path: <relative path to>/third_party/sqlite3/sqlite3.c
```

With `source: source`, the hook compiles this exact vendored copy of SQLite from source -- on host tests, in CI, and on real device/desktop builds of these repo's own examples -- so builds are reproducible and work fully offline, instead of depending on a network fetch. This only takes effect for the package/example that declares it when *it* is the root package being built (`hooks.user_defines` is read from the root package's pubspec, never a dependency's), so it's invisible to apps that merely depend on `nimvello_db`. If your own app wants the same offline/deterministic build behavior, vendor `third_party/sqlite3/sqlite3.c` (or your own copy of the amalgamation) and add the equivalent `hooks.user_defines.sqlite3` block to *your app's* `pubspec.yaml` — it won't be inherited from `nimvello_db`.

---

**See also:** [Plugins →](../plugins.md) for the `NimvelloPlugin` / `NimvelloContext` contract this package implements, and [nimvello_offline →](offline.md) for another official package built on the same contract.
