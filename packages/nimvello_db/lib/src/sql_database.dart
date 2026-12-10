import 'package:drift/drift.dart';

import 'migration/migration_runner.dart';
import 'migration/migration.dart';

/// The concrete, **schema-less** drift [GeneratedDatabase] every
/// `AppDatabase` wraps.
///
/// It declares an empty schema ([allTables] / [allSchemaEntities] are always
/// `const []`) -- there are no drift-generated table classes and no
/// `build_runner`/codegen involved. Every table is created by a
/// [DbMigration] via raw SQL (through [DbMigrationContext]), and
/// every read/write elsewhere in this package goes through drift's
/// `customSelect` / `customStatement` / `batch` APIs rather than drift's
/// typed Dart query builder.
///
/// Schema changes are still driven by drift's own `PRAGMA user_version`
/// machinery: [schemaVersion] is the configured database version,
/// and [migration] wires `onCreate` /
/// `onUpgrade` to the runner. Notably, drift's `onUpgrade` fires for *both*
/// upgrades and downgrades (`from`/`to` in either order), so a single wire-up
/// covers what sqflite needed a separate `onDowngrade` hook for.
class SqlDatabase extends GeneratedDatabase {
  final int _schemaVersion;
  final DbMigrationRunner _runner;

  SqlDatabase(
    super.executor, {
    required int schemaVersion,
    required DbMigrationRunner runner,
  }) : _schemaVersion = schemaVersion,
       _runner = runner;

  @override
  int get schemaVersion => _schemaVersion;

  @override
  Iterable<TableInfo> get allTables => const [];

  @override
  Iterable<DatabaseSchemaEntity> get allSchemaEntities => const [];

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) =>
        _runner.onCreate(DbMigrationContext(m.database), schemaVersion),
    onUpgrade: (m, from, to) async {
      final context = DbMigrationContext(m.database);
      if (to > from) {
        await _runner.onUpgrade(context, from, to);
      } else if (to < from) {
        await _runner.onDowngrade(context, from, to);
      }
    },
    // SQLite disables foreign key enforcement by default on every new
    // connection (it's a per-connection PRAGMA, not a persisted schema
    // setting), so without this, `ON DELETE`/`ON UPDATE` foreign key actions
    // declared in app migrations would silently never fire -- contradicting
    // DbTable.insert()'s dartdoc note that REPLACE-driven deletes can
    // cascade FK actions.
    beforeOpen: (details) => customStatement('PRAGMA foreign_keys = ON'),
  );
}

typedef NimvelloSqlDatabase = SqlDatabase;
