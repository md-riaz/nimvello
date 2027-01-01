import 'package:drift/drift.dart';
import 'package:get/get.dart';

import 'driver/db_factory.dart';
import 'location.dart';
import 'migration/migration_runner.dart';
import 'migration/migration.dart';
import 'schema.dart';
import 'sql_database.dart';

/// Opens and owns the app's local, reactive drift database, applying
/// [migrations] deterministically via [DbMigrationRunner] on create/
/// upgrade.
///
/// Works identically on native (a drift `NativeDatabase`, backed by
/// `package:sqlite3`) and Web (a drift `WasmDatabase`, persisting to OPFS/
/// IndexedDB) -- see `driver/db_factory.dart` for the conditional-import seam
/// that picks the right [QueryExecutor] for the current platform. Tests
/// inject their own [executor] (typically `NativeDatabase.memory()`) to run
/// headless, without any platform channel.
///
/// The database is intentionally **schema-less** from drift's point of view
/// (see [SqlDatabase]): there are no drift-generated table classes and
/// no `build_runner`. Every table is created by a [DbMigration] via raw
/// SQL, and every read/write in this package goes through drift's
/// `customSelect`/`customStatement` APIs plus its `tableUpdates`/
/// `notifyUpdates` stream-invalidation primitives, which is also what makes
/// `DbTable.watchAll()`/`watchQuery()`/`watchFind()` possible.
class AppDatabase extends GetxService {
  final String databaseName;
  final int version;
  final List<DbMigration> migrations;

  /// Optional injected executor, overriding the platform default. Used by
  /// tests (e.g. `NativeDatabase.memory()` from `package:drift/native.dart`);
  /// real apps normally leave this `null`.
  final QueryExecutor? executor;

  /// Where a relative [databaseName] is stored on native platforms.
  final DbLocation location;

  /// Overrides how [location] maps to a directory. Defaults to
  /// `path_provider`.
  final DbDirectoryResolver? directoryResolver;

  final DbMigrationRunner _runner;
  SqlDatabase? _db;
  Future<AppDatabase>? _opening;

  AppDatabase({
    required this.databaseName,
    required this.version,
    required this.migrations,
    this.executor,
    this.location = DbLocation.documents,
    this.directoryResolver,
  }) : _runner = DbMigrationRunner(migrations);

  /// Creates an un-opened in-memory [AppDatabase] configured from [schema].
  ///
  /// Uses [inMemoryNimvelloDbExecutor] (`NativeDatabase.memory()` on native
  /// platforms). Call [open] before accessing [db].
  factory AppDatabase.inMemory(DbSchema schema) {
    return AppDatabase(
      databaseName: schema.databaseName,
      version: schema.version,
      migrations: schema.migrations,
      executor: inMemoryNimvelloDbExecutor(),
    );
  }

  /// The [SqlDatabase] handle. Only valid after [open] has completed or
  /// [openOnFirstQuery] was called.
  SqlDatabase get db {
    final database = _db;
    if (database == null) {
      throw StateError(
        'AppDatabase.db was accessed before open() completed for '
        '"$databaseName".',
      );
    }
    return database;
  }

  /// Makes [db] usable without opening the database: the first query opens it
  /// and runs the migrations. When a migration fails, that query and every
  /// later one throw.
  AppDatabase openOnFirstQuery() {
    _db = _createDatabase();
    return this;
  }

  SqlDatabase _createDatabase() => SqlDatabase(
    executor ??
        defaultNimvelloDbExecutor(
          databaseName,
          location: location,
          directoryResolver: directoryResolver,
        ),
    schemaVersion: version,
    runner: _runner,
  );

  /// Opens the database via the injected [executor], or the platform default
  /// ([defaultNimvelloDbExecutor]) when none was supplied, wiring the migration
  /// runner to drift's `onCreate` / `onUpgrade` (see [SqlDatabase]).
  /// Returns `this` for fluent chaining, mirroring
  /// `StorageService.init()` / `Outbox.open()`.
  Future<AppDatabase> open() =>
      _opening = _open().whenComplete(() => _opening = null);

  Future<AppDatabase> _open() async {
    final database = _createDatabase();
    // Force the connection open (and any pending migrations to run) now,
    // rather than lazily on the first query -- so open() truly doesn't
    // complete until migrations have finished, matching the old sqflite
    // factory's openDatabase() contract. Keep `database` local until this
    // succeeds: if a migration throws, `_db` must never be left pointing at
    // a half-open/broken connection, and the failed connection must be
    // closed rather than leaked.
    try {
      await database.doWhenOpened((_) async {});
    } catch (_) {
      await database.close();
      rethrow;
    }
    _db = database;
    return this;
  }

  /// Closes the underlying database handle. The connection is app-lifetime
  /// by convention (see `NimvelloDbPlugin`) — this exists for tests and
  /// explicit app-shutdown paths, not for per-user teardown. Waits for an
  /// [open] that still runs, and closes what it opened.
  Future<void> close() async {
    // A failed open closed its own connection.
    await _opening?.then<void>((_) {}, onError: (_) {});
    await _db?.close();
    _db = null;
  }
}
