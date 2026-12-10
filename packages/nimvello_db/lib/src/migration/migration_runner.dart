import 'migration.dart';

/// Drives a list of [DbMigration]s deterministically against drift's
/// `MigrationStrategy` (`onCreate` / `onUpgrade`, the latter also covering
/// downgrades -- see [onDowngrade]) lifecycle hooks.
///
/// Migrations are sorted by [DbMigration.version] ascending at
/// construction time; a duplicate version throws [ArgumentError] immediately
/// rather than silently running migrations in an unspecified order.
class DbMigrationRunner {
  /// Migrations sorted by [DbMigration.version], ascending.
  final List<DbMigration> migrations;

  DbMigrationRunner(List<DbMigration> migrations)
    : migrations = _sorted(migrations);

  static List<DbMigration> _sorted(List<DbMigration> migrations) {
    final sorted = [...migrations]
      ..sort((a, b) => a.version.compareTo(b.version));
    final seen = <int>{};
    for (final migration in sorted) {
      if (!seen.add(migration.version)) {
        throw ArgumentError(
          'Duplicate DbMigration version: ${migration.version}. '
          'Each migration passed to a AppDatabase must have a unique version.',
        );
      }
    }
    return List.unmodifiable(sorted);
  }

  /// The highest known migration version, or `0` if there are no migrations.
  int get maxVersion => migrations.isEmpty ? 0 : migrations.last.version;

  /// Runs every migration's [DbMigration.up], in version order. Wire
  /// this as drift's `MigrationStrategy.onCreate` for a brand-new database.
  Future<void> onCreate(DbMigrationContext context, int version) async {
    for (final migration in migrations) {
      await migration.up(context);
    }
  }

  /// Runs [DbMigration.up] for every migration whose version falls in
  /// `(oldVersion, newVersion]`, in version order. Wire this as drift's
  /// `MigrationStrategy.onUpgrade` when `newVersion > oldVersion`.
  Future<void> onUpgrade(
    DbMigrationContext context,
    int oldVersion,
    int newVersion,
  ) async {
    for (final migration in migrations) {
      if (migration.version > oldVersion && migration.version <= newVersion) {
        await migration.up(context);
      }
    }
  }

  /// Runs [DbMigration.down] for every migration whose version falls in
  /// `(newVersion, oldVersion]`, in descending version order. Wire this as
  /// drift's `MigrationStrategy.onUpgrade` when `newVersion < oldVersion`
  /// (drift's `onUpgrade` callback handles both upgrades and downgrades --
  /// unlike sqflite, there's no separate `onDowngrade` hook to wire).
  Future<void> onDowngrade(
    DbMigrationContext context,
    int oldVersion,
    int newVersion,
  ) async {
    for (final migration in migrations.reversed) {
      if (migration.version > newVersion && migration.version <= oldVersion) {
        await migration.down(context);
      }
    }
  }
}

typedef NimvelloMigrationRunner = DbMigrationRunner;
