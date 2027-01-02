import 'dart:io';

import 'package:nimvello_cli/nimvello_cli.dart';
import 'package:path/path.dart' as p;

/// The Git repository this CLI was activated from, read from the lockfile
/// that pub keeps beside the tool.
NimvelloGitSource? gitSource() {
  final config = Platform.packageConfig;
  final starts = [
    if (config != null) p.dirname(filePath(config)),
    p.dirname(Platform.script.toFilePath()),
  ];
  for (var dir in starts) {
    while (true) {
      final lockfile = File(p.join(dir, 'pubspec.lock'));
      if (lockfile.existsSync()) {
        final source = nimvelloGitSource(lockfile.readAsStringSync());
        if (source != null) return source;
        // The nearest lockfile is the one of this CLI. Another one further up
        // says nothing about where it came from.
        break;
      }
      final parent = p.dirname(dir);
      if (parent == dir) break;
      dir = parent;
    }
  }
  return null;
}

/// [location] as a path: `--packages` takes a path or a file URI.
String filePath(String location) => location.startsWith('file:')
    ? Uri.parse(location).toFilePath()
    : p.absolute(location);

String? nimvelloPackagePath(String generatedRoot) {
  final cliDir = File(Platform.script.toFilePath()).parent;
  final candidates = <Directory>[
    Directory(p.normalize(p.join(cliDir.path, '..', '..', 'nimvello'))),
    Directory(
      p.normalize(p.join(cliDir.path, '..', '..', 'Packages', 'nimvello')),
    ),
    Directory(
      p.normalize(p.join(Directory.current.path, 'Packages', 'nimvello')),
    ),
    Directory(
      p.normalize(p.join(Directory.current.path, 'packages', 'nimvello')),
    ),
  ];
  for (final candidate in candidates) {
    if (File(p.join(candidate.path, 'pubspec.yaml')).existsSync()) {
      return p
          .relative(candidate.path, from: generatedRoot)
          .replaceAll('\\', '/');
    }
  }
  return null;
}
