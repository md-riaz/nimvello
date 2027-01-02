import '../shared/naming.dart';
import 'module_fields.dart';

String generateMigration(String className, int version) =>
    '''import 'package:nimvello_db/nimvello_db.dart';

class ${className}Migration extends DbMigration {
  @override
  int get version => $version;

  @override
  Future<void> up(DbMigrationContext context) async {
    // await context.execute('ALTER TABLE posts ADD COLUMN body TEXT');
  }
}
''';

String generateRepositoryClass(String className) =>
    '''class ${className}Repository {
  // Add data access methods here.
}
''';

/// The migration that creates the table of the offline module [name].
String generateOfflineMigration(
  String migration,
  int version,
  String name,
  List<ModuleField> fields,
) =>
    """import 'package:nimvello_db/nimvello_db.dart';

class ${pascalCase(migration)}Migration extends DbMigration {
  @override
  int get version => $version;

  @override
  Future<void> up(DbMigrationContext context) async {
    await context.execute('''
      CREATE TABLE $name (
        id TEXT PRIMARY KEY,
        ${tableColumns(fields)}
      )
    ''');
  }
}
""";
