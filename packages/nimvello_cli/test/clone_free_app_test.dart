import 'dart:io';
import 'dart:isolate';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:yaml/yaml.dart';

/// Installs the CLI the way a new user does, from a Git URL and without a
/// checkout, then creates, extends and tests an app. The URL is this
/// repository, so the test covers the last commit, not uncommitted changes.
void main() {
  test(
    'an app is created and tested without cloning Nimvello',
    () async {
      try {
        await Process.run('flutter', ['--version']);
      } on ProcessException {
        markTestSkipped('Flutter is required to create an app.');
        return;
      }
      final temp = Directory.systemTemp.createTempSync('nimvello_clone_free_');
      addTearDown(() => temp.deleteSync(recursive: true));
      // The checkout, whatever the current directory is.
      final top = await Process.run('git', [
        '-C',
        p.dirname(
          Isolate.resolvePackageUriSync(
            Uri.parse('package:nimvello_cli/nimvello_cli.dart'),
          )!.toFilePath(),
        ),
        'rev-parse',
        '--show-toplevel',
      ]);
      expect(top.exitCode, 0, reason: '${top.stderr}');
      final url = Uri.directory(top.stdout.toString().trim()).toString();
      final cache = '${temp.path}/pub_cache';

      Future<ProcessResult> run(
        String executable,
        List<String> args, {
        String? directory,
      }) async {
        final result = await Process.run(
          executable,
          args,
          workingDirectory: directory ?? temp.path,
          environment: {'PUB_CACHE': cache},
        );
        expect(
          result.exitCode,
          0,
          reason: '$executable $args\n${result.stdout}\n${result.stderr}',
        );
        return result;
      }

      await run('dart', [
        'pub',
        'global',
        'activate',
        '--source',
        'git',
        url,
        '--git-path',
        'packages/nimvello_cli',
      ]);
      await run('$cache/bin/nimvello', [
        'new',
        'blog',
        '--with-users',
        '--platforms=android,web,macos',
      ]);

      final app = '${temp.path}/blog';
      final pubspec = loadYaml(File('$app/pubspec.yaml').readAsStringSync());
      expect(pubspec['dependencies']['nimvello'], {
        'git': {'url': url, 'path': 'packages/nimvello'},
      });
      expect(
        pubspec['dev_dependencies']['nimvello_cli']['git']['path'],
        'packages/nimvello_cli',
      );
      expect(File('$app/web/index.html').existsSync(), isTrue);
      expect(
        File('$app/android/app/src/main/AndroidManifest.xml')
            .readAsStringSync(),
        contains('android.permission.INTERNET'),
      );
      for (final build in ['DebugProfile', 'Release']) {
        expect(
          File('$app/macos/Runner/$build.entitlements').readAsStringSync(),
          contains('com.apple.security.network.client'),
        );
      }

      await run('$cache/bin/nimvello', ['make:auth'], directory: app);
      await run('dart', [
        'run',
        'nimvello_cli',
        'make:module',
        'posts',
        ...['title', 'price:number', 'published_on:date', 'note:text:nullable'],
        '--crud',
      ], directory: app);
      await run('dart', [
        'run',
        'nimvello_cli',
        'make:module',
        'articles',
        '--crud',
        '--full',
      ], directory: app);
      // Installs nimvello_db and nimvello_offline.
      await run('dart', [
        'run',
        'nimvello_cli',
        'make:module',
        'notes',
        ...['title', 'pages:integer', 'price:number:nullable', 'done:bool'],
        ...['due_on:date', 'body:text:nullable'],
        '--offline',
      ], directory: app);
      for (final file in ['sqlite3.wasm', 'drift_worker.dart.js']) {
        expect(File('$app/web/$file').existsSync(), isTrue, reason: file);
      }
      await run('flutter', ['analyze'], directory: app);
      await run('flutter', ['test'], directory: app);
      await run('flutter', ['build', 'web'], directory: app);
    },
    testOn: 'linux',
    timeout: const Timeout(Duration(minutes: 12)),
  );
}
