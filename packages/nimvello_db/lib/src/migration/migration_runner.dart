import 'dart:math' as math;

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
  ///
  /// All steps and `user_version` = [version] are committed in one
  /// transaction, so a failed first launch leaves an empty database. A
  /// migration that is not [DbMigration.transactional] splits that
  /// transaction: what ran before it is committed with the version reached, and
  /// the next launch resumes from there as an upgrade.
  Future<void> onCreate(DbMigrationContext context, int version) async {
    final batch = <DbMigration>[];

    Future<void> commit(int userVersion) async {
      if (batch.isEmpty) return;
      await runMigrationStep(
        context,
        () async {
          for (final migration in batch) {
            await migration.up(context);
          }
        },
        userVersion: userVersion,
        transactional: true,
      );
      batch.clear();
    }

    for (final migration in migrations) {
      if (migration.transactional) {
        batch.add(migration);
        continue;
      }
      if (batch.isNotEmpty) {
        await commit(math.min(batch.last.version, version));
      }
      await runMigrationStep(
        context,
        () => migration.up(context),
        userVersion: math.min(migration.version, version),
        transactional: false,
      );
    }
    await commit(version);
  }

  /// Runs [DbMigration.up] for every migration whose version falls in
  /// `(oldVersion, newVersion]`, in version order. Wire this as drift's
  /// `MigrationStrategy.onUpgrade` when `newVersion > oldVersion`.
  ///
  /// Each step is committed together with its own version as
  /// `user_version`, so a failure leaves the database at the last completed
  /// step.
  Future<void> onUpgrade(
    DbMigrationContext context,
    int oldVersion,
    int newVersion,
  ) async {
    for (final migration in migrations) {
      if (migration.version > oldVersion && migration.version <= newVersion) {
        await runMigrationStep(
          context,
          () => migration.up(context),
          userVersion: migration.version,
          transactional: migration.transactional,
        );
      }
    }
  }

  /// Runs [DbMigration.down] for every migration whose version falls in
  /// `(newVersion, oldVersion]`, in descending version order. Wire this as
  /// drift's `MigrationStrategy.onUpgrade` when `newVersion < oldVersion`
  /// (drift's `onUpgrade` callback handles both upgrades and downgrades --
  /// unlike sqflite, there's no separate `onDowngrade` hook to wire).
  ///
  /// Each step is committed together with `user_version` set to one below the
  /// reverted migration's version, so a failure leaves the database at the last
  /// completed step.
  Future<void> onDowngrade(
    DbMigrationContext context,
    int oldVersion,
    int newVersion,
  ) async {
    for (final migration in migrations.reversed) {
      if (migration.version > newVersion && migration.version <= oldVersion) {
        await runMigrationStep(
          context,
          () => migration.down(context),
          userVersion: migration.version - 1,
          transactional: migration.transactional,
        );
      }
    }
  }
}
