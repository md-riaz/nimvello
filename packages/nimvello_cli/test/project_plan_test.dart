/// A command that cannot finish leaves the project as it was.
library;

import 'dart:convert';
import 'dart:io';

import 'package:nimvello_cli/src/shared/project_plan.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

final _cli = p.join(Directory.current.path, 'bin', 'nimvello_cli.dart');

void main() {
  late Directory temp;
  late String app;

  setUp(() {
    temp = Directory.systemTemp.createTempSync('nimvello_plan_');
    app = p.join(temp.path, 'app');
  });
  tearDown(() => temp.deleteSync(recursive: true));

  String path(String file) => p.join(app, file);

  void write(String file, String content) => File(path(file))
    ..createSync(recursive: true)
    ..writeAsStringSync(content);

  // Latin-1 keeps every byte, so it also reads a file that is not UTF-8.
  Map<String, String> snapshot() => {
    for (final entry in temp.listSync(recursive: true, followLinks: false))
      entry.path: entry is File
          ? entry.readAsStringSync(encoding: latin1)
          : '${entry.runtimeType}',
  };

  Future<ProcessResult> run(List<String> args, {String? directory}) =>
      Process.run(Platform.resolvedExecutable, [
        _cli,
        ...args,
      ], workingDirectory: directory ?? app);

  group('a command that would fail halfway changes nothing:', () {
    setUp(() async {
      final made = await run([
        'new',
        'app',
        '--no-platforms',
        '--no-pub-get',
      ], directory: temp.path);
      expect(made.exitCode, 0, reason: '${made.stderr}');
    });

    Future<void> expectRefused(List<String> args, String reason) async {
      final before = snapshot();
      final result = await run(args);
      expect(result.exitCode, isNot(0));
      expect(result.stderr, contains(reason));
      expect(result.stdout, isEmpty);
      expect(snapshot(), before);
    }

    test('install, when only the prerequisite is on pub.dev', () async {
      final pubspec = File(path('pubspec.yaml'));
      pubspec.writeAsStringSync(
        pubspec.readAsStringSync().replaceFirst(
          RegExp(r'  nimvello:\n    path: .*\n'),
          '  nimvello: ^1.0.0\n',
        ),
      );
      await expectRefused([
        'install',
        'nimvello_fcm',
        '--no-pub-get',
      ], 'nimvello_fcm is not on pub.dev yet');
    });

    test('make:module, with a module map that is not JSON', () async {
      write('.ai/module-map.json', 'not json');
      await expectRefused([
        'make:module',
        'posts',
        '--crud',
      ], 'FormatException');
    });

    test('make:auth, with a file where a directory goes', () async {
      write('lib/app/modules/auth/widgets', 'mine');
      await expectRefused(['make:auth'], 'is not a directory');
    });

    test('make:notifications, before it installs the package', () async {
      write('lib/app/modules/notifications', 'mine');
      await expectRefused(['make:notifications'], 'is not a directory');
    });

    test('make:lang, with a main.dart that is not UTF-8', () async {
      File(path('lib/main.dart')).writeAsBytesSync([0xe9]);
      await expectRefused(['make:lang', 'bn'], 'lib/main.dart');
    });

    test('make:migration, with a schema that is not UTF-8', () async {
      final installed = await run(['install', 'nimvello_db', '--no-pub-get']);
      expect(installed.exitCode, 0, reason: '${installed.stderr}');
      File(path('lib/database/schema.dart'))
        ..createSync(recursive: true)
        ..writeAsBytesSync([0xe9]);
      await expectRefused(['make:migration', 'create_notes'], 'schema.dart');
    });
  });

  group('ProjectPlan', () {
    setUp(() => Directory(app).createSync());

    void expectRefused(ProjectPlan plan) {
      final before = snapshot();
      expect(plan.apply, throwsA(isA<FileSystemException>()));
      expect(snapshot(), before);
    }

    ProjectPlan planned() => ProjectPlan(app)..write(path('first'), 'first');

    test('a later part of a plan reads what an earlier one writes', () {
      final plan = ProjectPlan(app)..write(path('a'), 'one');
      plan.write(path('a'), '${plan.read(path('a'))} two');
      expect(File(path('a')).existsSync(), isFalse);
      plan.apply();
      expect(File(path('a')).readAsStringSync(), 'one two');
    });

    test('refuses a target outside the project', () {
      expectRefused(planned()..write(path('../outside'), ''));
    });

    test('refuses a target behind a link that leaves the project', () {
      Directory(p.join(temp.path, 'elsewhere')).createSync();
      Link(path('lib')).createSync(p.join(temp.path, 'elsewhere'));
      expectRefused(planned()..write(path('lib/a.dart'), ''));
    }, testOn: '!windows');

    test('refuses a file where a directory is', () {
      Directory(path('web')).createSync();
      expectRefused(planned()..write(path('web'), ''));
    });

    test('refuses a file that create finds taken', () {
      write('mine', 'mine');
      final before = snapshot();
      final plan = planned()
        ..create(
          path('mine'),
          'theirs',
          taken: () => throw StateError('taken'),
        );
      expect(plan.apply, throwsStateError);
      expect(snapshot(), before);
    });
  });
}
