import 'dart:convert';
import 'dart:io';

import 'package:nimvello_cli/nimvello_cli.dart';
import 'package:test/test.dart';
import 'package:yaml/yaml.dart';

/// Flags for `nimvello new` that need no Flutter and no network.
const _appFilesOnly = ['--no-platforms', '--no-pub-get'];

/// The least that `make:module` accepts as an app.
const _appPubspec = 'name: sample\ndependencies:\n  nimvello: any\n';

void main() {
  group('the CLI tells the truth:', () {
    late Directory app;
    Future<ProcessResult> run(List<String> args) => Process.run(
      Platform.resolvedExecutable,
      ['${Directory.current.path}/bin/nimvello_cli.dart', ...args],
      workingDirectory: app.path,
    );
    File file(String path, [String? content]) {
      final file = File('${app.path}/$path');
      if (content != null) {
        file
          ..createSync(recursive: true)
          ..writeAsStringSync(content);
      }
      return file;
    }

    // Latin-1 keeps every byte, so it also reads a file that is not UTF-8.
    Map<String, String> snapshot() => {
      for (final entry in app.listSync(recursive: true).whereType<File>())
        entry.path: entry.readAsStringSync(encoding: latin1),
    };
    // `{"a":"é"}` saved as Latin-1.
    final notUtf8 = latin1.encode('{"a":"\u00e9"}');

    setUp(() => app = Directory.systemTemp.createTempSync('nimvello_truth_'));
    tearDown(() => app.deleteSync(recursive: true));

    test('make:module refuses outside an app', () async {
      for (final pubspec in [null, 'name: other\n']) {
        if (pubspec != null) file('pubspec.yaml', pubspec);
        final before = snapshot();
        final result = await run(['make:module', 'posts', '--crud']);
        expect(result.exitCode, 64);
        expect(result.stderr, contains('inside a Nimvello app'));
        expect(snapshot(), before);
      }
    });

    test(
      'install nimvello_offline wires a database declared with --no-wire',
      () async {
        expect((await run(['new', 'late', ..._appFilesOnly])).exitCode, 0);
        final root = app;
        app = Directory('${root.path}/late');
        addTearDown(() => app = root);
        final install = ['install', 'nimvello_offline', '--no-pub-get'];
        expect((await run([...install, '--no-wire'])).exitCode, 0);
        expect((await run(install)).exitCode, 0);

        final main = file('lib/main.dart').readAsStringSync();
        expect(main, contains('NimvelloDbPlugin'));
        expect(main, contains('NimvelloOfflinePlugin'));
      },
    );

    test('generated pages navigate and confirm through Nimvello', () async {
      expect((await run(['new', 'demo', ..._appFilesOnly])).exitCode, 0);
      final root = app;
      app = Directory('${root.path}/demo');
      addTearDown(() => app = root);
      for (final args in [
        ['posts', '--crud'],
        ['articles', '--crud', '--full'],
        ['notes', '--offline'],
        ['labels', '--form'],
        ['tags', '--full', '--form'],
        ['authors', '--crud', '--full', '--form'],
      ]) {
        final result = await run(['make:module', ...args]);
        expect(result.exitCode, 0, reason: '${result.stderr}');
        expect('${result.stdout}', isNot(contains('Navigator')));
      }
      final router = file('lib/app/routes/app_router.dart').readAsStringSync();
      for (final route in [
        "(['', 'labels', 'create'], _)",
        "(['', 'tags', 'form'], _)",
        "(['', 'authors', 'form'], _)",
      ]) {
        expect(route.allMatches(router), hasLength(1));
      }
      // The hint for an index of the app's own.
      final index = file('lib/app/modules/labels/pages/labels_index_page.dart')
        ..writeAsStringSync('// Mine\n');
      final again = await run(['make:module', 'labels', '--form']);
      expect(again.stdout, contains("Nimvello.nav.to<void>('/labels/create')"));
      expect(again.stdout, isNot(contains('Navigator')));
      expect(again.stdout, contains('/labels/create is already registered'));
      index.deleteSync();

      // Its CRUD scaffold takes over the create route.
      final upgraded = await run(['make:module', 'labels', '--crud']);
      expect(upgraded.stdout, contains('Registered /labels in'));
      expect(
        "(['', 'labels', 'create'], _)".allMatches(
          file('lib/app/routes/app_router.dart').readAsStringSync(),
        ),
        hasLength(1),
      );
      final direct = RegExp(
        r'\bNavigator\b|\bshow\w*(Dialog|SnackBar)\b|'
        r'\bGet\.(to|off|back|dialog|snackbar)',
      );
      expect([
        for (final source in Directory(
          '${app.path}/lib',
        ).listSync(recursive: true))
          if (source is File && direct.hasMatch(source.readAsStringSync()))
            source.path,
      ], isEmpty);
    });

    test('a rerun that keeps a module leaves lang/ alone', () async {
      file('pubspec.yaml', 'name: app\ndependencies:\n  nimvello: any\n');
      final lang = file('lang/en.json', '{}');
      final make = ['make:module', 'posts', '--crud'];
      expect((await run(make)).exitCode, 0);
      const own = '{"posts":{"title":"Mine"}}';
      lang.writeAsStringSync(own);
      expect((await run(make)).exitCode, 0);
      expect(lang.readAsStringSync(), own);
    });

    test('install reports wiring only when it wired', () async {
      for (final (main, wired) in [
        (null, false),
        ('void main() {}\n', false),
        ('void main() { Nimvello.boot(plugins: const []); }\n', false),
        ('void main() { Nimvello.boot(); }\n', true),
      ]) {
        file('pubspec.yaml', _appPubspec);
        if (main != null) file('lib/main.dart', main);
        final result = await run(['install', 'nimvello_db', '--no-pub-get']);
        expect(result.exitCode, 0, reason: '${result.stderr}');
        expect(
          '${result.stdout}'.contains(RegExp(r'\b[Ww]ired\b')),
          wired,
          reason: '$main',
        );
      }
    });

    test('make:module --form keeps a module without results', () async {
      file('pubspec.yaml', _appPubspec);
      file(
        'lib/app/modules/posts/posts_controller.dart',
        'Future<PostsModel?> show(int id) {}\n',
      );
      final before = snapshot();
      final result = await run(['make:module', 'posts', '--form']);
      expect(result.stdout, contains('Kept existing module posts'));
      expect(snapshot(), before);

      file(
        'lib/app/modules/posts/posts_controller.dart',
        'Future<Result<PostsModel>> show(int id) {}\n'
            'Future<Result<PostsModel>> create(Map data) {}\n'
            'Future<Result<PostsModel>> updateRecord(int id, Map data) {}\n',
      );
      expect((await run(['make:module', 'posts', '--form'])).exitCode, 0);
      expect(
        file('lib/app/modules/posts/pages/posts_form_page.dart').existsSync(),
        isTrue,
      );
    });

    test('make:module --crud keeping a module leaves lang/ alone', () async {
      file('pubspec.yaml', _appPubspec);
      file('lang/en.json', '{}\n');
      file(
        'lib/app/modules/posts/posts_controller.dart',
        "// mine: 'key'.trans()\n",
      );
      final before = snapshot();
      final result = await run(['make:module', 'posts', '--crud']);
      expect(result.stdout, contains('Kept existing module posts'));
      expect(snapshot(), before);
    });

    test('a malformed language file changes nothing', () async {
      file('pubspec.yaml', _appPubspec);
      file('lib/main.dart', 'void main() { Nimvello.boot(); }\n');
      file('lang/en.json', '{}\n');
      file('lang/aa.json', '{}\n');
      for (final broken in [utf8.encode('{oops'), utf8.encode('[]'), notUtf8]) {
        file('lang/bn.json', '').writeAsBytesSync(broken);
        final before = snapshot();
        for (final args in [
          ['make:module', 'posts', '--crud'],
          ['make:module', 'notes', '--offline'],
          ['make:auth'],
          ['make:lang', 'bn'],
        ]) {
          final result = await run(args);
          expect(result.exitCode, 64, reason: '$args ${result.stdout}');
          expect(result.stderr, contains('bn.json is not a JSON object'));
          expect(snapshot(), before, reason: '$args');
        }
      }
      file('lang/bn.json').deleteSync();
      for (final broken in [utf8.encode('{oops'), notUtf8]) {
        file('lang/en.json', '').writeAsBytesSync(broken);
        final before = snapshot();
        final result = await run(['make:lang', 'bn']);
        expect(result.exitCode, 64);
        expect(result.stderr, contains('en.json is not a JSON object'));
        expect(snapshot(), before);
      }
    });

    test('a module with plain texts does not need lang/ to be UTF-8', () async {
      file('pubspec.yaml', _appPubspec);
      file(
        'lib/app/routes/app_router.dart',
        'static Map<String, ShellDestination> get _destinations => {\n',
      );
      expect((await run(['make:module', 'posts', '--crud'])).exitCode, 0);
      file('lang/en.json', '').writeAsBytesSync(notUtf8);

      final result = await run(['make:module', 'posts', '--crud']);

      expect(result.exitCode, 0, reason: '${result.stderr}');
      expect(file('lang/en.json').readAsBytesSync(), notUtf8);
    });

    test('make:agents --dry-run writes nothing', () async {
      var result = await run(['make:agents', '--dry-run']);
      expect(result.exitCode, 0, reason: '${result.stderr}');
      expect(result.stdout, contains('Would create AGENTS.md'));
      expect(snapshot(), isEmpty);

      file('AGENTS.md', '# Mine\n');
      result = await run(['make:agents', '--dry-run']);
      expect(result.stdout, contains('Would update'));
      expect(file('AGENTS.md').readAsStringSync(), '# Mine\n');

      expect((await run(['make:agents', '--nope'])).exitCode, 64);
      expect(file('AGENTS.md').readAsStringSync(), '# Mine\n');
    });
  });

  test('new does not overwrite another project without --force', () async {
    final temp = Directory.systemTemp.createTempSync('nimvello_existing_');
    addTearDown(() => temp.deleteSync(recursive: true));
    final cli = '${Directory.current.path}/bin/nimvello_cli.dart';
    Future<ProcessResult> run(List<String> args) => Process.run(
      Platform.resolvedExecutable,
      [cli, ...args, ..._appFilesOnly],
      workingDirectory: temp.path,
    );
    final app = Directory('${temp.path}/app/lib')..createSync(recursive: true);
    final pubspec = File('${temp.path}/app/pubspec.yaml')
      ..writeAsStringSync('name: mine\n');
    final main = File('${app.path}/main.dart')..writeAsStringSync('// mine\n');
    final agents = File('${temp.path}/app/AGENTS.md')
      ..writeAsStringSync('# My rules\n');

    final refused = await run(['new', 'app']);
    expect(refused.exitCode, 64);
    expect(refused.stderr, contains('--force'));
    expect(pubspec.readAsStringSync(), 'name: mine\n');
    expect(main.readAsStringSync(), '// mine\n');
    expect(agents.readAsStringSync(), '# My rules\n');

    final forced = await run(['new', 'app', '--force']);
    expect(forced.exitCode, 0, reason: forced.stderr.toString());
    expect(pubspec.readAsStringSync(), startsWith('name: app\n'));
    expect(agents.readAsStringSync(), startsWith('# My rules\n'));
    expect(agents.readAsStringSync(), contains('nimvello'));

    for (final name in ['material', 'flutter', 'nimvello', 'get', 'class']) {
      final reserved = await run(['new', name]);
      expect(reserved.exitCode, 64, reason: name);
      expect(reserved.stderr, contains('cannot be the name'));
      expect(Directory('${temp.path}/$name').existsSync(), isFalse);
    }
  }, timeout: const Timeout(Duration(minutes: 3)));

  test('new defines the launch color next to colors the app has', () async {
    final temp = Directory.systemTemp.createTempSync('nimvello_colors_');
    addTearDown(() => temp.deleteSync(recursive: true));
    final bin = Directory('${temp.path}/bin')..createSync();
    final flutter = File('${bin.path}/flutter')
      ..writeAsStringSync('#!/bin/sh\n');
    await Process.run('chmod', ['+x', flutter.path]);
    const mine = '<resources><color name="mine">#000000</color></resources>\n';
    const ours =
        '<resources><color name="nimvello_launch_background">#000000</color>'
        '</resources>\n';
    const res = 'android/app/src/main/res';
    File existing(String app, String xml) =>
        File('${temp.path}/$app/$res/values/colors.xml')
          ..createSync(recursive: true)
          ..writeAsStringSync(xml);
    List<String> definitions(String app, String folder) => [
      for (final file in Directory(
        '${temp.path}/$app/$res/$folder',
      ).listSync().whereType<File>())
        if (file.readAsStringSync().contains(
          '<color name="nimvello_launch_background">',
        ))
          file.uri.pathSegments.last,
    ];

    for (final (app, xml) in [('plain', mine), ('painted', ours)]) {
      final colors = existing(app, xml);
      final result = await Process.run(
        Platform.resolvedExecutable,
        ['${Directory.current.path}/bin/nimvello_cli.dart', 'new', app],
        workingDirectory: temp.path,
        environment: {'PATH': '${bin.path}:${Platform.environment['PATH']}'},
      );
      expect(result.exitCode, 0, reason: result.stderr.toString());
      expect(colors.readAsStringSync(), xml);
    }

    expect(definitions('plain', 'values'), ['nimvello_colors.xml']);
    expect(definitions('plain', 'values-night'), ['nimvello_colors.xml']);
    // A second definition would not build.
    expect(definitions('painted', 'values'), ['colors.xml']);
  }, timeout: const Timeout(Duration(minutes: 3)));

  test('new forwards platforms to flutter in the app directory', () async {
    final temp = Directory.systemTemp.createTempSync('nimvello_platforms_');
    addTearDown(() => temp.deleteSync(recursive: true));
    final bin = Directory('${temp.path}/bin')..createSync();
    final flutter = File('${bin.path}/flutter')
      ..writeAsStringSync('#!/bin/sh\necho "\$@" >> flutter_args\n');
    await Process.run('chmod', ['+x', flutter.path]);
    final result = await Process.run(
      Platform.resolvedExecutable,
      [
        '${Directory.current.path}/bin/nimvello_cli.dart',
        'new',
        'app',
        '--platforms=android,windows',
      ],
      workingDirectory: temp.path,
      environment: {'PATH': '${bin.path}:${Platform.environment['PATH']}'},
    );
    expect(result.exitCode, 0, reason: result.stderr.toString());
    expect(File('${temp.path}/app/flutter_args').readAsLinesSync(), [
      'create --no-pub --project-name=app --platforms=android,windows .',
      'pub get',
    ]);
    expect(result.stdout, endsWith('Next:\n  cd app\n  flutter run\n'));

    final byDefault = await Process.run(
      Platform.resolvedExecutable,
      ['${Directory.current.path}/bin/nimvello_cli.dart', 'new', 'phone'],
      workingDirectory: temp.path,
      environment: {'PATH': '${bin.path}:${Platform.environment['PATH']}'},
    );
    expect(byDefault.exitCode, 0, reason: byDefault.stderr.toString());
    expect(
      File('${temp.path}/phone/flutter_args').readAsLinesSync().first,
      contains('--platforms=android,ios,web'),
    );
  }, testOn: '!windows');

  test('new lets a macOS app reach the network', () async {
    final temp = Directory.systemTemp.createTempSync('nimvello_macos_');
    addTearDown(() => temp.deleteSync(recursive: true));
    final bin = Directory('${temp.path}/bin')..createSync();
    final flutter = File('${bin.path}/flutter')
      ..writeAsStringSync(
        '#!/bin/sh\n'
        'mkdir -p macos/Runner\n'
        'for build in DebugProfile Release; do\n'
        '  [ "\$1" = create ] && printf "<plist>\\n<dict>\\n</dict>\\n</plist>\\n"'
        ' > macos/Runner/\$build.entitlements\n'
        'done\n'
        'exit 0\n',
      );
    await Process.run('chmod', ['+x', flutter.path]);
    final result = await Process.run(
      Platform.resolvedExecutable,
      [
        '${Directory.current.path}/bin/nimvello_cli.dart',
        'new',
        'app',
        '--platforms=windows,macos,linux',
      ],
      workingDirectory: temp.path,
      environment: {'PATH': '${bin.path}:${Platform.environment['PATH']}'},
    );
    expect(result.exitCode, 0, reason: result.stderr.toString());
    expect(result.stdout, contains('nimvello docs desktop'));
    for (final build in ['DebugProfile', 'Release']) {
      final entitlements = File(
        '${temp.path}/app/macos/Runner/$build.entitlements',
      ).readAsStringSync();
      expect(
        entitlements,
        '<plist>\n<dict>\n'
        '\t<key>com.apple.security.network.client</key>\n\t<true/>\n'
        '</dict>\n</plist>\n',
      );
      expect(addNetworkEntitlement(entitlements), entitlements);
    }
  }, testOn: '!windows');

  test('new says what is left when Flutter is missing or fails', () async {
    final temp = Directory.systemTemp.createTempSync('nimvello_no_flutter_');
    addTearDown(() => temp.deleteSync(recursive: true));
    final bin = Directory('${temp.path}/bin')..createSync();
    Future<ProcessResult> create(String name, List<String> flags) =>
        Process.run(
          Platform.resolvedExecutable,
          [
            '${Directory.current.path}/bin/nimvello_cli.dart',
            'new',
            name,
            ...flags,
          ],
          workingDirectory: temp.path,
          environment: {'PATH': bin.path},
        );

    final missing = await create('missing', []);
    expect(missing.exitCode, 64);
    expect(missing.stderr, contains('Flutter was not found on PATH'));
    expect(File('${temp.path}/missing/pubspec.yaml').existsSync(), isFalse);

    final both = await create('both', ['--platforms=web', '--no-platforms']);
    expect(both.exitCode, 64);

    final skeleton = await create('skeleton', _appFilesOnly);
    expect(skeleton.exitCode, 0, reason: skeleton.stderr.toString());
    expect(skeleton.stdout, contains('flutter create --platforms=<list> .'));
    expect(skeleton.stdout, contains('flutter pub get'));

    final flutter = File('${bin.path}/flutter')
      ..writeAsStringSync('#!/bin/sh\necho "no network"\nexit 69\n');
    await Process.run('chmod', ['+x', flutter.path]);
    final offline = await create('offline', ['--no-platforms']);
    expect(offline.exitCode, 1);
    expect(offline.stderr, contains('no network'));
    expect(File('${temp.path}/offline/pubspec.yaml').existsSync(), isTrue);
  }, testOn: '!windows');

  test('standalone CLI generates hosted dependencies', () async {
    final temp = Directory.systemTemp.createTempSync('nimvello_hosted_cli_');
    addTearDown(() => temp.deleteSync(recursive: true));
    final cli = Directory('${temp.path}/nimvello_cli/bin')
      ..createSync(recursive: true);
    for (final file in [
      'nimvello_cli.dart',
      'auth_starter.dart',
      'module_fields.dart',
      'offline_module.dart',
      'users_starter.dart',
    ]) {
      File('bin/$file').copySync('${cli.path}/$file');
    }
    final result = await Process.run(Platform.resolvedExecutable, [
      '--packages=${File('.dart_tool/package_config.json').absolute.path}',
      '${cli.path}/nimvello_cli.dart',
      'new',
      'app',
      ..._appFilesOnly,
    ], workingDirectory: temp.path);
    expect(result.exitCode, 0, reason: result.stderr.toString());

    final manifest = loadYaml(
      File('${temp.path}/app/pubspec.yaml').readAsStringSync(),
    );
    expect(manifest['dependencies']['nimvello'], '^$nimvelloCliVersion');
    expect(manifest['dependencies']['nimvello_flutter_ui'], isA<String>());
    expect(
      manifest['dev_dependencies']['nimvello_cli'],
      '^$nimvelloCliVersion',
    );
  });

  test('new can start with a registered sample users list', () async {
    final temp = Directory.systemTemp.createTempSync('nimvello_users_');
    addTearDown(() => temp.deleteSync(recursive: true));
    final cli = '${Directory.current.path}/bin/nimvello_cli.dart';
    for (final withUsers in [false, true]) {
      final name = withUsers ? 'sample_app' : 'plain_app';
      final result = await Process.run(Platform.resolvedExecutable, [
        cli,
        'new',
        name,
        ..._appFilesOnly,
        if (withUsers) '--with-users',
      ], workingDirectory: temp.path);
      expect(result.exitCode, 0, reason: result.stderr.toString());
      File appFile(String path) => File('${temp.path}/$name/$path');
      final main = appFile('lib/main.dart').readAsStringSync();
      final router = appFile('lib/app/routes/app_router.dart')
          .readAsStringSync();
      final module = appFile('lib/app/modules/users/users_module.dart');
      final map = appFile('.ai/module-map.json').readAsStringSync();
      expect(
        main,
        contains(withUsers ? 'AppRoutes.users' : 'AppRoutes.dashboard'),
      );
      expect(router.contains('create: UsersModule.controller'), withUsers);
      expect(module.existsSync(), withUsers);
      final modules =
          (jsonDecode(map) as Map<String, dynamic>)['modules'] as List;
      expect(modules.any((entry) => entry['route'] == '/users'), withUsers);
      if (withUsers) {
        expect(module.readAsStringSync(), contains("User('Ada Lovelace')"));
      }
    }
  });

  test('help, generators and source-aware installs', () async {
    final app = Directory.systemTemp.createTempSync('nimvello_issue_83_');
    addTearDown(() => app.deleteSync(recursive: true));
    final cli = '${Directory.current.path}/bin/nimvello_cli.dart';
    Future<ProcessResult> run(List<String> args) => Process.run(
      Platform.resolvedExecutable,
      [cli, ...args],
      workingDirectory: app.path,
    );

    for (final args in [
      <String>['--help'],
      ['-h'],
      ['list'],
      ['new', '--help'],
      ['new', '-h'],
    ]) {
      final result = await run(args);
      expect(result.exitCode, 0, reason: result.stderr.toString());
      expect(result.stdout.toString(), contains('nimvello new'));
    }
    expect(Directory('${app.path}/--help').existsSync(), isFalse);

    final migrationPubspec = File('${app.path}/pubspec.yaml');
    migrationPubspec.writeAsStringSync(
      'name: demo\ndependencies:\n  nimvello: ^0.1.0\n',
    );
    final missingDb = await run(['make:migration', 'create_users']);
    expect(missingDb.exitCode, 64);
    expect(
      missingDb.stderr.toString(),
      contains('nimvello install nimvello_db'),
    );

    migrationPubspec.writeAsStringSync(
      'name: demo\ndependencies:\n  nimvello: ^0.1.0\n  nimvello_db: ^0.1.0\n',
    );
    for (final command in ['make:migration', 'make:repository']) {
      expect((await run([command, 'create_users'])).exitCode, 0);
    }
    migrationPubspec.deleteSync();
    expect(
      File('${app.path}/lib/database/migrations/create_users_migration.dart')
          .readAsStringSync(),
      contains('extends DbMigration'),
    );
    expect(
      File('${app.path}/lib/app/data/create_users_repository.dart')
          .existsSync(),
      isTrue,
    );
    expect((await run(['make:repository', 'create_users'])).exitCode, 64);

    final pubspec = File('${app.path}/pubspec.yaml');
    for (final source in [
      'path: ../packages/nimvello',
      'git:\n      url: https://example.com/repo.git\n      ref: main\n      path: packages/nimvello',
      '^0.1.0',
    ]) {
      pubspec.writeAsStringSync(
        'name: demo\ndependencies:\n  nimvello: ${source.startsWith('^') ? source : '\n    $source'}\n',
      );
      final result = await run([
        'install',
        'nimvello_offline',
        '--no-wire',
        '--no-pub-get',
      ]);
      expect(result.exitCode, 0, reason: result.stderr.toString());
      final content = pubspec.readAsStringSync();
      expect(
        content,
        contains(
          source.startsWith('path')
              ? '../packages/nimvello_offline'
              : source.startsWith('git')
              ? 'packages/nimvello_offline'
              : 'nimvello_offline: ^0.1.0',
        ),
      );
      if (source.startsWith('git')) {
        expect(loadYaml(content)['dependencies']['nimvello_offline'], {
          'git': {
            'url': 'https://example.com/repo.git',
            'ref': 'main',
            'path': 'packages/nimvello_offline',
          },
        });
        // Only a package that others depend on needs an override: nimvello_db,
        // which came with nimvello_offline.
        expect(loadYaml(content)['dependency_overrides'].keys, ['nimvello_db']);
        for (var i = 0; i < 2; i++) {
          final db = await run([
            'install',
            'nimvello_db',
            '--no-wire',
            '--no-pub-get',
          ]);
          expect(db.exitCode, 0, reason: db.stderr.toString());
        }
        final yaml = loadYaml(pubspec.readAsStringSync()) as Map;
        expect(yaml['dependency_overrides'], {
          'nimvello_db': yaml['dependencies']['nimvello_db'],
        });
      }
    }

    final created = await run(['new', 'sample', ..._appFilesOnly]);
    expect(created.exitCode, 0, reason: created.stderr.toString());
    final main = File('${app.path}/sample/lib/main.dart').readAsStringSync();
    expect(main, contains('feedback: const MaterialFeedbackPresenter()'));
    expect(main, contains('navigatorKey: Get.key'));
    expect(
      File('${app.path}/sample/test/widget_test.dart').readAsStringSync(),
      contains("Nimvello.testBoot(locales: ['en'])"),
    );
    final authController = File(
      '${app.path}/sample/lib/app/modules/auth/controllers/login_controller.dart',
    );
    expect(authController.existsSync(), isFalse);
    final auth = await Process.run(Platform.resolvedExecutable, [
      cli,
      'make:auth',
      '--sanctum',
    ], workingDirectory: '${app.path}/sample');
    expect(auth.exitCode, 0, reason: auth.stderr.toString());
    final login = authController.readAsStringSync();
    expect(login, contains("'email': emailController.text.trim()"));
    expect(login, isNot(contains('showLoader')));
    expect(login, isNot(contains("text: 'password'")));

    String read(String path) =>
        File('${app.path}/sample/$path').readAsStringSync();
    expect(auth.stdout, contains('Registered /login'));
    expect(
      read('lib/app/routes/app_routes.dart'),
      contains("static const login = '/login';"),
    );
    final router = read('lib/app/routes/app_router.dart');
    expect(router, contains(loginRouteImports));
    expect(router, contains(loginRouteCases('dashboard')));
    expect(
      read('lib/app/modules/dashboard/pages/dashboard_page.dart'),
      contains('actions: const [LogoutButton()]'),
    );
    expect(read('test/widget_test.dart'), contains('Nimvello.actingAs('));
    expect(read('.ai/module-map.json'), contains('"/login"'));

    // A second run keeps what the app changed since.
    authController.writeAsStringSync('// ours\n$login');
    final again = await Process.run(Platform.resolvedExecutable, [
      cli,
      'make:auth',
    ], workingDirectory: '${app.path}/sample');
    expect(again.exitCode, 0, reason: again.stderr.toString());
    expect(again.stdout, contains('already opens the login page'));
    expect(authController.readAsStringSync(), startsWith('// ours'));
    expect(read('lib/app/routes/app_router.dart'), router);
    final unknown = await run(['make:auth', '--oauth']);
    expect(unknown.exitCode, 64);
    final overwrite = await run(['new', 'sample', ..._appFilesOnly]);
    expect(overwrite.exitCode, 64);
    expect(read('lib/app/routes/app_router.dart'), router);

    // An auth module that the app wrote itself does not fit the route.
    final own = await run(['new', 'own', ..._appFilesOnly]);
    expect(own.exitCode, 0, reason: own.stderr.toString());
    File('${app.path}/own/lib/app/modules/auth/auth_module.dart')
      ..createSync(recursive: true)
      ..writeAsStringSync('class AuthModule {}\n');
    final ownRouter = File('${app.path}/own/lib/app/routes/app_router.dart');
    final before = ownRouter.readAsStringSync();
    final manual = await Process.run(Platform.resolvedExecutable, [
      cli,
      'make:auth',
    ], workingDirectory: '${app.path}/own');
    expect(manual.exitCode, 0, reason: manual.stderr.toString());
    expect(manual.stdout, contains('finish these steps yourself'));
    expect(ownRouter.readAsStringSync(), before);

    // A logout button that needs arguments stays out of the app bars.
    final ownAuth = '${app.path}/own/lib/app/modules/auth';
    File('$ownAuth/auth_module.dart').deleteSync();
    File('$ownAuth/widgets/logout_button.dart').writeAsStringSync(
      'class LogoutButton { const LogoutButton({required this.label}); }\n',
    );
    final kept = await Process.run(Platform.resolvedExecutable, [
      cli,
      'make:auth',
    ], workingDirectory: '${app.path}/own');
    expect(kept.exitCode, 0, reason: kept.stderr.toString());
    expect(kept.stdout, contains('Registered /login'));
    expect(kept.stdout, contains('Put LogoutButton() in an app bar.'));
    expect(
      File(
        '${app.path}/own/lib/app/modules/dashboard/pages/dashboard_page.dart',
      ).readAsStringSync(),
      isNot(contains('LogoutButton')),
    );
  }, timeout: const Timeout(Duration(minutes: 2)));

  test('generated app runs with CRUD routes, route-owned controllers and Material feedback', () async {
    try {
      await Process.run('flutter', [
        '--version',
      ], runInShell: Platform.isWindows);
    } on ProcessException {
      markTestSkipped('Flutter is required to run the generated widget tests.');
      return;
    }
    final temp = Directory.systemTemp.createTempSync('nimvello_scaffold_');
    addTearDown(() => temp.deleteSync(recursive: true));
    final generated = await Process.run(Platform.resolvedExecutable, [
      '${Directory.current.path}/bin/nimvello_cli.dart',
      'new',
      'sample',
      '--with-users',
      ..._appFilesOnly,
    ], workingDirectory: temp.path);
    expect(generated.exitCode, 0, reason: generated.stderr.toString());

    final app = '${temp.path}/sample';
    Future<ProcessResult> flutter(List<String> args) => Process.run(
      'flutter',
      args,
      workingDirectory: app,
      runInShell: Platform.isWindows,
    );
    final resolved = await flutter(['pub', 'get']);
    expect(
      resolved.exitCode,
      0,
      reason: '${resolved.stdout}\n${resolved.stderr}',
    );
    Future<ProcessResult> makeModule(String name, List<String> flags) =>
        Process.run(Platform.resolvedExecutable, [
          'run',
          'nimvello_cli',
          'make:module',
          name,
          ...flags,
        ], workingDirectory: app);
    final crud = await makeModule('posts', ['--crud']);
    expect(crud.exitCode, 0, reason: crud.stderr.toString());
    expect(crud.stdout, contains('Registered /posts'));
    // A second language, with one text translated.
    final lang = await Process.run(Platform.resolvedExecutable, [
      'run',
      'nimvello_cli',
      'make:lang',
      'bn',
    ], workingDirectory: app);
    expect(lang.exitCode, 0, reason: lang.stderr.toString());
    final bangla = File('$app/lang/bn.json');
    bangla.writeAsStringSync(
      bangla.readAsStringSync().replaceFirst('API base URL', 'এপিআই ঠিকানা'),
    );
    final form = await makeModule('labels', ['--form']);
    expect(form.exitCode, 0, reason: form.stderr.toString());
    expect(form.stdout, contains('Registered /labels/create'));
    final full = await makeModule('articles', ['--crud', '--full']);
    expect(full.exitCode, 0, reason: full.stderr.toString());
    expect(full.stdout, contains('Registered /articles'));
    final upgraded = await makeModule('articles', ['--crud', '--form']);
    expect(upgraded.exitCode, 0, reason: upgraded.stderr.toString());
    final fullForm = await makeModule('tags', ['--form', '--full']);
    expect(fullForm.exitCode, 0, reason: fullForm.stderr.toString());
    for (final args in [
      ['make:notifications'],
      ['install:push', '--local'],
    ]) {
      final made = await Process.run(Platform.resolvedExecutable, [
        'run',
        'nimvello_cli',
        ...args,
      ], workingDirectory: app);
      expect(made.exitCode, 0, reason: made.stderr.toString());
    }
    File('test/fixtures/scaffold_notifications_checks.dart.txt')
        .copySync('$app/test/scaffold_notifications_checks_test.dart');
    File('test/fixtures/scaffold_widget_checks.dart.txt')
        .copySync('$app/test/scaffold_widget_checks_test.dart');
    final result = await flutter(['test', '--no-pub']);
    expect(result.exitCode, 0, reason: '${result.stdout}\n${result.stderr}');
    final analyze = await flutter(['analyze', '--no-pub']);
    expect(analyze.exitCode, 0, reason: '${analyze.stdout}\n${analyze.stderr}');

    // The same app with login: every route now needs a session.
    final auth = await Process.run(Platform.resolvedExecutable, [
      'run',
      'nimvello_cli',
      'make:auth',
    ], workingDirectory: app);
    expect(auth.exitCode, 0, reason: auth.stderr.toString());
    expect(auth.stdout, contains('Added a logout button to Users.'));
    File('$app/test/scaffold_widget_checks_test.dart').deleteSync();
    File('test/fixtures/scaffold_login_checks.dart.txt')
        .copySync('$app/test/scaffold_login_checks_test.dart');
    final login = await flutter(['test', '--no-pub']);
    expect(login.exitCode, 0, reason: '${login.stdout}\n${login.stderr}');
    final analyzeLogin = await flutter(['analyze', '--no-pub']);
    expect(
      analyzeLogin.exitCode,
      0,
      reason: '${analyzeLogin.stdout}\n${analyzeLogin.stderr}',
    );
  }, timeout: const Timeout(Duration(minutes: 8)));

  test('generated texts go into every language file', () async {
    final temp = Directory.systemTemp.createTempSync('nimvello_texts_');
    addTearDown(() => temp.deleteSync(recursive: true));
    final cli = '${Directory.current.path}/bin/nimvello_cli.dart';
    final app = '${temp.path}/app';
    Future<String> run(List<String> args) async {
      final result = await Process.run(Platform.resolvedExecutable, [
        cli,
        ...args,
      ], workingDirectory: Directory(app).existsSync() ? app : temp.path);
      expect(result.exitCode, 0, reason: '${result.stderr}');
      return '${result.stdout}';
    }

    String read(String path) => File('$app/$path').readAsStringSync();
    Map<String, dynamic> lang(String locale) =>
        jsonDecode(read('lang/$locale.json')) as Map<String, dynamic>;

    await run(['new', 'app', ..._appFilesOnly]);
    await run(['make:lang', 'bn']);
    // The app has a text of its own already.
    File('$app/lang/bn.json').writeAsStringSync(
      jsonEncode({
        ...lang('bn'),
        'posts': {'title': 'লেখা'},
      }),
    );
    await run(['make:auth']);
    await run(['make:module', 'posts', '--crud']);
    await run(['make:module', 'articles', '--crud', '--full']);

    expect(lang('en')['posts'], containsPair('title', 'Posts'));
    expect(lang('en')['posts'], containsPair('created', 'Posts created'));
    expect(lang('en')['auth'], containsPair('login', 'Login'));
    expect(lang('en')['articles'], containsPair('create', 'Create Articles'));
    expect(lang('bn')['posts'], {
      ...lang('en')['posts'] as Map<String, dynamic>,
      'title': 'লেখা',
    });

    // No English is left on a page.
    final words = RegExp(r"'[A-Z][a-z][^'/]*'");
    for (final file in Directory('$app/lib/app').listSync(recursive: true)) {
      if (file is! File) continue;
      final texts = words
          .allMatches(file.readAsStringSync())
          .map((match) => match.group(0))
          .where((text) => text != "'App'");
      expect(texts, isEmpty, reason: file.path);
    }
    expect(
      read('lib/app/modules/auth/widgets/logout_button.dart'),
      contains('return IconButton('),
    );
    expect(
      read('lib/app/routes/app_router.dart'),
      contains("label: 'posts.title'.trans()"),
    );

    // A second run finds the same files, also the texts.
    final texts = read('lang/bn.json');
    expect(
      await run(['make:module', 'posts', '--crud']),
      isNot(contains('Kept existing')),
    );
    expect(read('lang/bn.json'), texts);

    // A module from before stays in English.
    File('$app/lib/app/modules/old/old_controller.dart')
      ..createSync(recursive: true)
      ..writeAsStringSync('// Mine\n');
    await run(['make:module', 'old']);
    expect(
      read('lib/app/modules/old/pages/old_index_page.dart'),
      contains("const Text('Old')"),
    );
  });

  test('make:module writes the fields it is given', () async {
    final temp = Directory.systemTemp.createTempSync('nimvello_fields_');
    addTearDown(() => temp.deleteSync(recursive: true));
    final cli = '${Directory.current.path}/bin/nimvello_cli.dart';
    final app = '${temp.path}/app';
    Future<ProcessResult> run(List<String> args) => Process.run(
      Platform.resolvedExecutable,
      [cli, ...args],
      workingDirectory: Directory(app).existsSync() ? app : temp.path,
    );
    String read(String path) => File('$app/$path').readAsStringSync();

    await run(['new', 'app', ..._appFilesOnly]);
    final created = await run([
      ...['make:module', 'posts', '--crud', 'title', 'price:number'],
      ...['stock:integer', 'published_on:date', 'featured:bool'],
      'note:text:nullable',
    ]);
    expect(created.exitCode, 0, reason: '${created.stderr}');

    const posts = 'lib/app/modules/posts';
    final model = read('$posts/posts_model.dart');
    expect(model, isNot(contains('name')));
    for (final line in [
      'final String title;',
      'final num price;',
      'final int stock;',
      'final DateTime? publishedOn;',
      'final bool featured;',
      'final String? note;',
      'required this.featured,',
      '    this.note,',
      "'published_on': publishedOn?.toIso8601String()",
    ]) {
      expect(model, contains(line));
    }
    final form = read('$posts/pages/posts_form_page.dart');
    expect(form, contains("controller.rules('title', 'required|max:255')"));
    expect(form, contains("controller.rules('price', 'required|numeric')"));
    expect(form, contains("controller.rules('note', 'max:255')"));
    expect(form, contains('show DateFormField, SwitchFormField;'));
    final index = read('$posts/pages/posts_index_page.dart');
    expect(index, contains('rowLabel: (item) => item.title,'));
    expect(index, contains("id: 'published_on'"));
    expect(index, isNot(contains("id: 'featured'")));
    final show = read('$posts/pages/posts_show_page.dart');
    expect(show, isNot(contains('JsonEncoder')));
    expect(show, contains("ListTile(title: Text('posts.note'.trans())"));
    final texts = (jsonDecode(read('lang/en.json')) as Map)['posts'] as Map;
    expect(texts, containsPair('title', 'Posts'));
    expect(texts, containsPair('title_field', 'Title'));
    expect(texts, containsPair('published_on', 'Published on'));

    for (final (args, message) in [
      (['tags', 'color:rgb', '--crud'], 'text, number, integer, date, bool'),
      (['tags', 'createdOn:date', '--crud'], 'in snake_case'),
      (['tags', 'class', '--crud'], "can't be called class"),
      (['tags', 'name', 'name', '--crud'], 'there twice'),
      (['tags', 'done:bool:nullable', '--crud'], 'false when empty'),
      (['tags', 'name'], 'Fields need --crud or --offline'),
      (['tags', 'name', '--crud', '--full'], 'without --full'),
      (['posts', 'size:number', '--crud'], 'already exists'),
    ]) {
      final failed = await run(['make:module', ...args]);
      expect(failed.exitCode, 64, reason: '$args');
      expect(failed.stderr, contains(message));
    }
    expect(Directory('$app/lib/app/modules/tags').existsSync(), isFalse);
    expect(read('$posts/posts_model.dart'), model);
  });

  test('make:lang copies en.json and adds the locale to the config', () async {
    final temp = Directory.systemTemp.createTempSync('nimvello_lang_');
    addTearDown(() => temp.deleteSync(recursive: true));
    final cli = '${Directory.current.path}/bin/nimvello_cli.dart';
    final app = '${temp.path}/app';
    Future<ProcessResult> run(List<String> args, String directory) =>
        Process.run(Platform.resolvedExecutable, [
          cli,
          ...args,
        ], workingDirectory: directory);

    final created = await run(['new', 'app', ..._appFilesOnly], temp.path);
    expect(created.exitCode, 0, reason: created.stderr.toString());
    String read(String path) => File('$app/$path').readAsStringSync();
    final pubspec = loadYaml(read('pubspec.yaml'));
    expect(pubspec['flutter']['assets'], ['lang/']);
    expect(read('lib/main.dart'), contains("locales: ['en'],"));
    expect(read('lib/main.dart'), contains('locale: Nimvello.locale,'));

    final bn = await run(['make:lang', 'bn'], app);
    expect(bn.exitCode, 0, reason: bn.stderr.toString());
    expect(read('lang/bn.json'), read('lang/en.json'));
    expect(read('lib/main.dart'), contains("locales: ['en', 'bn'],"));

    // A second run keeps the translation and the list.
    File('$app/lang/bn.json').writeAsStringSync('{}');
    final again = await run(['make:lang', 'bn'], app);
    expect(again.stdout, contains('Kept existing'));
    expect(read('lang/bn.json'), '{}');
    expect(read('lib/main.dart'), contains("locales: ['en', 'bn'],"));

    // A config of another shape gets the line to add.
    File('$app/lib/main.dart').writeAsStringSync('locales: supported,');
    final manual = await run(['make:lang', 'pt_BR'], app);
    expect(manual.exitCode, 0, reason: manual.stderr.toString());
    expect(manual.stdout, contains("locales: ['en', 'pt_BR'],"));
    expect(read('lib/main.dart'), 'locales: supported,');

    expect((await run(['make:lang', '../bn'], app)).exitCode, 64);
    expect((await run(['make:lang', 'bn'], temp.path)).exitCode, 64);
  });

  test('a locale is added after the last one in any list of strings', () {
    expect(
      addLocaleToConfig('locales: const [\n  "en",\n  "bn",\n]', 'fr'),
      'locales: const [\n  "en",\n  "bn", \'fr\',\n]',
    );
    for (final main in ['', 'locales: []', "locales: ['en', ...more]"]) {
      expect(addLocaleToConfig(main, 'fr'), isNull);
    }
  });

  group('make:theme', () {
    late Directory app;
    late File theme;
    late String cli;

    setUp(() {
      app = Directory.systemTemp.createTempSync('nimvello_cli_theme_');
      theme = File('${app.path}/lib/resources/theme/app_theme.dart');
      cli = '${Directory.current.path}/bin/nimvello_cli.dart';
    });
    tearDown(() => app.deleteSync(recursive: true));

    Future<ProcessResult> run(List<String> args) => Process.run(
      Platform.resolvedExecutable,
      [cli, 'make:theme', ...args],
      workingDirectory: app.path,
    );

    test('generates the default light and dark theme', () async {
      final result = await run([]);
      expect(result.exitCode, 0, reason: result.stderr.toString());
      final content = theme.readAsStringSync();
      expect(
        content,
        contains("import 'package:material_ui/material_ui.dart';"),
      );
      expect(
        content,
        contains(
          "import 'package:nimvello_flutter_ui/nimvello_flutter_ui.dart';",
        ),
      );
      expect(content, contains('ThemePreset.aurora.light()'));
      expect(content, contains('ThemePreset.aurora.dark()'));
    });

    test('uses the selected preset and font', () async {
      final result = await run(['--preset', 'meadow', '--font', 'Inter']);
      expect(result.exitCode, 0, reason: result.stderr.toString());
      final content = theme.readAsStringSync();
      expect(
        content,
        contains(
          'ThemePreset.meadow.light(textTheme: ThemeData(fontFamily: "Inter").textTheme)',
        ),
      );
      expect(
        content,
        contains(
          'ThemePreset.meadow.dark(textTheme: ThemeData(fontFamily: "Inter").textTheme)',
        ),
      );
    });

    test('rejects an invalid preset', () async {
      final result = await run(['--preset', 'unknown']);
      expect(result.exitCode, 64);
      expect(result.stderr.toString(), contains('Unknown preset'));
      expect(theme.existsSync(), isFalse);
    });

    test('requires force to overwrite a theme', () async {
      theme.parent.createSync(recursive: true);
      theme.writeAsStringSync('existing');
      final refused = await run([]);
      expect(refused.exitCode, 64);
      expect(theme.readAsStringSync(), 'existing');
      final forced = await run(['--force']);
      expect(forced.exitCode, 0, reason: forced.stderr.toString());
      expect(theme.readAsStringSync(), contains('ThemePreset.aurora.light()'));
    });
  });

  test('make:module updates an existing map and generates controller tests', () async {
    final app = Directory.systemTemp.createTempSync('nimvello_cli_module_');
    addTearDown(() => app.deleteSync(recursive: true));
    File('${app.path}/pubspec.yaml').writeAsStringSync(_appPubspec);
    final cli = '${Directory.current.path}/bin/nimvello_cli.dart';
    Future<ProcessResult> run(List<String> args) => Process.run(
      Platform.resolvedExecutable,
      [cli, ...args],
      workingDirectory: app.path,
    );

    var result = await run(['make:module', 'first_feature']);
    expect(result.exitCode, 0, reason: result.stderr.toString());
    expect(File('${app.path}/.ai/module-map.json').existsSync(), isFalse);
    final firstTest = File(
      '${app.path}/test/modules/first_feature/first_feature_controller_test.dart',
    );
    expect(
      firstTest.readAsStringSync(),
      contains('FirstFeatureModule.controller()'),
    );

    final ai = Directory('${app.path}/.ai')..createSync();
    final mapFile = File('${ai.path}/module-map.json')
      ..writeAsStringSync(
        jsonEncode({
          'extra': 'kept',
          'modules': [
            {'name': 'existing', 'route': '/custom', 'extra': true},
            {'name': 'first_feature', 'route': '/original'},
          ],
        }),
      );
    result = await run(['make:module', 'first_feature']);
    expect(result.exitCode, 0, reason: result.stderr.toString());
    result = await run(['make:module', 'second_feature', '--crud']);
    expect(result.exitCode, 0, reason: result.stderr.toString());
    final map = jsonDecode(mapFile.readAsStringSync()) as Map<String, dynamic>;
    expect(map['extra'], 'kept');
    expect(map['modules'], [
      {'name': 'existing', 'route': '/custom', 'extra': true},
      {'name': 'first_feature', 'route': '/original'},
      {'name': 'second_feature', 'route': '/second_feature'},
    ]);
    expect(
      File(
        '${app.path}/test/modules/second_feature/second_feature_controller_test.dart',
      ).readAsStringSync(),
      contains('SecondFeatureModule.controller()'),
    );
    for (final flags in [
      <String>['--full', '--form'],
      <String>['--full', '--crud', '--form'],
    ]) {
      final name = flags.length == 2 ? 'simple_form' : 'crud_form';
      result = await run(['make:module', name, ...flags]);
      expect(result.exitCode, 0, reason: result.stderr.toString());
      final base = '${app.path}/lib/app/modules/$name';
      expect(
        File('$base/controllers/${name}_form_controller.dart')
            .readAsStringSync(),
        contains('extends NimvelloFormController'),
      );
      expect(
        File('$base/pages/${name}_form_page.dart').readAsStringSync(),
        contains("firstError('name')"),
      );
      expect(
        File('$base/pages/${name}_index_page.dart').readAsStringSync(),
        contains('Open form'),
      );
      expect(
        File('${app.path}/test/modules/$name/${name}_form_controller_test.dart')
            .readAsStringSync(),
        contains("validate('Example')"),
      );
    }
  });

  test('make:module writes few files and --full writes every layer', () async {
    final app = Directory.systemTemp.createTempSync('nimvello_module_layout_');
    addTearDown(() => app.deleteSync(recursive: true));
    File('${app.path}/pubspec.yaml').writeAsStringSync(_appPubspec);
    final cli = '${Directory.current.path}/bin/nimvello_cli.dart';
    Future<ProcessResult> run(String name, [List<String> flags = const []]) =>
        Process.run(Platform.resolvedExecutable, [
          cli,
          'make:module',
          name,
          ...flags,
        ], workingDirectory: app.path);
    Map<String, String> files(String name) {
      final base = Directory('${app.path}/lib/app/modules/$name');
      final contents = <String, String>{};
      for (final file in base.listSync(recursive: true).whereType<File>()) {
        final path = file.path.substring(base.path.length + 1);
        contents[path.replaceAll('\\', '/')] = file.readAsStringSync();
      }
      return contents;
    }

    for (final (name, flags, expected) in [
      (
        'posts',
        ['--crud'],
        {
          'posts_module.dart',
          'posts_model.dart',
          'posts_repository.dart',
          'posts_controller.dart',
          'pages/posts_index_page.dart',
          'pages/posts_show_page.dart',
          'pages/posts_form_page.dart',
        },
      ),
      (
        'tags',
        <String>[],
        {
          'tags_module.dart',
          'tags_model.dart',
          'tags_repository.dart',
          'tags_controller.dart',
          'pages/tags_index_page.dart',
        },
      ),
      (
        'articles',
        ['--crud', '--full'],
        {
          'articles_module.dart',
          'articles_routes.dart',
          'models/articles_model.dart',
          'data/articles_remote_data_source.dart',
          'data/articles_repository.dart',
          'services/articles_service.dart',
          'controllers/articles_controller.dart',
          'pages/articles_index_page.dart',
          'pages/articles_show_page.dart',
          'pages/articles_create_page.dart',
          'pages/articles_edit_page.dart',
        },
      ),
      (
        'labels',
        ['--full'],
        {
          'labels_module.dart',
          'labels_routes.dart',
          'models/labels_model.dart',
          'data/labels_remote_data_source.dart',
          'data/labels_repository.dart',
          'services/labels_service.dart',
          'controllers/labels_controller.dart',
          'pages/labels_index_page.dart',
        },
      ),
    ]) {
      final created = await run(name, flags);
      expect(created.exitCode, 0, reason: created.stderr.toString());
      final written = files(name);
      expect(written.keys.toSet(), expected);
      expect(
        File('${app.path}/test/modules/$name/${name}_controller_test.dart')
            .existsSync(),
        isTrue,
      );

      // A module keeps its layout, also without the flag it was made with.
      final again = await run(name, [
        for (final flag in flags)
          if (flag != '--full') flag,
      ]);
      expect(again.exitCode, 0, reason: again.stderr.toString());
      expect(again.stdout, isNot(contains('Kept existing')));
      expect(files(name), written);
    }

    // A service added by hand does not turn a small module into a full one.
    final module = '${app.path}/lib/app/modules/posts';
    File('$module/services/posts_service.dart').createSync(recursive: true);
    final posts = files('posts');
    expect((await run('posts', ['--crud', '--form'])).exitCode, 0);
    expect(files('posts'), posts);
    final full = await run('posts', ['--crud', '--full']);
    expect(full.exitCode, 64);
    expect(full.stderr, contains('without --full'));
    expect(files('posts'), posts);

    // Without its index, a small module can still become a CRUD module.
    File('${app.path}/lib/app/modules/tags/pages/tags_index_page.dart')
        .deleteSync();
    expect((await run('tags', ['--crud'])).stdout, contains('Updated'));
    final tags = files('tags');
    expect(tags['tags_module.dart'], contains('static const create'));
    expect(tags['pages/tags_index_page.dart'], contains('TagsRoutes.create'));
  }, timeout: const Timeout(Duration(minutes: 2)));

  test(
    'adding --form wires generated indexes and preserves custom indexes',
    () async {
      final app = Directory.systemTemp.createTempSync('nimvello_module_form_');
      addTearDown(() => app.deleteSync(recursive: true));
      File('${app.path}/pubspec.yaml').writeAsStringSync(_appPubspec);
      final cli = '${Directory.current.path}/bin/nimvello_cli.dart';
      Future<String> generate(String name, List<String> flags) async {
        final result = await Process.run(Platform.resolvedExecutable, [
          cli,
          'make:module',
          name,
          ...flags,
        ], workingDirectory: app.path);
        expect(result.exitCode, 0, reason: result.stderr.toString());
        return result.stdout.toString();
      }

      for (final (name, flags) in [
        ('posts', ['--crud', '--full']),
        ('labels', ['--full']),
      ]) {
        final pages = '${app.path}/lib/app/modules/$name/pages';
        final index = File('$pages/${name}_index_page.dart');
        await generate(name, flags);
        expect(index.readAsStringSync(), isNot(contains('Open form')));

        expect(await generate(name, [...flags, '--form']), contains('Updated'));
        final wired = index.readAsStringSync();
        expect(wired, contains("Nimvello.nav.to<void>('/$name/form')"));
        expect(wired, contains('Open form'));
        expect(File('$pages/${name}_form_page.dart').existsSync(), isTrue);
        expect(
          await generate(name, [...flags, '--form']),
          isNot(contains('Updated')),
        );
        await generate(name, flags);
        expect(index.readAsStringSync(), wired);
      }

      // The form page of a small module saves with the index's controller.
      final notes = File(
        '${app.path}/lib/app/modules/notes/pages/notes_index_page.dart',
      );
      await generate('notes', []);
      expect(notes.readAsStringSync(), isNot(contains('NotesFormPage')));
      expect(await generate('notes', ['--form']), contains('Updated'));
      final wired = notes.readAsStringSync();
      expect(wired, contains('onPressed: _create'));
      expect(wired, contains("Nimvello.nav.to<void>('/notes/create')"));
      notes.writeAsStringSync('// Customized index\n');
      expect(
        await generate('notes', ['--form']),
        allOf(
          contains("Nimvello.nav.to<void>('/notes/create')"),
          // This app has no router of the CLI, so the route is left to it.
          contains('Register /notes/create in your app router'),
          contains('NotesFormPage(controller: controller)'),
        ),
      );
      expect(notes.readAsStringSync(), '// Customized index\n');

      await generate('teams', ['--crud', '--full']);
      final pages = '${app.path}/lib/app/modules/teams/pages';
      final index = File('$pages/teams_index_page.dart');
      final custom = '${index.readAsStringSync()}// Customized index\n';
      index.writeAsStringSync(custom);
      final output = await generate('teams', ['--crud', '--form']);
      expect(index.readAsStringSync(), custom);
      expect(File('$pages/teams_form_page.dart').existsSync(), isTrue);
      expect(output, contains('AppBar.actions'));
      expect(output, contains("Nimvello.nav.to<void>('/teams/form')"));
      expect(output, contains('const TeamsFormPage()'));
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );

  test(
    'CRUD route insertion preserves app changes and is idempotent',
    () async {
      final temp = Directory.systemTemp.createTempSync(
        'nimvello_module_routes_',
      );
      addTearDown(() => temp.deleteSync(recursive: true));
      final cli = '${Directory.current.path}/bin/nimvello_cli.dart';
      Future<ProcessResult> run(String directory, List<String> args) =>
          Process.run(Platform.resolvedExecutable, [
            cli,
            ...args,
          ], workingDirectory: directory);

      expect(
        (await run(temp.path, ['new', 'sample', ..._appFilesOnly])).exitCode,
        0,
      );
      final app = '${temp.path}/sample';
      final router = File('$app/lib/app/routes/app_router.dart');
      const customImport = "import 'other.dart';";
      const customRoute = "      '/manual' => customRoute(settings),";
      const customShell =
          "    '/manual': ShellDestination(icon: Icons.star, label: 'Manual'),";
      router.writeAsStringSync(
        router
            .readAsStringSync()
            .replaceFirst(
              "import 'app_routes.dart';",
              "import 'app_routes.dart';\n$customImport",
            )
            .replaceFirst(
              'return switch (settings.name) {',
              'return switch (settings.name) {\n$customRoute',
            )
            .replaceFirst(
              '  static Map<String, ShellDestination> get _destinations => {',
              '  static Map<String, ShellDestination> get _destinations => {'
                  '\n$customShell',
            ),
      );
      final entry = File('$app/lib/main.dart').readAsStringSync();
      final args = ['make:module', 'posts', '--crud'];
      final added = await run(app, args);
      expect(added.stdout, contains('Registered /posts'));
      final wired = router.readAsStringSync();
      for (final custom in [customImport, customRoute, customShell]) {
        expect(wired, contains(custom));
      }
      expect(File('$app/lib/main.dart').readAsStringSync(), entry);

      final page = File(
        '$app/lib/app/modules/posts/pages/posts_index_page.dart',
      );
      page.writeAsStringSync(
        '${page.readAsStringSync()}\n// Customized index\n',
      );
      final repeated = await run(app, args);
      expect(repeated.stdout, contains('already registered'));
      expect(page.readAsStringSync(), endsWith('// Customized index\n'));
      expect(router.readAsStringSync(), wired);

      final sibling = await run(app, ['make:module', 'teams', '--crud']);
      expect(sibling.stdout, contains('Registered /teams'));
      expect(router.readAsStringSync(), contains('PostsRoutes.index:'));
      expect(router.readAsStringSync(), contains('TeamsRoutes.index:'));
      expect(wired, contains('PostsFormPage(controller: controller, id: id)'));
      expect(wired, isNot(contains('posts_routes.dart')));

      final full = await run(app, ['make:module', 'tags', '--crud', '--full']);
      expect(full.stdout, contains('Registered /tags'));
      final withFull = router.readAsStringSync();
      expect(withFull, contains("import '../modules/tags/tags_routes.dart';"));
      expect(withFull, contains('TagsCreatePage(controller: controller)'));
      expect(withFull, contains('TagsEditPage(controller: controller, id: id'));
      final repeatedFull = await run(app, ['make:module', 'tags', '--crud']);
      expect(repeatedFull.stdout, contains('already registered'));
      expect(router.readAsStringSync(), withFull);

      final beforeConflict = router.readAsStringSync();
      final conflict = await run(app, ['make:module', 'manual', '--crud']);
      expect(conflict.stdout, contains('Register /manual, /manual/create'));
      expect(router.readAsStringSync(), beforeConflict);

      final dashboard = await run(app, ['make:module', 'dashboard', '--crud']);
      expect(dashboard.stdout, contains('Kept existing module dashboard'));
      expect(router.readAsStringSync(), beforeConflict);
      expect(
        File('$app/lib/app/modules/dashboard/pages/dashboard_edit_page.dart')
            .existsSync(),
        isFalse,
      );
    },
  );

  test(
    'CRUD preserves legacy router and module files and explains manual wiring',
    () async {
      final app = Directory.systemTemp.createTempSync(
        'nimvello_custom_router_',
      );
      addTearDown(() => app.deleteSync(recursive: true));
      File('${app.path}/pubspec.yaml').writeAsStringSync(_appPubspec);
      final cli = '${Directory.current.path}/bin/nimvello_cli.dart';
      Future<ProcessResult> run(List<String> args) => Process.run(
        Platform.resolvedExecutable,
        [cli, ...args],
        workingDirectory: app.path,
      );

      expect((await run(['make:module', 'posts', '--full'])).exitCode, 0);
      final pubspec = File('${app.path}/pubspec.yaml');
      pubspec.writeAsStringSync(
        'name: sample\ndependencies:\n  nimvello:\n    path: ../packages/nimvello\n',
      );
      final router = File('${app.path}/lib/app/routes/app_router.dart');
      router.parent.createSync(recursive: true);
      router.writeAsStringSync('// Existing custom router\n');
      final routes = File(
        '${app.path}/lib/app/modules/posts/posts_routes.dart',
      );
      final originalRoutes = routes.readAsStringSync();
      final result = await run(['make:module', 'posts', '--crud']);
      expect(result.exitCode, 0, reason: result.stderr.toString());
      expect(result.stdout, contains('Register /posts, /posts/create'));
      expect(router.readAsStringSync(), '// Existing custom router\n');
      expect(routes.readAsStringSync(), originalRoutes);
      expect(
        File('${app.path}/lib/app/modules/posts/pages/posts_edit_page.dart')
            .existsSync(),
        isTrue,
      );
      final dependencies = loadYaml(pubspec.readAsStringSync())['dependencies'];
      expect(
        dependencies['nimvello_flutter_ui']['path'],
        '../packages/nimvello_flutter_ui',
      );

      final index = File(
        '${app.path}/lib/app/modules/posts/pages/posts_index_page.dart',
      )..deleteSync();
      final customRoutes = '$originalRoutes// Customized routes\n';
      routes.writeAsStringSync(customRoutes);
      final skipped = await run(['make:module', 'posts', '--crud']);
      expect(skipped.exitCode, 0, reason: skipped.stderr.toString());
      expect(skipped.stdout, contains('PostsRoutes.create'));
      expect(skipped.stdout, contains('show(int id)'));
      expect(skipped.stdout, contains('edit(int id)'));
      expect(skipped.stdout, contains('under a different name'));
      expect(routes.readAsStringSync(), customRoutes);
      expect(index.existsSync(), isFalse);

      routes.writeAsStringSync(originalRoutes);
      final upgraded = await run(['make:module', 'posts', '--crud']);
      expect(upgraded.exitCode, 0, reason: upgraded.stderr.toString());
      expect(upgraded.stdout, contains('Updated'));
      final crudRoutes = routes.readAsStringSync();
      expect(crudRoutes, contains('static const create'));
      expect(crudRoutes, contains('static String show(int id)'));
      expect(crudRoutes, contains('static String edit(int id)'));
      expect(index.readAsStringSync(), contains('PostsRoutes.create'));

      index.deleteSync();
      final restored = await run(['make:module', 'posts', '--crud']);
      expect(restored.exitCode, 0, reason: restored.stderr.toString());
      expect(index.existsSync(), isTrue);
      expect(routes.readAsStringSync(), crudRoutes);
    },
  );

  test('a new app has no notifications until they are added', () async {
    final temp = Directory.systemTemp.createTempSync('nimvello_notify_');
    addTearDown(() => temp.deleteSync(recursive: true));
    final cli = '${Directory.current.path}/bin/nimvello_cli.dart';
    for (final (name, command) in [
      ('center', ['make:notifications']),
      ('push', ['install', 'nimvello_fcm', '--no-pub-get']),
    ]) {
      final created = await Process.run(Platform.resolvedExecutable, [
        cli,
        'new',
        name,
        ..._appFilesOnly,
      ], workingDirectory: temp.path);
      expect(created.exitCode, 0, reason: '${created.stderr}');
      final main = File('${temp.path}/$name/lib/main.dart');
      final pubspec = File('${temp.path}/$name/pubspec.yaml');
      expect(main.readAsStringSync(), isNot(contains('Notification')));
      expect(pubspec.readAsStringSync(), isNot(contains('notifications')));

      final added = await Process.run(Platform.resolvedExecutable, [
        cli,
        ...command,
      ], workingDirectory: '${temp.path}/$name');
      expect(added.exitCode, 0, reason: '${added.stderr}');
      expect(
        main.readAsStringSync(),
        contains('NimvelloNotificationsPlugin()'),
      );
      expect(pubspec.readAsStringSync(), contains('nimvello_notifications:'));
    }
  });

  test('every package that others depend on gets an override', () {
    final shared = <String>{};
    for (final package in Directory('..').listSync().whereType<Directory>()) {
      final pubspec = File('${package.path}/pubspec.yaml');
      if (!pubspec.existsSync()) continue;
      final dependencies = loadYaml(pubspec.readAsStringSync())['dependencies'];
      if (dependencies is! Map) continue;
      shared.addAll(
        dependencies.keys.cast<String>().where(
          nimvelloPackageCatalog.containsKey,
        ),
      );
    }
    expect(nimvelloSharedPackages, shared);
  });

  test(
    'make:module --offline writes the table and has the app open it',
    () async {
      final temp = Directory.systemTemp.createTempSync('nimvello_offline_');
      addTearDown(() => temp.deleteSync(recursive: true));
      final cli = '${Directory.current.path}/bin/nimvello_cli.dart';
      Future<String> run(List<String> args, {int exitCode = 0}) async {
        final directory = Directory('${temp.path}/app');
        final result = await Process.run(
          Platform.resolvedExecutable,
          [cli, ...args],
          workingDirectory: directory.existsSync() ? directory.path : temp.path,
        );
        expect(result.exitCode, exitCode, reason: '${result.stderr}');
        return '${result.stdout}${result.stderr}';
      }

      String read(String path) =>
          File('${temp.path}/app/$path').readAsStringSync();
      await run(['new', 'app', ..._appFilesOnly]);
      for (final package in ['nimvello_db', 'nimvello_offline']) {
        await run(['install', package, '--no-pub-get']);
      }
      await run(['make:module', 'online', '--crud']);

      final made = await run(['make:module', 'notes', '--offline']);
      expect(made, contains('Registered /notes'));
      expect(made, contains('Added CreateNotesMigration to'));
      expect(
        read('lib/main.dart'),
        allOf(
          contains("import 'database/schema.dart';"),
          contains('NimvelloDbPlugin.fromSchema(appSchema)'),
          isNot(contains('DbLocation')),
        ),
      );
      expect(
        read('lib/database/migrations/create_notes_migration.dart'),
        allOf(contains('CREATE TABLE notes'), contains('version => 2;')),
      );
      expect(
        read('lib/app/modules/notes/notes_repository.dart'),
        contains('extends OfflineFirstRepository<NotesModel, String>'),
      );
      expect(
        read('lib/app/routes/app_router.dart'),
        contains("(['', 'notes', final id, 'edit'], _)"),
      );
      for (final file in [
        'notes_controller.dart',
        'notes_module.dart',
        'pages/notes_form_page.dart',
        'pages/notes_show_page.dart',
      ]) {
        expect(
          read('lib/app/modules/notes/$file'),
          allOf(
            contains(RegExp(r'String\?? id')),
            isNot(contains(RegExp(r'int\?? id'))),
          ),
          reason: file,
        );
      }

      // The next ones follow.
      await run(['make:module', 'tags', '--offline']);
      await run(['make:migration', 'add_body_to_notes']);
      expect(
        read('lib/database/migrations/add_body_to_notes_migration.dart'),
        contains('version => 4;'),
      );
      final schema = read('lib/database/schema.dart');
      expect(
        schema,
        stringContainsInOrder([
          'CreateNotesMigration(),',
          'CreateTagsMigration(),',
          'AddBodyToNotesMigration(),',
          "'notes',",
          "'tags',",
        ]),
      );

      // Again, also without the flag, changes nothing.
      for (final args in [
        ['make:module', 'notes', '--offline'],
        ['make:module', 'notes', '--crud'],
      ]) {
        expect(await run(args), isNot(contains('Kept existing')));
        expect(read('lib/database/schema.dart'), schema);
      }
      expect(
        await run(['make:module', 'online', '--offline'], exitCode: 64),
        contains('without --offline'),
      );
      expect(
        await run(['make:module', 'order', '--offline'], exitCode: 64),
        contains('a word of SQL'),
      );
      await run(['make:migration', 'create_todos']);
      expect(
        await run(['make:module', 'todos', '--offline']),
        contains("Add 'todos' to clearOnLogout"),
      );
      expect(
        await run(['make:module', 'x', '--offline', '--full'], exitCode: 64),
        contains('not both'),
      );
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );

  test('a migration for a database that the app wired itself', () async {
    final app = Directory.systemTemp.createTempSync('nimvello_own_db_');
    addTearDown(() => app.deleteSync(recursive: true));
    File(
      '${app.path}/pubspec.yaml',
    ).writeAsStringSync('name: demo\ndependencies:\n  nimvello_db: ^0.1.0\n');
    const main =
        'void main() => Nimvello.boot(plugins: [NimvelloDbPlugin('
        'version: 3, migrations: [A(), B()])]);\n';
    final mainFile = File('${app.path}/lib/main.dart')
      ..createSync(recursive: true)
      ..writeAsStringSync(main);
    File('${app.path}/lib/database/migrations/b_migration.dart')
      ..createSync(recursive: true)
      ..writeAsStringSync('  int get version => 3;\n');

    final result = await Process.run(Platform.resolvedExecutable, [
      '${Directory.current.path}/bin/nimvello_cli.dart',
      'make:migration',
      'create_c',
    ], workingDirectory: app.path);

    expect(result.exitCode, 0, reason: '${result.stderr}');
    expect(result.stdout, contains('Add CreateCMigration() to the migrations'));
    expect(result.stdout, contains('make that 4'));
    expect(mainFile.readAsStringSync(), main);
    expect(File('${app.path}/lib/database/schema.dart').existsSync(), isFalse);
  });

  test('exposes CLI metadata', () {
    expect(nimvelloCliName, 'nimvello_cli');
    expect(nimvelloCliVersion, '0.1.0');
  });

  test('notification commands write expected files', () async {
    final temp = Directory.systemTemp.createTempSync(
      'nimvello_cli_notifications_',
    );
    addTearDown(() {
      if (temp.existsSync()) temp.deleteSync(recursive: true);
    });

    final packageRoot = Directory.current.path;
    Future<ProcessResult> runCli(List<String> args) {
      return Process.run(Platform.resolvedExecutable, <String>[
        '$packageRoot/bin/nimvello_cli.dart',
        ...args,
      ], workingDirectory: '${temp.path}/app');
    }

    final app = Directory('${temp.path}/app')..createSync();
    Directory('${app.path}/lib').createSync();
    // Declared and wired, so no command has to run `flutter pub get`.
    const booted = 'void main() => NimvelloNotificationsPlugin();\n';
    File('${app.path}/pubspec.yaml').writeAsStringSync(
      'name: demo\ndependencies:\n  nimvello_notifications: ^0.1.0\n',
    );
    final main = File('${app.path}/lib/main.dart')..writeAsStringSync(booted);
    for (final rejected in [
      ['make:notifications', 'extra'],
      ['make:notifications', '--forse'],
      ['install:push', '--fcm', '--local'],
    ]) {
      expect((await runCli(rejected)).exitCode, 64, reason: '$rejected');
      expect(main.readAsStringSync(), booted);
    }
    final make = await runCli(<String>['make:notifications']);
    expect(make.exitCode, 0, reason: make.stderr.toString());

    final fcm = await runCli(<String>['install:push', '--fcm']);
    expect(fcm.exitCode, 0, reason: fcm.stderr.toString());

    final local = await runCli(<String>['install:push', '--local']);
    expect(local.exitCode, 0, reason: local.stderr.toString());

    expect(main.readAsStringSync(), booted);
    final edited = [
      'lib/app/modules/notifications/pages/notifications_page.dart',
      'web/firebase-messaging-sw.js',
      'docs/reminders/laravel.md',
      '.ai/notifications.md',
    ];
    for (final path in edited) {
      File('${app.path}/$path').writeAsStringSync('mine');
    }
    for (final args in [
      ['make:notifications'],
      ['install:push', '--fcm'],
    ]) {
      expect((await runCli(args)).exitCode, 0);
    }
    for (final path in edited) {
      expect(File('${app.path}/$path').readAsStringSync(), 'mine');
    }
    expect((await runCli(['install:push', '--fcm', '--force'])).exitCode, 0);
    expect((await runCli(['make:notifications', '--force'])).exitCode, 0);
    for (final path in edited) {
      expect(File('${app.path}/$path').readAsStringSync(), isNot('mine'));
    }
    expect(File('${app.path}/.ai/notifications.md').existsSync(), isTrue);
    expect(
      File('${app.path}/web/firebase-messaging-sw.js').existsSync(),
      isTrue,
    );
    expect(File('${app.path}/docs/reminders/android.md').existsSync(), isTrue);
    expect(File('${app.path}/docs/reminders/ios.md').existsSync(), isTrue);
    expect(File('${app.path}/docs/reminders/web.md').existsSync(), isTrue);
    expect(File('${app.path}/docs/reminders/laravel.md').existsSync(), isTrue);
  });

  test('make:pwa writes a manifest and a service worker', () async {
    final temp = Directory.systemTemp.createTempSync('nimvello_cli_pwa_');
    addTearDown(() {
      if (temp.existsSync()) temp.deleteSync(recursive: true);
    });

    final packageRoot = Directory.current.path;
    Future<ProcessResult> runCli(List<String> args) {
      return Process.run(Platform.resolvedExecutable, <String>[
        '$packageRoot/bin/nimvello_cli.dart',
        ...args,
      ], workingDirectory: '${temp.path}/app');
    }

    final app = Directory('${temp.path}/app')..createSync();
    File('${app.path}/pubspec.yaml').writeAsStringSync('''name: demo_app
dependencies:
  flutter:
    sdk: flutter
''');
    Directory('${app.path}/web').createSync();
    File('${app.path}/web/index.html').writeAsStringSync('''<!DOCTYPE html>
<html>
<body>
  <script src="flutter_bootstrap.js" async></script>
</body>
</html>
''');

    final make = await runCli(<String>['make:pwa']);
    expect(make.exitCode, 0, reason: make.stderr.toString());

    final manifestFile = File('${app.path}/web/manifest.json');
    expect(manifestFile.existsSync(), isTrue);
    final manifest =
        jsonDecode(manifestFile.readAsStringSync()) as Map<String, dynamic>;
    expect(manifest['display'], 'standalone');
    expect(manifest['name'], 'Demo App');

    final serviceWorkerFile = File('${app.path}/web/service_worker.js');
    expect(serviceWorkerFile.existsSync(), isTrue);
    final serviceWorkerContent = serviceWorkerFile.readAsStringSync();
    expect(serviceWorkerContent, contains('nimvello-app-shell'));
    expect(serviceWorkerContent, contains("addEventListener('fetch'"));

    final indexHtmlFile = File('${app.path}/web/index.html');
    expect(indexHtmlFile.readAsStringSync(), contains('service_worker.js'));

    // Running make:pwa a second time must not duplicate the registration.
    final makeAgain = await runCli(<String>['make:pwa']);
    expect(makeAgain.exitCode, 0, reason: makeAgain.stderr.toString());
    final indexHtmlContent = indexHtmlFile.readAsStringSync();
    expect(
      'service_worker.js'.allMatches(indexHtmlContent).length,
      1,
      reason: 'service_worker.js registration should only be injected once',
    );
  });

  test(
    'make:pwa keeps a manifest and service worker the app changed',
    () async {
      final temp = Directory.systemTemp.createTempSync(
        'nimvello_cli_pwa_keep_',
      );
      addTearDown(() => temp.deleteSync(recursive: true));
      final cli = '${Directory.current.path}/bin/nimvello_cli.dart';
      Future<ProcessResult> run(List<String> args) => Process.run(
        Platform.resolvedExecutable,
        [cli, 'make:pwa', ...args],
        workingDirectory: temp.path,
      );
      File('${temp.path}/pubspec.yaml').writeAsStringSync('name: demo_app\n');
      Directory('${temp.path}/web').createSync();
      final manifest = File('${temp.path}/web/manifest.json');
      final worker = File('${temp.path}/web/service_worker.js');

      // The manifest of `flutter create` is replaced.
      manifest.writeAsStringSync(
        jsonEncode({
          'name': 'demo_app',
          'short_name': 'demo_app',
          'background_color': '#0175C2',
          'theme_color': '#0175C2',
          'description': 'A new Flutter project.',
        }),
      );
      expect((await run([])).exitCode, 0);
      expect(manifest.readAsStringSync(), contains('Demo App'));

      manifest.writeAsStringSync('{"name": "Mine"}');
      worker.writeAsStringSync('// mine');
      expect((await run([])).exitCode, 0);
      expect(manifest.readAsStringSync(), '{"name": "Mine"}');
      expect(worker.readAsStringSync(), '// mine');

      expect((await run(['--forse'])).exitCode, 64);
      expect((await run(['--force'])).exitCode, 0);
      expect(manifest.readAsStringSync(), contains('Demo App'));
      expect(worker.readAsStringSync(), contains('nimvello-app-shell'));
    },
  );

  test('make:module and install reject arguments they do not know', () async {
    final temp = Directory.systemTemp.createTempSync('nimvello_cli_args_');
    addTearDown(() => temp.deleteSync(recursive: true));
    final cli = '${Directory.current.path}/bin/nimvello_cli.dart';
    Future<ProcessResult> run(List<String> args) => Process.run(
      Platform.resolvedExecutable,
      [cli, ...args],
      workingDirectory: temp.path,
    );
    final pubspec = File('${temp.path}/pubspec.yaml')
      ..writeAsStringSync(_appPubspec);

    for (final args in [
      ['make:module', 'posts', '--curd'],
      ['make:module', 'posts', '-crud'],
      ['make:module', 'posts', '--crud=yes'],
      ['install', 'nimvello_db', 'nimvello_offline', '--no-pub-get'],
      ['install', 'nimvello_db', '--no-wirre', '--no-pub-get'],
    ]) {
      final result = await run(args);
      expect(result.exitCode, 64, reason: '$args ${result.stdout}');
    }
    expect(Directory('${temp.path}/lib').existsSync(), isFalse);
    expect(pubspec.readAsStringSync(), _appPubspec);

    final flagFirst = await run(['make:module', '--form', 'posts']);
    expect(flagFirst.exitCode, 0, reason: flagFirst.stderr.toString());
    expect(
      Directory('${temp.path}/lib/app/modules/posts').existsSync(),
      isTrue,
    );
    expect(
      Directory('${temp.path}/lib/app/modules/form').existsSync(),
      isFalse,
    );
  }, timeout: const Timeout(Duration(minutes: 3)));

  test('install finds flutter.bat on Windows', () async {
    final temp = Directory.systemTemp.createTempSync('nimvello_cli_bat_');
    addTearDown(() => temp.deleteSync(recursive: true));
    final bin = Directory('${temp.path}/bin')..createSync();
    File('${bin.path}/flutter.bat')
        .writeAsStringSync('@echo off\r\necho %* >> flutter_args\r\n');
    File('${temp.path}/pubspec.yaml')
        .writeAsStringSync('name: demo_app\ndependencies:\n');
    final result = await Process.run(
      Platform.resolvedExecutable,
      [
        '${Directory.current.path}/bin/nimvello_cli.dart',
        'install',
        'nimvello_media',
      ],
      workingDirectory: temp.path,
      environment: {'PATH': '${bin.path};${Platform.environment['PATH']}'},
    );
    expect(result.exitCode, 0, reason: result.stderr.toString());
    expect(
      File('${temp.path}/flutter_args').readAsStringSync(),
      contains('pub get'),
    );
  }, testOn: 'windows');

  test('make:module --form links the form from every kind of index', () async {
    final temp = Directory.systemTemp.createTempSync('nimvello_cli_form_');
    addTearDown(() => temp.deleteSync(recursive: true));
    File('${temp.path}/pubspec.yaml').writeAsStringSync(_appPubspec);
    final cli = '${Directory.current.path}/bin/nimvello_cli.dart';
    for (final (name, flags, route) in [
      ('small', ['--form'], '/small/create'),
      ('full', ['--form', '--full'], '/full/form'),
      ('record', ['--form', '--full', '--crud'], '/record/form'),
    ]) {
      final result = await Process.run(Platform.resolvedExecutable, [
        cli,
        'make:module',
        name,
        ...flags,
      ], workingDirectory: temp.path);
      expect(result.exitCode, 0, reason: result.stderr.toString());
      final page = File(
        '${temp.path}/lib/app/modules/$name/pages/${name}_index_page.dart',
      ).readAsStringSync();
      expect(page, contains("nav.to<void>('$route')"), reason: name);
      expect(
        page,
        anyOf(contains("tooltip: 'Open form'"), contains('onPressed: _create')),
        reason: name,
      );
    }
  }, timeout: const Timeout(Duration(minutes: 3)));

  test('Android release builds may use the network', () {
    const manifest =
        '<manifest xmlns:android="http://example.com/apk/res/android">\n'
        '    <application android:label="a"/>\n'
        '</manifest>\n';
    final allowed = addInternetPermission(manifest);
    expect(
      allowed,
      contains(
        'android">\n'
        '    <uses-permission android:name="android.permission.INTERNET"/>\n'
        '    <application',
      ),
    );
    expect(addInternetPermission(allowed), allowed);
  });

  group('addDependencyToPubspec', () {
    test('inserts the dependency as the first entry under dependencies:', () {
      const pubspec = '''name: demo
dependencies:
  flutter:
    sdk: flutter
''';
      final updated = addDependencyToPubspec(
        pubspec,
        'nimvello_offline',
        '^0.1.0',
      );
      expect(updated, contains('dependencies:\n  nimvello_offline: ^0.1.0\n'));
      final depsIndex = updated.indexOf('dependencies:');
      final nimvelloIndex = updated.indexOf('nimvello_offline:');
      final flutterIndex = updated.indexOf('flutter:');
      expect(nimvelloIndex, greaterThan(depsIndex));
      expect(nimvelloIndex, lessThan(flutterIndex));
    });

    test('is idempotent when run twice', () {
      const pubspec = '''name: demo
dependencies:
  flutter:
    sdk: flutter
''';
      final once = addDependencyToPubspec(
        pubspec,
        'nimvello_offline',
        '^0.1.0',
      );
      final twice = addDependencyToPubspec(once, 'nimvello_offline', '^0.1.0');
      expect(twice, once);
      expect('nimvello_offline:'.allMatches(twice).length, 1);
    });

    test('leaves an existing dependency unchanged', () {
      const pubspec = '''name: demo
dependencies:
  nimvello_offline: ^9.9.9
  flutter:
    sdk: flutter
''';
      final updated = addDependencyToPubspec(
        pubspec,
        'nimvello_offline',
        '^0.1.0',
      );
      expect(updated, pubspec);
    });

    test('appends a dependencies block when none exists', () {
      const pubspec = 'name: demo\n';
      final updated = addDependencyToPubspec(
        pubspec,
        'nimvello_offline',
        '^0.1.0',
      );
      expect(updated, contains('dependencies:\n  nimvello_offline: ^0.1.0'));
    });

    test('leaves an existing 4-space-indented dependency unchanged '
        '(idempotent regardless of indentation width)', () {
      const pubspec = '''name: demo
dependencies:
    nimvello_offline: ^9.9.9
    flutter:
        sdk: flutter
''';
      final updated = addDependencyToPubspec(
        pubspec,
        'nimvello_offline',
        '^0.1.0',
      );
      expect(updated, pubspec);
      expect('nimvello_offline:'.allMatches(updated).length, 1);
    });

    test('still adds to dependencies: when the name only exists under '
        'dev_dependencies:', () {
      const pubspec = '''name: demo
dependencies:
  flutter:
    sdk: flutter

dev_dependencies:
  nimvello_offline: ^0.1.0
  flutter_test:
    sdk: flutter
''';
      final updated = addDependencyToPubspec(
        pubspec,
        'nimvello_offline',
        '^0.1.0',
      );
      // Added to dependencies: (not skipped just because it's present
      // under dev_dependencies:), so it now appears twice.
      expect('nimvello_offline:'.allMatches(updated).length, 2);
      final depsIndex = updated.indexOf('dependencies:');
      final devDepsIndex = updated.indexOf('dev_dependencies:');
      final firstNimvelloIndex = updated.indexOf('nimvello_offline:');
      expect(firstNimvelloIndex, greaterThan(depsIndex));
      expect(firstNimvelloIndex, lessThan(devDepsIndex));
    });
  });

  group('wirePluginIntoBoot', () {
    const importLine =
        "import 'package:nimvello_offline/nimvello_offline.dart';";
    const pluginExpr = 'NimvelloOfflinePlugin()';

    test('adds import and a plugins arg when boot() has none', () {
      const main = '''import 'package:flutter/material.dart';
import 'package:nimvello/nimvello.dart';

Future<void> main() async {
  await Nimvello.boot(config: config);
}
''';
      final result = wirePluginIntoBoot(
        main,
        importLine: importLine,
        pluginExpr: pluginExpr,
      );
      expect(result.wired, isTrue);
      expect(result.content, contains(importLine));
      expect(
        result.content,
        contains(
          'Nimvello.boot(config: config, plugins: [NimvelloOfflinePlugin()])',
        ),
      );
      expect(result.content, contains('config: config'));
      expect(result.content, isNot(contains('  plugins:')));
    });

    test(
      'appends plugins arg with no leading separator for an empty boot() call',
      () {
        const main = '''import 'package:nimvello/nimvello.dart';

Future<void> main() async {
  await Nimvello.boot();
}
''';
        final result = wirePluginIntoBoot(
          main,
          importLine: importLine,
          pluginExpr: pluginExpr,
        );
        expect(result.wired, isTrue);
        expect(
          result.content,
          contains('Nimvello.boot(plugins: [NimvelloOfflinePlugin()])'),
        );
      },
    );

    test('does not duplicate the import when it already exists with double '
        'quotes', () {
      const main = '''import "package:nimvello/nimvello.dart";
import "package:nimvello_offline/nimvello_offline.dart";

Future<void> main() async {
  await Nimvello.boot(config: config);
}
''';
      final result = wirePluginIntoBoot(
        main,
        importLine: importLine,
        pluginExpr: pluginExpr,
      );
      expect(result.wired, isTrue);
      expect(
        'package:nimvello_offline/nimvello_offline.dart'
            .allMatches(result.content)
            .length,
        1,
      );
    });

    test('appends into an existing plugins list', () {
      const main = '''import 'package:nimvello/nimvello.dart';

Future<void> main() async {
  await Nimvello.boot(
    config: config,
    plugins: [NimvelloFcm()],
  );
}
''';
      final result = wirePluginIntoBoot(
        main,
        importLine: importLine,
        pluginExpr: pluginExpr,
      );
      expect(result.wired, isTrue);
      expect(
        result.content,
        contains('plugins: [NimvelloOfflinePlugin(), NimvelloFcm()]'),
      );
    });

    test('is idempotent when run twice', () {
      const main = '''import 'package:nimvello/nimvello.dart';

Future<void> main() async {
  await Nimvello.boot(config: config);
}
''';
      final once = wirePluginIntoBoot(
        main,
        importLine: importLine,
        pluginExpr: pluginExpr,
      );
      final twice = wirePluginIntoBoot(
        once.content,
        importLine: importLine,
        pluginExpr: pluginExpr,
      );
      expect(twice.content, once.content);
      expect(pluginExpr.allMatches(twice.content).length, 1);
      expect(importLine.allMatches(twice.content).length, 1);
    });

    test('leaves a plugin alone that is created outside the list', () {
      for (final main in [
        'final offline = NimvelloOfflinePlugin(store: store);\n'
            'void main() => Nimvello.boot(plugins: [offline]);',
        'final plugins = [NimvelloOfflinePlugin()];\n'
            'void main() => Nimvello.boot(plugins: plugins);',
      ]) {
        final result = wirePluginIntoBoot(
          main,
          importLine: importLine,
          pluginExpr: pluginExpr,
        );
        expect(result.alreadyWired, isTrue);
        expect(result.content, main);
      }
    });

    test('finds a plugin after a raw string that ends in a backslash', () {
      const main =
          "const root = r'C:\\';\n"
          'void main() => Nimvello.boot(plugins: [NimvelloOfflinePlugin()]);';
      expect(mainCallsNimvelloBoot(main), isTrue);
      expect(bootWiresPlugin(main, pluginExpr), isTrue);
      final result = wirePluginIntoBoot(
        main,
        importLine: importLine,
        pluginExpr: pluginExpr,
      );
      expect(result.alreadyWired, isTrue);
    });

    test('is not fooled by a plugin in a comment', () {
      final result = wirePluginIntoBoot(
        '// NimvelloOfflinePlugin() comes later.\n'
        'void main() => Nimvello.boot();',
        importLine: importLine,
        pluginExpr: pluginExpr,
      );
      expect(result.alreadyWired, isFalse);
      expect(
        result.content,
        contains('Nimvello.boot(plugins: [NimvelloOfflinePlugin()])'),
      );
    });

    test('returns wired: false when there is no Nimvello.boot(', () {
      const main = '''void main() {
  print('no nimvello here');
}
''';
      final result = wirePluginIntoBoot(
        main,
        importLine: importLine,
        pluginExpr: pluginExpr,
      );
      expect(result.wired, isFalse);
    });

    test(
      'wires the real Nimvello.boot( call even when a doc comment and a '
      'string literal mention Nimvello.boot( first, leaving them untouched',
      () {
        const commentLine = '/// See Nimvello.boot(...) for setup.';
        const stringLine = "const note = 'call Nimvello.boot() first';";
        const main =
            "import 'package:nimvello/nimvello.dart';\n"
            '\n'
            '$commentLine\n'
            '$stringLine\n'
            '\n'
            'Future<void> main() async {\n'
            '  await Nimvello.boot(config: config);\n'
            '}\n';
        final result = wirePluginIntoBoot(
          main,
          importLine: importLine,
          pluginExpr: pluginExpr,
        );
        expect(result.wired, isTrue);
        // The comment and string lines are byte-for-byte preserved.
        expect(result.content, contains(commentLine));
        expect(result.content, contains(stringLine));
        // The plugin was wired into the real call, not the fake mentions.
        expect(
          result.content,
          contains(
            'Nimvello.boot(config: config, plugins: [NimvelloOfflinePlugin()])',
          ),
        );
        // Only the real call gained a plugins: argument.
        expect('plugins:'.allMatches(result.content).length, 1);
      },
    );
  });

  group('wirePluginIntoBoot: pre-existing non-literal plugins: argument', () {
    const importLine =
        "import 'package:nimvello_offline/nimvello_offline.dart';";
    const pluginExpr = 'NimvelloOfflinePlugin()';

    test(
      'does not insert a second plugins: when the argument is an identifier',
      () {
        const main = '''import 'package:nimvello/nimvello.dart';

Future<void> main() async {
  await Nimvello.boot(plugins: appPlugins);
}
''';
        final result = wirePluginIntoBoot(
          main,
          importLine: importLine,
          pluginExpr: pluginExpr,
        );
        expect(result.wired, isFalse);
        expect('plugins:'.allMatches(result.content).length, 1);
        expect(result.content, contains('plugins: appPlugins'));
      },
    );

    test('does not insert a second plugins: when the argument is a const list '
        'literal, and leaves it unchanged', () {
      const main = '''import 'package:nimvello/nimvello.dart';

Future<void> main() async {
  await Nimvello.boot(plugins: const [Foo()]);
}
''';
      final result = wirePluginIntoBoot(
        main,
        importLine: importLine,
        pluginExpr: pluginExpr,
      );
      expect(result.wired, isFalse);
      expect('plugins:'.allMatches(result.content).length, 1);
      expect(result.content, contains('plugins: const [Foo()]'));
    });

    test('still merges into a plain inline plugins: [...] literal', () {
      const main = '''import 'package:nimvello/nimvello.dart';

Future<void> main() async {
  await Nimvello.boot(plugins: [Foo()]);
}
''';
      final result = wirePluginIntoBoot(
        main,
        importLine: importLine,
        pluginExpr: pluginExpr,
      );
      expect(result.wired, isTrue);
      expect(
        result.content,
        contains('plugins: [NimvelloOfflinePlugin(), Foo()]'),
      );
      expect('plugins:'.allMatches(result.content).length, 1);
    });
  });

  group('mainCallsNimvelloBoot', () {
    test('is false when Nimvello.boot( only appears in a // comment', () {
      const main = '''
// TODO: call Nimvello.boot( here once config is ready.
void main() {}
''';
      expect(mainCallsNimvelloBoot(main), isFalse);
    });

    test('is false when Nimvello.boot( only appears in a string literal', () {
      const main = '''
void main() {
  print('remember to call Nimvello.boot(...)');
}
''';
      expect(mainCallsNimvelloBoot(main), isFalse);
    });

    test('is true for a real Nimvello.boot( call', () {
      const main = '''
import 'package:nimvello/nimvello.dart';

Future<void> main() async {
  await Nimvello.boot(config: config);
}
''';
      expect(mainCallsNimvelloBoot(main), isTrue);
    });

    test('is true for Nimvello.boot ( with a space before the paren', () {
      const main = '''
import 'package:nimvello/nimvello.dart';

Future<void> main() async {
  await Nimvello.boot (config: config);
}
''';
      expect(mainCallsNimvelloBoot(main), isTrue);
    });
  });

  group('bootWiresPlugin', () {
    const pluginExpr = 'NimvelloOfflinePlugin()';

    test('is false when the plugin expr only appears in a comment, not the '
        'plugins: list', () {
      const main = '''
import 'package:nimvello/nimvello.dart';

// NimvelloOfflinePlugin() still needs to be added below.
Future<void> main() async {
  await Nimvello.boot(config: config);
}
''';
      expect(bootWiresPlugin(main, pluginExpr), isFalse);
    });

    test('is false when the plugin expr only appears in a string literal', () {
      const main = '''
import 'package:nimvello/nimvello.dart';

const note = 'NimvelloOfflinePlugin() still needs to be added below.';

Future<void> main() async {
  await Nimvello.boot(config: config);
}
''';
      expect(bootWiresPlugin(main, pluginExpr), isFalse);
    });

    test('is false when the plugin expr appears elsewhere in the file but not '
        'inside the boot plugins: list', () {
      const main = '''
import 'package:nimvello/nimvello.dart';

final unrelated = NimvelloOfflinePlugin();

Future<void> main() async {
  await Nimvello.boot(config: config);
}
''';
      expect(bootWiresPlugin(main, pluginExpr), isFalse);
    });

    test('is true when the plugin expr is actually in the plugins: list', () {
      const main = '''
import 'package:nimvello/nimvello.dart';

Future<void> main() async {
  await Nimvello.boot(
    config: config,
    plugins: [NimvelloOfflinePlugin()],
  );
}
''';
      expect(bootWiresPlugin(main, pluginExpr), isTrue);
    });

    test('is true with other arguments or a named constructor', () {
      for (final wired in [
        'NimvelloDbPlugin()',
        "NimvelloDbPlugin(databaseName: 'voip.db')",
        'NimvelloDbPlugin.fromSchema(schema)',
      ]) {
        final main = 'void main() => Nimvello.boot(plugins: [$wired]);';
        final package = nimvelloPackageCatalog['nimvello_db']!;
        expect(bootWiresPlugin(main, package.pluginExpr!), isTrue);

        // Installing again must not register the plugin a second time.
        final result = wirePluginIntoBoot(
          main,
          importLine: package.importLine!,
          pluginExpr: package.pluginExpr!,
        );
        expect(result.wired, isTrue);
        expect(result.alreadyWired, isTrue);
        expect(result.content, main);
      }
    });

    test('is true after a plugin whose arguments hold a list', () {
      const main =
          'void main() => Nimvello.boot('
          'plugins: [OtherPlugin(tables: []), NimvelloDbPlugin()]);';
      expect(bootWiresPlugin(main, 'NimvelloDbPlugin()'), isTrue);
    });
  });

  test('catalog contains nimvello_offline', () {
    expect(nimvelloPackageCatalog.containsKey('nimvello_offline'), isTrue);
    final package = nimvelloPackageCatalog['nimvello_offline']!;
    expect(package.name, 'nimvello_offline');
    expect(package.pluginExpr, 'NimvelloOfflinePlugin()');
  });

  test('realtime install inherits a path Nimvello source', () async {
    final temp = Directory.systemTemp.createTempSync('nimvello_cli_realtime_');
    addTearDown(() => temp.deleteSync(recursive: true));
    final packageRoot = Directory.current.path;
    final nimvelloPath = '${Directory(packageRoot).parent.path}/nimvello'
        .replaceAll('\\', '/');
    final app = Directory('${temp.path}/app')..createSync();
    final pubspec = File('${app.path}/pubspec.yaml')
      ..writeAsStringSync('''name: demo
dependencies:
  nimvello:
    path: $nimvelloPath
''');
    final result = await Process.run(Platform.resolvedExecutable, [
      '$packageRoot/bin/nimvello_cli.dart',
      'install',
      'nimvello_realtime',
      '--no-pub-get',
    ], workingDirectory: app.path);
    expect(result.exitCode, 0, reason: result.stderr.toString());
    final yaml = loadYaml(pubspec.readAsStringSync()) as YamlMap;
    final dependency =
        (yaml['dependencies'] as YamlMap)['nimvello_realtime'] as YamlMap;
    expect(dependency['path'], contains('/packages/nimvello_realtime'));
    expect(result.stdout, contains('same dependency source'));
  });

  test('catalog contains nimvello_db', () {
    expect(nimvelloPackageCatalog.containsKey('nimvello_db'), isTrue);
    final package = nimvelloPackageCatalog['nimvello_db']!;
    expect(package.name, 'nimvello_db');
    expect(
      package.pluginExpr,
      'NimvelloDbPlugin(location: DbLocation.applicationSupport)',
    );
    expect(
      package.importLine,
      "import 'package:nimvello_db/nimvello_db.dart';",
    );
  });

  test('catalog contains nimvello_env', () {
    expect(nimvelloPackageCatalog.containsKey('nimvello_env'), isTrue);
    final package = nimvelloPackageCatalog['nimvello_env']!;
    expect(package.name, 'nimvello_env');
    expect(package.pluginExpr, isNull);
    expect(package.wiresPlugin, isFalse);
    expect(
      package.importLine,
      "import 'package:nimvello_env/nimvello_env.dart';",
    );
    expect(package.notes, isNotEmpty);
  });

  test('nimvello_offline and nimvello_db wire a plugin '
      '(wiresPlugin == true)', () {
    for (final name in ['nimvello_offline', 'nimvello_db']) {
      final package = nimvelloPackageCatalog[name]!;
      expect(package.wiresPlugin, isTrue, reason: name);
      expect(package.importLine, isNotNull, reason: name);
      expect(package.pluginExpr, isNotNull, reason: name);
    }
  });

  test('install wires the notification adapters as plugins and prints the '
      'Firebase steps', () async {
    final app = Directory.systemTemp.createTempSync('nimvello_cli_adapters_');
    addTearDown(() => app.deleteSync(recursive: true));
    File('${app.path}/pubspec.yaml').writeAsStringSync(
      'name: demo\ndependencies:\n  nimvello:\n    path: ../nimvello\n',
    );
    final mainFile = File('${app.path}/lib/main.dart')
      ..createSync(recursive: true)
      ..writeAsStringSync('''
Future<void> main() async {
  await Nimvello.boot(config: config, plugins: [NimvelloOfflinePlugin()]);
}
''');
    Future<String> install(String name) async {
      final result = await Process.run(Platform.resolvedExecutable, <String>[
        '${Directory.current.path}/bin/nimvello_cli.dart',
        'install',
        name,
        '--no-pub-get',
      ], workingDirectory: app.path);
      expect(result.exitCode, 0, reason: result.stderr.toString());
      return result.stdout.toString();
    }

    await install('nimvello_local_notifications');
    final output = await install('nimvello_fcm');
    expect(output, contains('Wired FcmAdapter() into Nimvello.boot().'));
    expect(output, contains('flutterfire configure'));
    expect(output, contains('Firebase.initializeApp'));
    expect(
      File('${app.path}/pubspec.yaml').readAsStringSync(),
      contains('nimvello_notifications:'),
    );

    final main = mainFile.readAsStringSync();
    expect(
      main,
      contains(
        'plugins: [FcmAdapter(), LocalNotificationsAdapter(), '
        'NimvelloNotificationsPlugin(), NimvelloOfflinePlugin()]',
      ),
    );
    expect(main, contains("import 'package:nimvello_fcm/nimvello_fcm.dart';"));

    // An app that creates the plugins itself keeps its own wiring.
    const own =
        'final plugins = [NimvelloNotificationsPlugin(), FcmAdapter()];\n';
    mainFile.writeAsStringSync(own);
    await install('nimvello_fcm');
    expect(mainFile.readAsStringSync(), own);
  });

  test('install command wires a package into a generated app', () async {
    final temp = Directory.systemTemp.createTempSync('nimvello_cli_install_');
    addTearDown(() {
      if (temp.existsSync()) temp.deleteSync(recursive: true);
    });

    final packageRoot = Directory.current.path;
    Future<ProcessResult> runCli(List<String> args) {
      return Process.run(Platform.resolvedExecutable, <String>[
        '$packageRoot/bin/nimvello_cli.dart',
        ...args,
      ], workingDirectory: '${temp.path}/app');
    }

    final app = Directory('${temp.path}/app')..createSync();
    File('${app.path}/pubspec.yaml').writeAsStringSync('''name: demo
dependencies:
  flutter:
    sdk: flutter
''');
    Directory('${app.path}/lib').createSync();
    File('${app.path}/lib/main.dart').writeAsStringSync('''
Future<void> main() async {
  await Nimvello.boot(config: config);
}
''');

    final install = await runCli(<String>[
      'install',
      'nimvello_offline',
      '--no-pub-get',
    ]);
    expect(install.exitCode, 0, reason: install.stderr.toString());

    final pubspecContent = File('${app.path}/pubspec.yaml').readAsStringSync();
    expect(pubspecContent, contains('nimvello_offline:'));

    final mainContent = File('${app.path}/lib/main.dart').readAsStringSync();
    expect(mainContent, contains('NimvelloOfflinePlugin()'));
    expect(
      mainContent,
      contains("import 'package:nimvello_offline/nimvello_offline.dart';"),
    );
  });

  test(
    'install nimvello_env --no-pub-get adds the dependency, leaves main.dart '
    'as it is, and prints the setup steps',
    () async {
      final temp = Directory.systemTemp.createTempSync(
        'nimvello_cli_install_env_',
      );
      addTearDown(() {
        if (temp.existsSync()) temp.deleteSync(recursive: true);
      });

      final packageRoot = Directory.current.path;
      Future<ProcessResult> runCli(List<String> args) {
        return Process.run(Platform.resolvedExecutable, <String>[
          '$packageRoot/bin/nimvello_cli.dart',
          ...args,
        ], workingDirectory: '${temp.path}/app');
      }

      final app = Directory('${temp.path}/app')..createSync();
      File('${app.path}/pubspec.yaml').writeAsStringSync('''name: demo
dependencies:
  nimvello:
    path: ../nimvello
''');
      Directory('${app.path}/lib').createSync();
      const mainSource = '''
Future<void> main() async {
  await Nimvello.boot(config: config);
}
''';
      File('${app.path}/lib/main.dart').writeAsStringSync(mainSource);

      final install = await runCli(<String>[
        'install',
        'nimvello_env',
        '--no-pub-get',
      ]);
      expect(install.exitCode, 0, reason: install.stderr.toString());

      final pubspecContent = File('${app.path}/pubspec.yaml')
          .readAsStringSync();
      expect(pubspecContent, contains('path: ../nimvello_env'));

      expect(File('${app.path}/lib/main.dart').readAsStringSync(), mainSource);

      final stdoutText = install.stdout.toString();
      expect(stdoutText, contains('Added nimvello_env to pubspec.yaml'));
      expect(stdoutText, isNot(contains('Wired')));
      expect(stdoutText, contains('assets/env/'));
      expect(stdoutText, contains('await NimvelloEnv.load();'));
      expect(stdoutText, contains('Delete `NimvelloEnvPlugin()`'));
      expect(stdoutText, contains('NIMVELLO_ENV'));
    },
  );

  test('install refuses a package that is not on pub.dev yet', () async {
    final app = Directory.systemTemp.createTempSync('nimvello_unpublished_');
    addTearDown(() => app.deleteSync(recursive: true));
    const content =
        'name: demo\ndependencies:\n  nimvello: $nimvelloPackageConstraint\n';
    final pubspec = File('${app.path}/pubspec.yaml')
      ..writeAsStringSync(content);
    Future<ProcessResult> install(String name) =>
        Process.run(Platform.resolvedExecutable, [
          '${Directory.current.path}/bin/nimvello_cli.dart',
          'install',
          name,
          '--no-pub-get',
        ], workingDirectory: app.path);

    final refused = await install('nimvello_env');
    expect(refused.exitCode, isNot(0));
    expect(refused.stderr, contains('nimvello_env is not on pub.dev yet'));
    expect(pubspec.readAsStringSync(), content);

    expect((await install('nimvello_db')).exitCode, 0);
    expect(
      pubspec.readAsStringSync(),
      contains('nimvello_db: $nimvelloPackageConstraint'),
    );
  });

  test('install --no-wire adds the dependency but leaves main.dart untouched '
      'and does not print the false wiring claim', () async {
    final temp = Directory.systemTemp.createTempSync(
      'nimvello_cli_install_no_wire_',
    );
    addTearDown(() {
      if (temp.existsSync()) temp.deleteSync(recursive: true);
    });

    final packageRoot = Directory.current.path;
    Future<ProcessResult> runCli(List<String> args) {
      return Process.run(Platform.resolvedExecutable, <String>[
        '$packageRoot/bin/nimvello_cli.dart',
        ...args,
      ], workingDirectory: '${temp.path}/app');
    }

    final app = Directory('${temp.path}/app')..createSync();
    File('${app.path}/pubspec.yaml').writeAsStringSync('''name: demo
dependencies:
  flutter:
    sdk: flutter
''');
    Directory('${app.path}/lib').createSync();
    const originalMain = '''
Future<void> main() async {
  await Nimvello.boot(config: config);
}
''';
    File('${app.path}/lib/main.dart').writeAsStringSync(originalMain);

    final install = await runCli(<String>[
      'install',
      'nimvello_offline',
      '--no-pub-get',
      '--no-wire',
    ]);
    expect(install.exitCode, 0, reason: install.stderr.toString());

    final pubspecContent = File('${app.path}/pubspec.yaml').readAsStringSync();
    expect(pubspecContent, contains('nimvello_offline:'));

    final mainContent = File('${app.path}/lib/main.dart').readAsStringSync();
    expect(mainContent, originalMain);

    final stdoutText = install.stdout.toString();
    expect(
      stdoutText,
      isNot(
        contains(
          'Added nimvello_offline and wired NimvelloOfflinePlugin() into '
          'Nimvello.boot().',
        ),
      ),
    );
    expect(stdoutText, contains('--no-wire was passed'));
    expect(stdoutText, contains('plugins: [NimvelloOfflinePlugin()]'));
  });

  test('install with an unknown package name fails loudly without touching '
      'pubspec.yaml or main.dart', () async {
    final temp = Directory.systemTemp.createTempSync(
      'nimvello_cli_install_unknown_',
    );
    addTearDown(() {
      if (temp.existsSync()) temp.deleteSync(recursive: true);
    });

    final packageRoot = Directory.current.path;
    Future<ProcessResult> runCli(List<String> args) {
      return Process.run(Platform.resolvedExecutable, <String>[
        '$packageRoot/bin/nimvello_cli.dart',
        ...args,
      ], workingDirectory: '${temp.path}/app');
    }

    final app = Directory('${temp.path}/app')..createSync();
    const originalPubspec = '''name: demo
dependencies:
  flutter:
    sdk: flutter
''';
    File('${app.path}/pubspec.yaml').writeAsStringSync(originalPubspec);
    Directory('${app.path}/lib').createSync();
    const originalMain = '''
Future<void> main() async {
  await Nimvello.boot(config: config);
}
''';
    File('${app.path}/lib/main.dart').writeAsStringSync(originalMain);

    final install = await runCli(<String>[
      'install',
      'nimvello_nope',
      '--no-pub-get',
    ]);

    expect(install.exitCode, isNot(0));
    final combinedOutput =
        install.stdout.toString() + install.stderr.toString();
    expect(combinedOutput, contains("Unknown package 'nimvello_nope'"));
    expect(combinedOutput, contains('nimvello_offline'));

    expect(
      File('${app.path}/pubspec.yaml').readAsStringSync(),
      originalPubspec,
    );
    expect(File('${app.path}/lib/main.dart').readAsStringSync(), originalMain);
  });

  group('registries', () {
    test('help lists every registered command and installable package', () {
      final help = nimvelloHelpText();
      for (final command in nimvelloCommands) {
        expect(help, contains(command.usage));
        expect(help, contains(command.summary));
      }
      for (final name in nimvelloPackageCatalog.keys) {
        expect(help, contains(name));
      }
    });

    test('`nimvello help` prints the registry-driven help', () async {
      final result = await Process.run(Platform.resolvedExecutable, <String>[
        'bin/nimvello_cli.dart',
        'help',
      ]);
      expect(result.exitCode, 0, reason: result.stderr.toString());
      expect(result.stdout.toString(), nimvelloHelpText());
    });

    test('every installable package carries docs metadata', () {
      for (final package in nimvelloPackageCatalog.values) {
        expect(package.summary, isNotEmpty, reason: package.name);
        expect(package.wiring, isNotEmpty, reason: package.name);
        expect(package.docs, startsWith('docs/packages/'));
      }
    });

    test('nimvello_flutter_ui notes do not claim components are unshipped', () {
      final notes = nimvelloPackageCatalog['nimvello_flutter_ui']!.notes.join(
        '\n',
      );
      expect(notes, isNot(contains('not shipped')));
      expect(notes, contains('docs/packages/ui.md'));
    });
  });

  group('toolchain baseline', () {
    test('parseDartVersion reads Platform.version', () {
      expect(
        parseDartVersion('3.13.7 (stable) (Tue Oct 20 2026) on "linux_x64"'),
        '3.13.7',
      );
      expect(parseDartVersion('unknown'), isNull);
    });

    test('parseFlutterVersion finds the version line anywhere in output', () {
      expect(
        parseFlutterVersion('Flutter 3.47.9 • channel stable\nTools • Dart'),
        '3.47.9',
      );
      expect(
        parseFlutterVersion('notice\nFlutter 3.47.0-1.2.pre • channel beta'),
        '3.47.0',
      );
      expect(parseFlutterVersion('Dart SDK version: 3.13.7'), isNull);
    });

    test('versionAtLeast compares numerically, not lexically', () {
      expect(versionAtLeast('3.47.0', '3.47.0'), isTrue);
      expect(versionAtLeast('3.47.9', '3.47.0'), isTrue);
      expect(versionAtLeast('3.100.0', '3.47.0'), isTrue);
      expect(versionAtLeast('4.0.0', '3.47.0'), isTrue);
      expect(versionAtLeast('3.46.12', '3.47.0'), isFalse);
      expect(versionAtLeast('3.9.9', '3.13.0'), isFalse);
      expect(versionAtLeast('garbage', '3.13.0'), isFalse);
    });

    test('generated apps declare the baseline SDK constraints', () {
      final source = File('bin/nimvello_cli.dart').readAsStringSync();
      expect(source, contains(r'sdk: ^$nimvelloMinDartVersion'));
      expect(source, contains(r"flutter: '>=$nimvelloMinFlutterVersion'"));
    });
  });

  group('doctor', () {
    test('accepts desktop readiness package usage across lib', () {
      final root = Directory('../../examples/desktop_readiness');
      final pubspec = File('${root.path}/pubspec.yaml').readAsStringSync();
      final files = Directory('${root.path}/lib')
          .listSync(recursive: true)
          .whereType<File>()
          .where((file) => file.path.endsWith('.dart'))
          .map((file) => file.readAsStringSync())
          .toList();
      final main = File('${root.path}/lib/main.dart').readAsStringSync();
      expect(
        doctorPackageWarnings(
          pubspec,
          mainContent: main,
          libDartContents: files,
        ),
        isEmpty,
      );
    });

    test('scans split wiring and still reports missing packages', () {
      const pubspec = '''
dependencies:
  nimvello_db: ^0.1.0
  nimvello_offline: ^0.1.0
  nimvello_desktop: ^0.1.0
  nimvello_local_notifications: ^0.1.0
  nimvello_fcm: ^0.1.0
''';
      const main = 'void main() => startApp();';
      final warnings = doctorPackageWarnings(
        pubspec,
        mainContent: main,
        libDartContents: [
          main,
          '''
void startApp() {
  Nimvello.boot(plugins: [NimvelloDbPlugin.fromSchema(schema)]);
  DesktopCoordinator();
  LocalNotificationsAdapter();
  ToggleConnectivitySource();
  // FcmAdapter(); Firebase.initializeApp();
}
''',
        ],
      ).join('\n');
      expect(warnings, contains('FcmAdapter() is not wired'));
      expect(warnings, contains('Firebase.initializeApp()'));
      expect(warnings, isNot(contains('nimvello_db is declared')));
      expect(warnings, isNot(contains('nimvello_offline is declared')));
      expect(warnings, isNot(contains('nimvello_desktop is declared')));
      expect(
        warnings,
        isNot(contains('nimvello_local_notifications is declared')),
      );
    });

    test(
      'reports missing adapters, database access and incompatible constraints',
      () {
        final warnings = doctorPackageWarnings('''
dependencies:
  nimvello: ^0.1.0
  nimvello_notifications: ^0.1.0
  nimvello_offline: ^0.1.0
  nimvello_db: ^2.0.0
''');
        expect(warnings.join('\n'), isNot(contains('nimvello_notifications')));
        expect(warnings.join('\n'), contains('nimvello_db constraint'));
        expect(
          doctorPackageWarnings('dependencies:\n  nimvello_offline: ^0.1.0\n')
              .join('\n'),
          contains('nimvello install nimvello_db'),
        );
      },
    );

    test('reports unwired plugins and adapters, ignoring comments', () {
      final warnings = doctorPackageWarnings(
        '''
dependencies:
  nimvello_db: ^0.1.0
  nimvello_fcm: ^0.1.0
  nimvello_local_notifications: ^0.1.0
  nimvello_desktop: ^0.1.0
''',
        mainContent: '''
// DesktopCoordinator()
void main() => Nimvello.boot(plugins: [/* NimvelloDbPlugin() */]);
// pushAdapter: FcmAdapter()
''',
      );
      final output = warnings.join('\n');
      expect(output, contains('nimvello_db is declared'));
      expect(output, contains('FcmAdapter() is not wired'));
      expect(output, contains('LocalNotificationsAdapter() is not wired'));
      expect(output, contains('DesktopCoordinator'));
    });

    test('accepts configured plugins and both notification adapters', () {
      final warnings = doctorPackageWarnings(
        '''
dependencies:
  nimvello: ^0.1.0
  nimvello_notifications: ^0.1.0
  nimvello_env: ^0.1.0
  nimvello_db: ^0.1.0
  nimvello_offline: ^0.1.0
  nimvello_fcm: ^0.1.0
  nimvello_local_notifications: ^0.1.0
  nimvello_desktop: ^0.1.0
''',
        mainContent: '''
void main() {
  final desktop = DesktopCoordinator();
  Firebase.initializeApp();
  Nimvello.boot(plugins: [
    NimvelloDbPlugin(databaseName: 'app'),
    NimvelloOfflinePlugin(),
    NimvelloNotificationsPlugin(),
    LocalNotificationsAdapter(),
    FcmAdapter(),
  ]);
}
''',
      );
      expect(warnings, isEmpty);
    });

    test('warns about an adapter that no plugin uses', () {
      final warnings = doctorPackageWarnings(
        'dependencies:\n  nimvello_local_notifications: ^0.1.0\n',
        mainContent:
            'void main() => Nimvello.boot(plugins: '
            '[LocalNotificationsAdapter()]);\n',
      );
      expect(
        warnings.join('\n'),
        contains('nimvello install nimvello_notifications'),
      );
    });

    Future<ProcessResult> runDoctor(String workingDirectory) {
      final packageRoot = Directory.current.path;
      return Process.run(Platform.resolvedExecutable, <String>[
        '$packageRoot/bin/nimvello_cli.dart',
        'doctor',
      ], workingDirectory: workingDirectory);
    }

    test('doctor scans the desktop readiness example', () async {
      final result = await runDoctor(
        Directory('../../examples/desktop_readiness').absolute.path,
      );
      expect(result.exitCode, 0, reason: result.stderr.toString());
      final output = result.stdout.toString();
      expect(output, isNot(contains('is declared but')));
    });

    test(
      'doctor prints package diagnostics and missing platform files',
      () async {
        final app = Directory.systemTemp.createTempSync(
          'nimvello_doctor_packages_',
        );
        addTearDown(() => app.deleteSync(recursive: true));
        File('${app.path}/pubspec.yaml').writeAsStringSync('''
name: demo
dependencies:
  nimvello: ^0.1.0
  nimvello_fcm: ^0.1.0
''');
        Directory('${app.path}/lib').createSync();
        Directory('${app.path}/android').createSync();
        File('${app.path}/lib/main.dart')
            .writeAsStringSync('void main() => Nimvello.boot();');
        final result = await runDoctor(app.path);
        expect(result.exitCode, 0);
        expect(result.stdout.toString(), contains('FcmAdapter()'));
        expect(result.stdout.toString(), contains('google-services.json'));
        expect(result.stdout.toString(), contains('finished with warnings'));
      },
    );

    test(
      'passes in a valid Nimvello project and reports the passing checks',
      () async {
        final temp = Directory.systemTemp.createTempSync(
          'nimvello_cli_doctor_ok_',
        );
        addTearDown(() {
          if (temp.existsSync()) temp.deleteSync(recursive: true);
        });

        final app = Directory('${temp.path}/app')..createSync();
        File('${app.path}/pubspec.yaml').writeAsStringSync('''name: demo
dependencies:
  flutter:
    sdk: flutter
  nimvello: ^0.1.0
''');
        Directory('${app.path}/lib').createSync();
        File('${app.path}/lib/main.dart').writeAsStringSync('''
Future<void> main() async {
  await Nimvello.boot(config: config);
}
''');

        final result = await runDoctor(app.path);
        expect(result.exitCode, 0, reason: result.stderr.toString());
        final output = result.stdout.toString();
        expect(
          output,
          contains('pubspec.yaml declares a `nimvello` dependency'),
        );
        expect(output, contains('lib/main.dart calls Nimvello.boot()'));
        expect(output, contains('Dart:'));
        expect(output, contains('(required >=$nimvelloMinDartVersion)'));
        expect(output, contains('Flutter:'));
        expect(output, contains('(required >=$nimvelloMinFlutterVersion)'));
      },
    );

    // Puts a fake `flutter` first on PATH so doctor sees [versionOutput]
    // instead of the real SDK. POSIX shell script — skipped on Windows.
    Future<ProcessResult> runDoctorWithFakeFlutter(String versionOutput) async {
      final temp = Directory.systemTemp.createTempSync(
        'nimvello_cli_doctor_toolchain_',
      );
      addTearDown(() {
        if (temp.existsSync()) temp.deleteSync(recursive: true);
      });
      final app = Directory('${temp.path}/app')..createSync();
      File('${app.path}/pubspec.yaml').writeAsStringSync('''name: demo
dependencies:
  nimvello: ^0.1.0
''');
      Directory('${app.path}/lib').createSync();
      File('${app.path}/lib/main.dart').writeAsStringSync('''
Future<void> main() async {
  await Nimvello.boot(config: config);
}
''');
      final bin = Directory('${temp.path}/bin')..createSync();
      final fake = File('${bin.path}/flutter')
        ..writeAsStringSync("#!/bin/sh\ncat <<'EOF'\n$versionOutput\nEOF\n");
      final chmod = await Process.run('chmod', <String>['+x', fake.path]);
      expect(chmod.exitCode, 0, reason: chmod.stderr.toString());

      return Process.run(
        Platform.resolvedExecutable,
        <String>['${Directory.current.path}/bin/nimvello_cli.dart', 'doctor'],
        workingDirectory: app.path,
        environment: <String, String>{
          'PATH': '${bin.path}:${Platform.environment['PATH']}',
        },
      );
    }

    test('warns with the required and detected version when Flutter is below '
        'the baseline', () async {
      final result = await runDoctorWithFakeFlutter(
        'Flutter 3.44.9 • channel stable • https://example.invalid/flutter',
      );
      expect(result.exitCode, 0, reason: result.stderr.toString());
      final output = result.stdout.toString();
      expect(
        output,
        contains(
          '⚠ Flutter: 3.44.9 is below the required '
          '>=$nimvelloMinFlutterVersion',
        ),
      );
      expect(output, contains('flutter upgrade'));
      expect(output, contains('finished with warnings'));
    }, testOn: '!windows');

    test(
      'accepts a Flutter version at the baseline even after a leading notice',
      () async {
        final result = await runDoctorWithFakeFlutter(
          'A notice line printed before the version.\n'
          'Flutter $nimvelloMinFlutterVersion • channel stable',
        );
        expect(result.exitCode, 0, reason: result.stderr.toString());
        final output = result.stdout.toString();
        expect(
          output,
          contains(
            '✓ Flutter: $nimvelloMinFlutterVersion '
            '(required >=$nimvelloMinFlutterVersion)',
          ),
        );
        expect(output, contains('all checks passed'));
      },
      testOn: '!windows',
    );

    test('warns about the Linux build tools that are missing', () async {
      final temp = Directory.systemTemp.createTempSync(
        'nimvello_doctor_linux_',
      );
      addTearDown(() => temp.deleteSync(recursive: true));
      File('${temp.path}/pubspec.yaml')
          .writeAsStringSync('name: demo\ndependencies:\n  nimvello: ^0.1.0\n');
      Directory('${temp.path}/linux').createSync();
      final bin = Directory('${temp.path}/bin')..createSync();
      // Every tool is there, but not the libsecret headers.
      for (final (tool, script) in [
        ('clang++', 'exit 0'),
        ('cmake', 'exit 0'),
        ('ninja', 'exit 0'),
        ('pkg-config', '[ "\$2" != libsecret-1 ]'),
        ('flutter', 'exit 1'),
      ]) {
        File('${bin.path}/$tool').writeAsStringSync('#!/bin/sh\n$script\n');
        await Process.run('chmod', ['+x', '${bin.path}/$tool']);
      }

      final result = await Process.run(
        Platform.resolvedExecutable,
        ['${Directory.current.path}/bin/nimvello_cli.dart', 'doctor'],
        workingDirectory: temp.path,
        environment: {'PATH': '${bin.path}:${Platform.environment['PATH']}'},
      );

      expect(
        result.stdout,
        contains('Linux build tools not found: libsecret-1.'),
      );
    }, testOn: 'linux');

    test('fails loudly when there is no pubspec.yaml or nimvello is not a dependency', () async {
      final temp = Directory.systemTemp.createTempSync(
        'nimvello_cli_doctor_no_pubspec_',
      );
      addTearDown(() {
        if (temp.existsSync()) temp.deleteSync(recursive: true);
      });
      final noPubspecDir = Directory('${temp.path}/no_pubspec')..createSync();

      final noPubspecResult = await runDoctor(noPubspecDir.path);
      // `_fail` always sets `exitCode = 64` — assert the exact contract,
      // not just "some failure code".
      expect(noPubspecResult.exitCode, 64);
      expect(
        noPubspecResult.stdout.toString() + noPubspecResult.stderr.toString(),
        contains('No pubspec.yaml'),
      );

      final notNimvelloDir = Directory('${temp.path}/not_nimvello')
        ..createSync();
      File('${notNimvelloDir.path}/pubspec.yaml')
          .writeAsStringSync('''name: demo
dependencies:
  flutter:
    sdk: flutter
''');

      final notNimvelloResult = await runDoctor(notNimvelloDir.path);
      expect(notNimvelloResult.exitCode, 64);
      expect(
        notNimvelloResult.stdout.toString() +
            notNimvelloResult.stderr.toString(),
        contains('Not a Nimvello project'),
      );
    });

    test(
      'warns when a declared plugin package is not wired into Nimvello.boot()',
      () async {
        final temp = Directory.systemTemp.createTempSync(
          'nimvello_cli_doctor_unwired_',
        );
        addTearDown(() {
          if (temp.existsSync()) temp.deleteSync(recursive: true);
        });

        final app = Directory('${temp.path}/app')..createSync();
        File('${app.path}/pubspec.yaml').writeAsStringSync('''name: demo
dependencies:
  flutter:
    sdk: flutter
  nimvello: ^0.1.0
  nimvello_offline: ^0.1.0
''');
        Directory('${app.path}/lib').createSync();
        File('${app.path}/lib/main.dart').writeAsStringSync('''
Future<void> main() async {
  await Nimvello.boot(config: config);
}
''');

        final result = await runDoctor(app.path);
        expect(result.exitCode, 0, reason: result.stderr.toString());
        final output = result.stdout.toString();
        expect(output, contains('nimvello_offline'));
        expect(output, contains('NimvelloOfflinePlugin()'));
        expect(output, contains('not wired'));
      },
    );

    test('still warns declared-but-not-wired when the plugin expr only '
        'appears in a comment in main.dart', () async {
      final temp = Directory.systemTemp.createTempSync(
        'nimvello_cli_doctor_commented_plugin_',
      );
      addTearDown(() {
        if (temp.existsSync()) temp.deleteSync(recursive: true);
      });

      final app = Directory('${temp.path}/app')..createSync();
      File('${app.path}/pubspec.yaml').writeAsStringSync('''name: demo
dependencies:
  flutter:
    sdk: flutter
  nimvello: ^0.1.0
  nimvello_offline: ^0.1.0
''');
      Directory('${app.path}/lib').createSync();
      File('${app.path}/lib/main.dart').writeAsStringSync('''
// TODO: wire NimvelloOfflinePlugin() into Nimvello.boot() below.
Future<void> main() async {
  await Nimvello.boot(config: config);
}
''');

      final result = await runDoctor(app.path);
      expect(result.exitCode, 0, reason: result.stderr.toString());
      final output = result.stdout.toString();
      expect(output, contains('nimvello_offline'));
      expect(output, contains('not wired'));
    });

    test('recognizes a Nimvello project when dependencies: has a trailing '
        'inline comment', () async {
      final temp = Directory.systemTemp.createTempSync(
        'nimvello_cli_doctor_dep_comment_',
      );
      addTearDown(() {
        if (temp.existsSync()) temp.deleteSync(recursive: true);
      });

      final app = Directory('${temp.path}/app')..createSync();
      File('${app.path}/pubspec.yaml').writeAsStringSync('''name: demo
dependencies: # runtime deps
  flutter:
    sdk: flutter
  nimvello: ^0.1.0
''');
      Directory('${app.path}/lib').createSync();
      File('${app.path}/lib/main.dart').writeAsStringSync('''
Future<void> main() async {
  await Nimvello.boot(config: config);
}
''');

      final result = await runDoctor(app.path);
      expect(result.exitCode, 0, reason: result.stderr.toString());
      expect(
        result.stdout.toString(),
        contains('pubspec.yaml declares a `nimvello` dependency'),
      );
    });
  });

  test('main() reports a clean message (not a raw stack trace) when a command '
      'throws an unexpected, non-_CliExit exception', () async {
    // `nimvello new <name>` calls `Directory(name).createSync(recursive:
    // true)`. If a plain *file* already exists at that exact path, the OS
    // refuses to create a directory there and Dart surfaces a
    // FileSystemException — a real, uncontrived exception that isn't
    // routed through `_fail`/`_CliExit`, so it should land in main()'s
    // `catch (error)` branch.
    final temp = Directory.systemTemp.createTempSync(
      'nimvello_cli_unexpected_error_',
    );
    addTearDown(() {
      if (temp.existsSync()) temp.deleteSync(recursive: true);
    });

    File('${temp.path}/app').writeAsStringSync('not a directory');

    final packageRoot = Directory.current.path;
    final result = await Process.run(Platform.resolvedExecutable, <String>[
      '$packageRoot/bin/nimvello_cli.dart',
      'new',
      'app',
      ..._appFilesOnly,
    ], workingDirectory: temp.path);

    final combined = result.stdout.toString() + result.stderr.toString();
    expect(result.exitCode, 1);
    expect(combined, contains('An unexpected error occurred'));
    // No raw Dart stack trace should leak to the user.
    expect(combined, isNot(contains('Unhandled exception')));
    expect(combined, isNot(contains('#0 ')));
  });
}
