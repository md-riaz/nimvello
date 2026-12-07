import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';

typedef FixtureDiagnostic = ({
  String severity,
  String code,
  String file,
  int line,
});

Future<List<FixtureDiagnostic>> analyzeFixture(Directory app) async {
  final pubspec = File.fromUri(app.uri.resolve('pubspec.yaml'));
  if (!pubspec.existsSync()) {
    pubspec.writeAsStringSync('name: fixture\nenvironment:\n  sdk: ^3.13.0\n');
  }
  File.fromUri(app.uri.resolve('analysis_options.yaml')).writeAsStringSync('''
plugins:
  nimvello_lints:
    path: ${jsonEncode(Directory.current.path)}
''');

  final result = await Process.run(Platform.resolvedExecutable, [
    'analyze',
    '--format=machine',
    app.path,
  ], workingDirectory: app.path);
  final output = '${result.stdout}\n${result.stderr}';
  expect(output, isNot(contains('PLUGIN_ERROR')), reason: output);
  final diagnostics = [
    for (final line in const LineSplitter().convert(output))
      if (line.split('|') case [
        final severity,
        _,
        final code,
        final file,
        final row,
        _,
        _,
        ...,
      ])
        (
          severity: severity,
          code: code.toLowerCase().split('/').last,
          file: file.replaceAll(r'\\', '\\'),
          line: int.parse(row),
        ),
  ];
  expect(diagnostics, isNotEmpty, reason: output);
  return diagnostics;
}
