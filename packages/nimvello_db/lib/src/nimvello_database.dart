import 'package:drift/drift.dart';
import 'package:get/get.dart';

import 'driver/db_factory.dart';
import 'migration/migration_runner.dart';
import 'migration/nimvello_migration.dart';
import 'nimvello_db_schema.dart';
import 'nimvello_sql_database.dart';

/// Opens and owns the app's local, reactive drift database, applying
/// [migrations] deterministically via [NimvelloMigrationRunner] on create/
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
/// (see [NimvelloSqlDatabase]): there are no drift-generated table classes and
/// no `build_runner`. Every table is created by a [NimvelloMigration] via raw
/// SQL, and every read/write in this package goes through drift's
/// `customSelect`/`customStatement` APIs plus its `tableUpdates`/
/// `notifyUpdates` stream-invalidation primitives, which is also what makes
/// `NimvelloTable.watchAll()`/`watchQuery()`/`watchFind()` possible.
class NimvelloDatabase extends GetxService {
  final String databaseName;
  final int version;
  final List<NimvelloMigration> migrations;

  /// Optional injected executor, overriding the platform default. Used by
  /// tests (e.g. `NativeDatabase.memory()` from `package:drift/native.dart`);
  /// real apps normally leave this `null`.
  final QueryExecutor? executor;

  final NimvelloMigrationRunner _runner;
  NimvelloSqlDatabase? _db;

  NimvelloDatabase({
    required this.databaseName,
    required this.version,
    required this.migrations,
    this.executor,
  }) : _runner = NimvelloMigrationRunner(migrations);

  /// Creates an un-opened in-memory [NimvelloDatabase] configured from [schema].
  ///
  /// Uses [inMemoryNimvelloDbExecutor] (`NativeDatabase.memory()` on native
  /// platforms). Call [open] before accessing [db].
  factory NimvelloDatabase.inMemory(NimvelloDbSchema schema) {
    return NimvelloDatabase(
      databaseName: schema.databaseName,
      version: schema.version,
      migrations: schema.migrations,
      executor: inMemoryNimvelloDbExecutor(),
    );
  }

  /// The open [NimvelloSqlDatabase] handle. Only valid after [open] has
  /// completed.
  NimvelloSqlDatabase get db {
    final database = _db;
    if (database == null) {
      throw StateError(
        'NimvelloDatabase.db was accessed before open() completed for '
        '"$databaseName".',
      );
    }
    return database;
  }

  /// Opens the database via the injected [executor], or the platform default
  /// ([defaultNimvelloDbExecutor]) when none was supplied, wiring the migration
  /// runner to drift's `onCreate` / `onUpgrade` (see [NimvelloSqlDatabase]).
  /// Returns `this` for fluent chaining, mirroring
  /// `NimvelloStorageService.init()` / `OfflineRequestQueue.load()`.
  Future<NimvelloDatabase> open() async {
    final queryExecutor = executor ?? defaultNimvelloDbExecutor(databaseName);
    final database = NimvelloSqlDatabase(
      queryExecutor,
      schemaVersion: version,
      runner: _runner,
    );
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
  /// explicit app-shutdown paths, not for per-user teardown.
  Future<void> close() async {
    await _db?.close();
    _db = null;
  }
}
