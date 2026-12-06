import 'migration/migration_runner.dart';
import 'migration/nimvello_migration.dart';

/// Declarative database schema shared between app startup
/// (`NimvelloDbPlugin.fromSchema`) and in-memory test instances
/// (`NimvelloDatabase.inMemory`).
class NimvelloDbSchema {
  final String databaseName;
  final int version;
  final List<NimvelloMigration> migrations;
  final List<String> clearOnLogout;

  const NimvelloDbSchema({
    this.databaseName = 'app.db',
    this.version = 1,
    this.migrations = const [],
    this.clearOnLogout = const [],
  });

  /// Uses the highest migration version, with a minimum of 1.
  ///
  /// Keep an explicit [version] for existing databases whose recorded version
  /// was set independently of the migration list.
  factory NimvelloDbSchema.fromMigrations({
    String databaseName = 'app.db',
    required List<NimvelloMigration> migrations,
    List<String> clearOnLogout = const [],
  }) {
    final runner = NimvelloMigrationRunner(migrations);
    final version = runner.maxVersion;
    return NimvelloDbSchema(
      databaseName: databaseName,
      version: version > 0 ? version : 1,
      migrations: runner.migrations,
      clearOnLogout: clearOnLogout,
    );
  }
}
