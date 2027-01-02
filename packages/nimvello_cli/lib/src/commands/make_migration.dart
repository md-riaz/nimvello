import 'dart:io';

import 'package:nimvello_cli/nimvello_cli.dart';
import 'package:path/path.dart' as p;

import '../generators/database.dart';
import '../shared/failure.dart';
import '../shared/migrations.dart';
import '../shared/naming.dart';
import '../shared/project_plan.dart';

void runMakeMigration(List<String> args) {
  if (args.length != 1 || args.first.startsWith('-')) fail('Expected a name.');
  final pubspec = File(p.join(Directory.current.path, 'pubspec.yaml'));
  if (!pubspec.existsSync() ||
      !pubspecDeclaresDependency(pubspec.readAsStringSync(), 'nimvello_db')) {
    fail(
      '`nimvello_db` is not declared in pubspec.yaml. '
      'Run `nimvello install nimvello_db` before generating migrations.',
    );
  }
  final name = snakeCase(args.first);
  final className = pascalCase(name);
  final path = p.join(
    'lib',
    'database',
    'migrations',
    '${name}_migration.dart',
  );
  final version = nextAppMigrationVersion();
  final plan = ProjectPlan()
    ..create(
      path,
      generateMigration(className, version),
      taken: () => fail('File already exists: $path'),
    )
    ..say('Created $path');
  registerMigration(plan, name, version);
  plan.apply();
}
