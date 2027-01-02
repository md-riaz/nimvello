import 'package:path/path.dart' as p;

import '../generators/database.dart';
import '../shared/failure.dart';
import '../shared/naming.dart';
import '../shared/project_plan.dart';

void runMakeRepository(List<String> args) {
  if (args.length != 1 || args.first.startsWith('-')) fail('Expected a name.');
  final name = snakeCase(args.first);
  final className = pascalCase(name);
  final path = p.join('lib', 'app', 'data', '${name}_repository.dart');
  ProjectPlan()
    ..create(
      path,
      generateRepositoryClass(className),
      taken: () => fail('File already exists: $path'),
    )
    ..say('Created $path')
    ..apply();
}
