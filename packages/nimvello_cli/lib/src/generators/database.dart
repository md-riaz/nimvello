import '../shared/naming.dart';
import 'module_fields.dart';
import 'templates.g.dart';

String generateMigration(String className, int version) => databaseMigrationDart
    .render({'className': className, 'version': '$version'});

String generateRepositoryClass(String className) =>
    databaseRepositoryDart.render({'className': className});

/// The migration that creates the table of the offline module [name].
String generateOfflineMigration(
  String migration,
  int version,
  String name,
  List<ModuleField> fields,
) => databaseOfflineMigrationDart.render({
  'className': pascalCase(migration),
  'version': '$version',
  'name': name,
  'columns': tableColumns(fields),
});
