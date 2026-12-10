import 'migration/migration_runner.dart';
import 'migration/migration.dart';

/// Declarative database schema shared between app startup
/// (`NimvelloDbPlugin.fromSchema`) and in-memory test instances
/// (`AppDatabase.inMemory`).
class DbSchema {
  final String databaseName;
  final int version;
  final List<DbMigration> migrations;
  final List<String> clearOnLogout;

  const DbSchema({
    this.databaseName = 'app.db',
    this.version = 1,
    this.migrations = const [],
    this.clearOnLogout = const [],
  });

  /// Uses the highest migration version, with a minimum of 1.
  ///
  /// Keep an explicit [version] for existing databases whose recorded version
  /// was set independently of the migration list.
  factory DbSchema.fromMigrations({
    String databaseName = 'app.db',
    required List<DbMigration> migrations,
    List<String> clearOnLogout = const [],
  }) {
    final runner = DbMigrationRunner(migrations);
    final version = runner.maxVersion;
    return DbSchema(
      databaseName: databaseName,
      version: version > 0 ? version : 1,
      migrations: runner.migrations,
      clearOnLogout: clearOnLogout,
    );
  }
}

typedef NimvelloDbSchema = DbSchema;
