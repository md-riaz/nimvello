import 'dart:io';

import 'package:nimvello_cli/nimvello_cli.dart';
import 'package:path/path.dart' as p;

import 'naming.dart';
import 'project_plan.dart';

int nextAppMigrationVersion() {
  final directory = Directory(p.join('lib', 'database', 'migrations'));
  return nextMigrationVersion([
    if (directory.existsSync())
      for (final file in directory.listSync().whereType<File>())
        if (file.path.endsWith('.dart')) file.readAsStringSync(),
  ]);
}

/// Adds the migration [name] to `lib/database/schema.dart`, and [table] to the
/// tables that a logout empties. The first migration also makes that file and
/// has `lib/main.dart` open it.
void registerMigration(
  ProjectPlan plan,
  String name,
  int version, {
  String? table,
}) {
  final schemaPath = p.join('lib', 'database', 'schema.dart');
  final mainPath = p.join('lib', 'main.dart');
  final className = '${pascalCase(name)}Migration';
  final exists = plan.exists(schemaPath);
  final main = exists ? null : useAppSchema(plan.readIfExists(mainPath));
  final schema = exists || main != null
      ? addMigrationToSchema(
          exists ? plan.read(schemaPath) : emptySchema,
          file: '${name}_migration.dart',
          className: className,
          table: table,
        )
      : null;
  if (schema == null) {
    plan.say(
      'Add $className() to the migrations of your database. If you pass a '
      'version to it, make that $version.'
      '${table == null ? '' : " Add '$table' to clearOnLogout."}',
    );
    return;
  }
  plan.write(schemaPath, schema);
  if (main != null) plan.write(mainPath, main);
  plan.say('Added $className to $schemaPath.');
}
