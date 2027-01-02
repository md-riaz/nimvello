import 'package:drift/drift.dart';
import 'package:get/get.dart';
import 'package:nimvello_core/nimvello_core.dart';

import 'migration/migration.dart';
import 'query/sql_identifier.dart';
import 'query/table.dart';
import 'database.dart';
import 'driver/db_factory.dart';
import 'location.dart';
import 'schema.dart';
import 'sql_database.dart';

/// An official Nimvello plugin that opens a drift-backed, reactive
/// [AppDatabase] and registers it for the app's lifetime.
///
/// ```dart
/// await Nimvello.boot(
///   config: myConfig,
///   plugins: [
///     NimvelloDbPlugin(
///       databaseName: 'app.db',
///       location: DbLocation.applicationSupport,
///       version: 1,
///       migrations: [CreateTodosTable()],
///       clearOnLogout: ['messages', 'permission_cache'],
///     ),
///   ],
/// );
/// ```
///
/// [databaseName], [version], and [migrations] all have defaults —
/// `NimvelloDbPlugin()` alone is a valid, installable plugin that opens an
/// empty database named `app.db` at version 1 (an empty migration list is a
/// no-op `onCreate`). This is what `nimvello install nimvello_db` wires into
/// `Nimvello.boot()`; add real migrations once you know what tables you need.
///
/// The database opens with its first query, so that it doesn't delay the first
/// frame. Pass [eagerOpen] to open it, and run the migrations, during boot.
///
/// ## Connection vs. data lifetime
///
/// The database **connection** is app-lifetime: it is opened once in
/// [register] and is never closed on logout, unlike
/// `NimvelloOfflinePlugin`'s queue. But some of the **data** in it is
/// user-scoped — a permission cache, cached message/SMS history, or other
/// per-account rows must not leak to the next account on a shared device.
/// [clearOnLogout] and [onLogout] exist for exactly that: they run during the
/// logout `beforeLogout` phase, deleting rows (schema and connection
/// untouched) rather than tearing anything down.
class NimvelloDbPlugin extends NimvelloPlugin {
  final String databaseName;
  final int version;
  final List<DbMigration> migrations;

  /// Optional injected drift [QueryExecutor], overriding the platform
  /// default. Used by tests (e.g. `NativeDatabase.memory()`); real apps
  /// normally leave this `null`.
  final QueryExecutor? executor;

  /// Where a relative [databaseName] is stored on native platforms.
  ///
  /// Defaults to [DbLocation.documents], where earlier versions put it, so an
  /// existing app keeps opening the same file. New apps should pass
  /// [DbLocation.applicationSupport]; `nimvello install nimvello_db` does.
  final DbLocation location;

  /// Overrides how [location] maps to a directory. Defaults to
  /// `path_provider`.
  final DbDirectoryResolver? directoryResolver;

  /// Table names whose rows are deleted on logout (`DELETE FROM "<table>"` —
  /// all rows, schema and connection preserved), all inside a single
  /// transaction so a failure partway through rolls back every delete rather
  /// than leaving some tables cleared and others not. Use this for simple
  /// "wipe the whole table" cases; for anything more selective (a `WHERE`
  /// clause, a `VACUUM`, etc.) use [onLogout] instead or in addition.
  ///
  /// Table names are allowlisted against [isValidSqlIdentifier] (see
  /// [register]) before being interpolated into the (double-quoted)
  /// `DELETE FROM` statement -- they can't be bound as query parameters the
  /// way values can.
  final List<String> clearOnLogout;

  /// Optional callback for logout-time data clearing that needs more nuance
  /// than a blanket per-table delete (selective/per-user `WHERE` deletes,
  /// vacuuming, etc.). Runs after [clearOnLogout]'s deletes.
  final Future<void> Function(SqlDatabase db)? onLogout;

  /// Whether boot waits until the database is open and migrated. A failed
  /// migration then fails the boot instead of the first query.
  final bool eagerOpen;

