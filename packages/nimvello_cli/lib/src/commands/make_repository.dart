import 'dart:io';

import 'package:path/path.dart' as p;

import '../generators/database.dart';
import '../shared/failure.dart';
import '../shared/files.dart';
import '../shared/naming.dart';

void runMakeRepository(List<String> args) {
  if (args.length != 1 || args.first.startsWith('-')) fail('Expected a name.');
  final name = snakeCase(args.first);
  final className = pascalCase(name);
  final path = p.join('lib', 'app', 'data', '${name}_repository.dart');
  if (File(path).existsSync()) fail('File already exists: $path');
  writeFile(path, generateRepositoryClass(className));
  stdout.writeln('Created $path');
}
