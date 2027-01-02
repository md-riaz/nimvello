import 'dart:io';

import 'package:nimvello_cli/nimvello_cli.dart';
import 'package:path/path.dart' as p;

import 'files.dart';
import 'naming.dart';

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
void registerMigration(String name, int version, {String? table}) {
  final schemaFile = File(p.join('lib', 'database', 'schema.dart'));
  final mainFile = File(p.join('lib', 'main.dart'));
  final className = '${pascalCase(name)}Migration';
  final exists = schemaFile.existsSync();
  final main = exists ? null : useAppSchema(readIfExists(mainFile));
  final schema = exists || main != null
      ? addMigrationToSchema(
          exists ? schemaFile.readAsStringSync() : emptySchema,
          file: '${name}_migration.dart',
          className: className,
          table: table,
        )
      : null;
  if (schema == null) {
    stdout.writeln(
      'Add $className() to the migrations of your database. If you pass a '
      'version to it, make that $version.'
      '${table == null ? '' : " Add '$table' to clearOnLogout."}',
    );
    return;
  }
  writeFile(schemaFile.path, schema);
  if (main != null) mainFile.writeAsStringSync(main);
  stdout.writeln('Added $className to ${schemaFile.path}.');
}