  NimvelloDbPlugin({
    this.eagerOpen = false,
    this.databaseName = 'app.db',
    this.version = 1,
    this.migrations = const [],
    this.executor,
    this.location = DbLocation.documents,
    this.directoryResolver,
    this.clearOnLogout = const [],
    this.onLogout,
  });

  /// Creates a [NimvelloDbPlugin] configured from a declarative [DbSchema].
  NimvelloDbPlugin.fromSchema(
    DbSchema schema, {
    QueryExecutor? executor,
    DbDirectoryResolver? directoryResolver,
    Future<void> Function(SqlDatabase db)? onLogout,
    bool eagerOpen = false,
  }) : this(
         eagerOpen: eagerOpen,
         databaseName: schema.databaseName,
         version: schema.version,
         migrations: schema.migrations,
         clearOnLogout: schema.clearOnLogout,
         location: schema.location,
         directoryResolver: directoryResolver,
         executor: executor,
         onLogout: onLogout,
       );

  /// A database in memory with the tables of [schema], for `testBoot`. Not on
  /// Web.
  NimvelloDbPlugin.inMemory(DbSchema schema)
    : this.fromSchema(schema, executor: inMemoryNimvelloDbExecutor());

  @override
  String get name => 'nimvello_db';

  @override
  Future<void> register(NimvelloContext context) async {
    final db = AppDatabase(
      databaseName: databaseName,
      version: version,
      migrations: migrations,
      executor: executor,
      location: location,
      directoryResolver: directoryResolver,
    );
    // An executor that was passed in belongs to the caller, who may boot with
    // it again.
    if (executor == null) context.onDispose(db.close);
    if (eagerOpen) {
      await db.open();
    } else {
      db.openOnFirstQuery();
    }
    context.put<AppDatabase>(db);

    if (clearOnLogout.isNotEmpty || onLogout != null) {
      for (final table in clearOnLogout) {
        validateSqlIdentifier(table, argumentName: 'clearOnLogout');
      }

      context.onBeforeLogout(name, () async {
        // Run every clearOnLogout delete inside a single transaction: if a
        // later DELETE throws, earlier ones roll back too, rather than
        // leaving some tables cleared and others not. A hook that throws is
        // recorded as pending and runs again.
        final clearedTables = <String>{};
        await db.db.transaction(() async {
          for (final table in clearOnLogout) {
            // Table name is double-quoted as a SQL identifier (not a bound
            // parameter -- identifiers can't be bound) so a valid-but-SQL-
            // keyword table name (e.g. `order`) still works; the
            // validateSqlIdentifier() allowlist above already rejects
            // anything a `"`-quoted identifier wouldn't safely contain.
            final affected = await db.db.customUpdate(
              'DELETE FROM "$table"',
              updateKind: UpdateKind.delete,
            );
            if (affected > 0) {
              clearedTables.add(table);
            }
          }
        });
        // Notify only after the transaction has committed, so watchers never
        // see a "table changed" event for a delete that ends up rolled back.
        if (clearedTables.isNotEmpty) {
          db.db.notifyUpdates({
            for (final table in clearedTables)
              TableUpdate(table, kind: UpdateKind.delete),
          });
        }
        await onLogout?.call(db.db);
      });
    }
  }
}

/// Package-level facade for the database [NimvelloDbPlugin] registers. Kept
/// out of core `Nimvello` so the framework stays agnostic of this plugin.
class NimvelloDb {
  const NimvelloDb._();

  static AppDatabase get instance => Get.find<AppDatabase>();

  static SqlDatabase get db => instance.db;

  /// Binds a [DbTable] to the registered [AppDatabase].
  static DbTable<T, ID> table<T, ID>({
    required String table,
    required T Function(Map<String, dynamic>) fromMap,
    required Map<String, dynamic> Function(T) toMap,
    String primaryKey = 'id',
  }) {
    return DbTable<T, ID>(
      db: db,
      table: table,
      fromMap: fromMap,
      toMap: toMap,
      primaryKey: primaryKey,
    );
  }
}
