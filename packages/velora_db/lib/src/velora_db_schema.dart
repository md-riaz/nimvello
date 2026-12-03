import 'migration/migration_runner.dart';
import 'migration/velora_migration.dart';

/// Declarative database schema shared between app startup
/// (`VeloraDbPlugin.fromSchema`) and in-memory test instances
/// (`VeloraDatabase.inMemory`).
class VeloraDbSchema {
  final String databaseName;
  final int version;
  final List<VeloraMigration> migrations;
  final List<String> clearOnLogout;

  const VeloraDbSchema({
    this.databaseName = 'app.db',
    this.version = 1,
    this.migrations = const [],
    this.clearOnLogout = const [],
  });

  /// Uses the highest migration version, with a minimum of 1.
  ///
  /// Keep an explicit [version] for existing databases whose recorded version
  /// was set independently of the migration list.
  factory VeloraDbSchema.fromMigrations({
    String databaseName = 'app.db',
    required List<VeloraMigration> migrations,
    List<String> clearOnLogout = const [],
  }) {
    final runner = VeloraMigrationRunner(migrations);
    final version = runner.maxVersion;
    return VeloraDbSchema(
      databaseName: databaseName,
      version: version > 0 ? version : 1,
      migrations: runner.migrations,
      clearOnLogout: clearOnLogout,
    );
  }
}
