import 'package:drift/drift.dart';

import '../query/sql_identifier.dart';

/// An engine-agnostic handle passed to [DbMigration.up] / [.down],
/// wrapping just enough of the underlying drift database to run raw SQL --
/// migrations stay plain SQL strings and never need to know they're running
/// against drift (or, before this package's engine swap, sqflite).
class DbMigrationContext {
  final GeneratedDatabase _db;

  const DbMigrationContext(this._db);

  /// Executes a raw SQL statement (DDL like `CREATE TABLE`/`ALTER TABLE`, or
  /// a DML statement), optionally binding positional `?` placeholders to
  /// [args].
  Future<void> execute(String sql, [List<Object?> args = const []]) {
    return _db.customStatement(sql, args);
  }

  /// Whether [table] has [column]. False when the table does not exist. Both
  /// names are matched without regard to case, as SQLite does.
  ///
  /// Throws an [ArgumentError] if either name is not a valid, unquoted SQL
  /// identifier.
  Future<bool> hasColumn(String table, String column) async {
    validateSqlIdentifier(table, argumentName: 'table');
    validateSqlIdentifier(column, argumentName: 'column');
    // table_xinfo, unlike table_info, also lists generated columns.
    final rows = await _db
        .customSelect(
          'SELECT 1 FROM pragma_table_xinfo(?) '
          'WHERE name = ? COLLATE NOCASE',
          variables: [Variable<String>(table), Variable<String>(column)],
        )
        .get();
    return rows.isNotEmpty;
  }

  /// Runs `ALTER TABLE ... ADD COLUMN` only when [hasColumn] is false, so the
  /// migration can safely run again. An existing column is left as it is, even
  /// if its type or default differs from [definition]. A missing table is an
  /// error.
  ///
  /// [definition] is the type and constraints, for example
  /// `"TEXT NOT NULL DEFAULT ''"`. It is spliced into the statement as SQL, so
  /// write it in the app and never build it from user or server input.
  ///
  /// Throws an [ArgumentError] if [table] or [column] is not a valid, unquoted
  /// SQL identifier.
  Future<void> addColumnIfMissing(
    String table,
    String column,
    String definition,
  ) async {
    if (await hasColumn(table, column)) return;
    await execute('ALTER TABLE "$table" ADD COLUMN "$column" $definition');
  }
}

/// A single, versioned schema change.
///
/// Implement one class per schema revision. [version] must be unique among
/// the migrations passed to a given `AppDatabase` — see
/// `DbMigrationRunner`, which sorts migrations by [version] and rejects
/// duplicates.
abstract class DbMigration {
  const DbMigration();

  /// This migration's schema version.
  int get version;

  /// Applies this migration's schema changes.
  Future<void> up(DbMigrationContext context);

  /// Reverts this migration's schema changes. Optional — defaults to a
  /// no-op, since most apps never need to roll a schema back.
  Future<void> down(DbMigrationContext context) async {}

  /// Whether [up] and [down] run inside a transaction. Defaults to `true`, so
  /// a step either applies completely, together with its new
  /// `PRAGMA user_version`, or not at all.
  ///
  /// Return `false` for statements that SQLite refuses or ignores inside a
  /// transaction (`VACUUM`, `PRAGMA journal_mode`, `PRAGMA foreign_keys`,
  /// `BEGIN`). Such a step is not atomic: if it is interrupted, it runs again
  /// on the next launch, so write it to be safe to repeat.
  bool get transactional => true;
}

/// Runs one migration [step] and then records [userVersion] in
/// `PRAGMA user_version`, both in one transaction when [transactional].
///
/// Used by `DbMigrationRunner`; not exported from the package.
Future<void> runMigrationStep(
  DbMigrationContext context,
  Future<void> Function() step, {
  required int userVersion,
  required bool transactional,
}) async {
  Future<void> run() async {
    await step();
    // `user_version` lives in the database file, so it rolls back with the
    // rest of the transaction. Drift writes the schema version again after
    // all migrations, which is harmless.
    await context.execute('PRAGMA user_version = $userVersion');
  }

  await (transactional ? context._db.transaction(run) : run());
}
