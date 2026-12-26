/// Golden tests of the commands that write files. They pin what the CLI does
/// today, so that a refactor of `bin/` can show that nothing changed.
///
/// Each scenario has one file in `test/goldens/`. It holds, for every command,
/// the exit code, stdout, stderr and the full content of each file that the
/// command added or changed, and at the end the whole tree with content hashes.
///
/// Regenerate after an intended change, then review the diff:
///
///     UPDATE_GOLDENS=1 dart test test/golden_test.dart
///
/// No Flutter and no network are used: `flutter` and `dart` on the PATH of the
/// CLI are shell scripts. Known bugs are left unpinned (see `unpinned`).
@TestOn('!windows')
library;

import 'dart:convert';
import 'dart:io';

import 'package:nimvello_cli/nimvello_cli.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

final _update = Platform.environment['UPDATE_GOLDENS'] == '1';
final _package = Directory.current.path;
final _goldens = p.join(_package, 'test', 'goldens');

late Directory _shared;

/// The CLI compiled once. It runs outside the checkout, so new apps get hosted
/// dependencies wherever the checkout is.
late String _kernel;

/// A new app with no platform folders, copied by the scenarios that need one.
late String _freshApp;

const _quiet = ['--no-platforms', '--no-pub-get'];

/// Records the call and succeeds. `create` writes the files that `new` and
/// `make:pwa` edit, as `flutter create` would.
const _flutterStub = r'''#!/bin/sh
echo "flutter $*" >> "$STUB_LOG"
[ "$1" = create ] || exit 0
res=android/app/src/main/res
[ -f README.md ] || printf '# app\n\nA new Flutter project.\n' > README.md
mkdir -p android/app/src/main $res/values $res/values-night $res/drawable $res/drawable-v21
mkdir -p ios/Runner/Base.lproj ios/Runner/Assets.xcassets macos/Runner web
printf '<manifest xmlns:android="http://schemas.android.com/apk/res/android">\n    <application android:label="app"/>\n</manifest>\n' > android/app/src/main/AndroidManifest.xml
for f in $res/drawable/launch_background.xml $res/drawable-v21/launch_background.xml; do
  printf '<layer-list>\n    <item android:drawable="@android:color/white" />\n</layer-list>\n' > $f
done
for f in $res/values/styles.xml $res/values-night/styles.xml; do
  printf '<resources>\n    <style name="LaunchTheme" parent="@android:style/Theme.Light.NoTitleBar">\n        <item name="android:windowBackground">@drawable/launch_background</item>\n    </style>\n</resources>\n' > $f
done
printf '<document>\n    <color key="backgroundColor" red="1" green="1" blue="1" alpha="1" colorSpace="custom" customColorSpace="sRGB"/>\n</document>\n' > ios/Runner/Base.lproj/LaunchScreen.storyboard
for b in DebugProfile Release; do
  printf '<plist>\n<dict>\n</dict>\n</plist>\n' > macos/Runner/$b.entitlements
done
printf '<!DOCTYPE html>\n<html>\n<head>\n  <title>app</title>\n</head>\n<body>\n  <script src="flutter_bootstrap.js" async></script>\n</body>\n</html>\n' > web/index.html
mkdir -p linux/runner
printf 'add_executable(${BINARY_NAME} "main.cc")\n\ntarget_link_libraries(${BINARY_NAME} PRIVATE flutter)\n' > linux/runner/CMakeLists.txt
printf '{\n    "name": "app",\n    "short_name": "app",\n    "background_color": "#0175C2",\n    "theme_color": "#0175C2",\n    "description": "A new Flutter project."\n}\n' > web/manifest.json
''';

const _failingStub = '''#!/bin/sh
echo "no network" >&2
exit 69
''';

void main() {
  setUpAll(() async {
    _shared = Directory.systemTemp.createTempSync('nimvello_golden_');
    _kernel = p.join(_shared.path, 'kernel', 'nimvello.dill');
    Directory(p.dirname(_kernel)).createSync();
    final compiled = await Process.run(Platform.resolvedExecutable, [
      'compile',
      'kernel',
      p.join(_package, 'bin', 'nimvello_cli.dart'),
      '-o',
      _kernel,
    ]);
    expect(compiled.exitCode, 0, reason: '${compiled.stderr}');
    final seed = _Scenario('seed', fresh: false);
    await seed.run(['new', 'app', ..._quiet]);
    _freshApp = p.join(seed.root, 'app');
    expect(File(p.join(_freshApp, 'pubspec.yaml')).existsSync(), isTrue);
  });

  tearDownAll(() => _shared.deleteSync(recursive: true));

  final names = <String>{};

  /// One test, and one golden file. With [fresh], the commands run in a new
  /// app; otherwise in an empty directory.
  void golden(
    String name,
    Future<void> Function(_Scenario s) body, {
    bool fresh = true,
  }) {
    names.add(name);
    test(name, () async {
      final scenario = _Scenario(name, fresh: fresh);
      await body(scenario);
      scenario.check();
    }, timeout: const Timeout(Duration(minutes: 3)));
  }

  group('new', () {
    golden('new', fresh: false, (s) async {
      await s.run(['new', 'app', ..._quiet]);
      // The same app again is refused.
      await s.run(['new', 'app', ..._quiet]);
    });
    golden('new_with_users', fresh: false, (s) async {
      await s.run(['new', 'app', '--with-users', ..._quiet]);
    });
    golden('new_platforms', fresh: false, (s) async {
      await s.run(['new', 'app', '--platforms=android,ios,web,macos,linux']);
    });
    golden('new_pub_get_fails', fresh: false, (s) async {
      s.stub(_failingStub);
      await s.run(['new', 'app', '--no-platforms']);
    });
    golden('new_refusals', fresh: false, (s) async {
      await s.run(['new']);
      await s.run(['new', 'material', ..._quiet]);
      await s.run(['new', 'app', '--platforms=web', '--no-platforms']);
      await s.run(['new', 'app', '--platforms=Web']);
    });
    golden('new_over_project', fresh: false, (s) async {
      s.write('app/pubspec.yaml', 'name: mine\n');
      s.write('app/lib/main.dart', '// mine\n');
      s.write('app/AGENTS.md', '# My rules\n');
      s.write('app/README.md', '# My app\n');
      await s.run(['new', 'app', ..._quiet]);
      await s.run(['new', 'app', '--force', ..._quiet]);
    });
    // Run from the checkout, `new` writes path dependencies.
    golden('new_from_checkout', fresh: false, (s) async {
      await s.run(['new', 'app', ..._quiet], fromSource: true);
    });
  });

  group('make:module', () {
    golden('module_plain', (s) async {
      await s.run(['make:module', 'blog_posts']);
      await s.run(['make:module', 'blog_posts']);
    });
    golden('module_form', (s) async {
      await s.run(['make:module', 'posts', '--form']);
    });
    golden('module_form_added_later', (s) async {
      await s.run(['make:module', 'posts']);
      await s.run(['make:module', 'posts', '--form']);
    });
    golden('module_crud', (s) async {
      await s.run(['make:module', 'posts', '--crud']);
      await s.run(['make:module', 'posts', '--crud']);
    });
    golden('module_crud_fields', (s) async {
      await s.run([
        'make:module',
        'posts',
        'title',
        'body:text:nullable',
        'price:number',
        'count:integer',
        'done:bool',
        'due_on:date',
        '--crud',
      ]);
    });
    golden('module_crud_added_later', (s) async {
      await s.run(['make:module', 'posts']);
      await s.run(['make:module', 'posts', '--crud']);
    });
    golden('module_full', (s) async {
      await s.run(['make:module', 'posts', '--full']);
      await s.run(['make:module', 'posts']);
    });
    golden('module_full_form', (s) async {
      await s.run(['make:module', 'posts', '--full', '--form']);
    });
    golden('module_full_crud', (s) async {
      await s.run(['make:module', 'posts', '--full', '--crud']);
    });
    golden('module_full_crud_form', (s) async {
      await s.run(['make:module', 'posts', '--full', '--crud', '--form']);
    });
    golden('module_offline', (s) async {
      await s.run(['make:module', 'notes', '--offline']);
      await s.run(['make:module', 'notes', '--offline']);
    });
    golden('module_offline_fields', (s) async {
      await s.run([
        'make:module',
        'notes',
        'title',
        'pages:integer',
        'price:number:nullable',
        'done:bool',
        'due_on:date',
        'body:text:nullable',
        '--offline',
      ]);
    });
    golden('module_without_translations', (s) async {
      s.delete('lang/en.json');
      await s.run(['make:module', 'posts', '--crud']);
    });
    golden('module_second_language', (s) async {
      await s.run(['make:lang', 'bn']);
      await s.run(['make:module', 'posts', '--crud']);
    });
    golden('module_kept_files', (s) async {
      await s.run(['make:module', 'posts']);
      s.append('lib/app/modules/posts/posts_model.dart', '// mine\n');
      s.append(
        'lib/app/modules/posts/pages/posts_index_page.dart',
        '// mine\n',
      );
      await s.run(['make:module', 'posts', '--form']);
    });
    golden('module_crud_customised_controller', (s) async {
      await s.run(['make:module', 'posts']);
      s.append('lib/app/modules/posts/posts_controller.dart', '// mine\n');
      // Known bug: the module is kept, but lang/en.json is rewritten.
      s.unpinned.add('lang/en.json');
      await s.run(['make:module', 'posts', '--crud']);
    });
    golden('module_crud_customised_routes', (s) async {
      await s.run(['make:module', 'posts']);
      s.append('lib/app/modules/posts/posts_module.dart', '// mine\n');
      s.delete('lib/app/modules/posts/pages/posts_index_page.dart');
      await s.run(['make:module', 'posts', '--crud']);
    });
    golden('module_crud_customised_app', (s) async {
      s.replace(
        'lib/app/routes/app_router.dart',
        '// nimvello:crud-routes',
        '// my routes',
      );
      s.replace('pubspec.yaml', RegExp(r'  nimvello_flutter_ui: .*\n'), '');
      await s.run(['make:module', 'posts', '--crud']);
    });
    golden('module_refusals', (s) async {
      await s.run(['make:module']);
      await s.run(['make:module', 'posts', '--nope']);
      await s.run(['make:module', 'posts', '--json']);
      await s.run(['make:module', 'posts', 'title']);
      await s.run(['make:module', 'posts', 'title:nope', '--crud']);
      await s.run(['make:module', 'posts', '--offline', '--full']);
      await s.run(['make:module', 'order', '--offline']);
      await s.run(['make:module', 'posts']);
      await s.run(['make:module', 'posts', 'title', '--crud']);
      await s.run(['make:module', 'posts', '--offline']);
      await s.run(['make:module', 'posts', '--full']);
    });
    golden('module_outside_app', fresh: false, (s) async {
      await s.run(['make:module', 'posts', '--offline']);
      await s.run(['make:module', 'posts', '--crud']);
    });
  });

  group('make:notifications and install:push', () {
    golden('notifications', (s) async {
      await s.run(['make:notifications']);
      await s.run(['make:notifications']);
    });
    golden('notifications_customised', (s) async {
      await s.run(['make:notifications']);
      s.append(
        'lib/app/modules/notifications/pages/notifications_page.dart',
        '// mine\n',
      );
      s.append('.ai/notifications.md', 'mine\n');
      await s.run(['make:notifications']);
      await s.run(['make:notifications', '--force']);
      await s.run(['make:notifications', '--nope']);
    });
    golden('install_push_fcm', (s) async {
      await s.run(['install:push', '--fcm']);
      s.append('web/firebase-messaging-sw.js', '// mine\n');
      await s.run(['install:push', '--fcm']);
      await s.run(['install:push', '--fcm', '--force']);
    });
    golden('install_push_local', (s) async {
      await s.run(['install:push', '--local']);
      await s.run(['install:push']);
      await s.run(['install:push', '--fcm', '--local']);
    });
  });

  group('make:theme', () {
    golden('theme', (s) async {
      // A new app has a theme, which is not overwritten.
      await s.run(['make:theme']);
      await s.run(['make:theme', '--force']);
      await s.run([
        'make:theme',
        '--preset=meadow',
        '--font',
        r"My $'Font",
        '--force',
      ]);
      await s.run(['make:theme', '--preset=nope', '--force']);
      s.delete('lib/resources/theme/app_theme.dart');
      await s.run(['make:theme', '--preset', 'corporate']);
    });
  });

  group('make:pwa', () {
    golden('pwa_refusals', fresh: false, (s) async {
      await s.run(['make:pwa']);
      s.write('pubspec.yaml', 'description: no name\n');
      await s.run(['make:pwa']);
      s.write('pubspec.yaml', 'name: app\n');
      await s.run(['make:pwa']);
    });
    golden('pwa', fresh: false, (s) async {
      await s.run(['new', 'app', '--platforms=web', '--no-pub-get']);
      await s.run(['make:pwa'], directory: 'app');
      await s.run(['make:pwa'], directory: 'app');
    });
    golden('pwa_customised', (s) async {
      s.write('web/manifest.json', '{"name": "Mine"}\n');
      s.write('web/service_worker.js', '// mine\n');
      s.write('web/index.html', '<html><body>mine</body></html>\n');
      await s.run(['make:pwa']);
      await s.run(['make:pwa', '--force']);
    });
    golden('pwa_partial_web', (s) async {
      s.write('web/.keep', '');
      await s.run(['make:pwa']);
      s.write('web/index.html', '<html></html>\n');
      await s.run(['make:pwa']);
    });
  });

  group('make:agents', () {
    golden('agents', (s) async {
      await s.run(['make:agents']);
      s.delete('AGENTS.md');
      await s.run(['make:agents']);
      s.write('AGENTS.md', '# My rules\n\nKeep them.');
      await s.run(['make:agents']);
      s.write(
        'AGENTS.md',
        'before\n$nimvelloAgentsStartMarker\nstale\n'
            '$nimvelloAgentsEndMarker\nafter\n',
      );
      await s.run(['make:agents']);
    });
  });

  group('install', () {
    // nimvello comes from a path, so every package can be installed.
    void fromPath(_Scenario s) => s.replace(
      'pubspec.yaml',
      RegExp(r'  nimvello: .*\n'),
      '  nimvello:\n    path: ../packages/nimvello\n',
    );

    for (final name in nimvelloPackageCatalog.keys) {
      golden('install_$name', (s) async {
        fromPath(s);
        await s.run(['install', name, '--no-pub-get']);
        await s.run(['install', name, '--no-pub-get']);
      });
    }
    golden('install_hosted', (s) async {
      for (final name in nimvelloPackageCatalog.keys) {
        await s.run(['install', name, '--no-pub-get']);
      }
    });
    golden('install_from_git', (s) async {
      s.replace(
        'pubspec.yaml',
        RegExp(r'  nimvello: .*\n'),
        '  nimvello:\n    git:\n'
            '      url: https://example.com/nimvello.git\n'
            '      ref: main\n      path: packages/nimvello\n',
      );
      await s.run(['install', 'nimvello_offline', '--no-pub-get']);
      await s.run(['install', 'nimvello_db', '--no-pub-get']);
    });
    golden('install_no_wire', (s) async {
      fromPath(s);
      await s.run(['install', 'nimvello_db', '--no-wire', '--no-pub-get']);
    });
    golden('install_customised_main', (s) async {
      fromPath(s);
      s.write('lib/main.dart', 'void main() {}\n');
      await s.run(['install', 'nimvello_db', '--no-pub-get']);
      s.delete('lib/main.dart');
      await s.run(['install', 'nimvello_env', '--no-pub-get']);
    });
    golden('install_pub_get', (s) async {
      fromPath(s);
      s.write('web/index.html', '');
      // What `pub get` would leave behind, for the web database files.
      s.write(
        '.dart_tool/package_config.json',
        '{"packages": [{"name": "drift", "rootUri": "drift"}]}',
      );
      s.write('.dart_tool/drift/drift_worker.js', '// worker\n');
      s.write('.dart_tool/drift/extension/devtools/build/sqlite3.wasm', 'wasm');
      await s.run(['install', 'nimvello_db']);
    });
    golden('install_pub_get_fails', (s) async {
      fromPath(s);
      s.stub(_failingStub);
      await s.run(['install', 'nimvello_db']);
    });
    golden('install_refusals', (s) async {
      await s.run(['install']);
      await s.run(['install', 'nope']);
      await s.run(['install', 'nimvello_db', 'nimvello_env']);
      await s.run(['install', 'nimvello_db', '--nope']);
      s.delete('pubspec.yaml');
      await s.run(['install', 'nimvello_db']);
    });
  });

  group('other generators', () {
    golden('auth', (s) async {
      await s.run(['make:auth']);
      await s.run(['make:auth', '--sanctum']);
    });
    golden('auth_with_users', fresh: false, (s) async {
      await s.run(['new', 'app', '--with-users', ..._quiet]);
      await s.run(['make:auth'], directory: 'app');
    });
    golden('auth_customised_router', (s) async {
      s.write('lib/app/routes/app_router.dart', '// mine\n');
      await s.run(['make:auth']);
    });
    golden('lang', (s) async {
      await s.run(['make:lang', 'bn']);
      await s.run(['make:lang', 'bn']);
      s.replace('lib/main.dart', RegExp(r'locales: \[.*\],'), '');
      await s.run(['make:lang', 'pt_BR']);
      await s.run(['make:lang', 'Nope']);
      s.delete('lang/en.json');
      await s.run(['make:lang', 'fr']);
    });
    golden('database_files', (s) async {
      await s.run(['make:repository', 'audit_log']);
      await s.run(['make:repository', 'audit_log']);
      await s.run(['make:migration', 'add_body']);
      await s.run(['install', 'nimvello_db', '--no-pub-get']);
      await s.run(['make:migration', 'add_body']);
      await s.run(['make:migration', 'add_title']);
    });
  });

  test('every golden file has a scenario', () {
    final files = [
      for (final file in Directory(_goldens).listSync())
        p.basenameWithoutExtension(file.path),
    ];
    expect(files.toSet().difference(names), isEmpty);
  });
}

/// A directory in which a scenario runs commands, and the record of them.
class _Scenario {
  _Scenario(this.name, {required bool fresh}) {
    // Resolved, because the CLI prints resolved paths.
    root = (Directory(
      p.join(_shared.path, 'run', name),
    )..createSync(recursive: true)).resolveSymbolicLinksSync();
    _bin = Directory(p.join(_shared.path, 'bin', name))
      ..createSync(recursive: true);
    stub(_flutterStub);
    if (fresh) {
      for (final entry in Directory(_freshApp).listSync(recursive: true)) {
        if (entry is! File) continue;
        final target = File(
          p.join(root, p.relative(entry.path, from: _freshApp)),
        )..parent.createSync(recursive: true);
        entry.copySync(target.path);
      }
    }
  }

  final String name;
  late final String root;
  late final Directory _bin;
  final _record = StringBuffer();

  /// Files that are left out because what happens to them is a known bug.
  final unpinned = <String>{};

  File _file(String path) => File(p.join(root, path));

  void write(String path, String content) => _file(path)
    ..parent.createSync(recursive: true)
    ..writeAsStringSync(content);

  void append(String path, String content) =>
      _file(path).writeAsStringSync(content, mode: FileMode.append);

  void delete(String path) => _file(path).deleteSync();

  /// A customisation that must apply, so that it cannot silently stop working.
  void replace(String path, Pattern from, String to) {
    final content = _file(path).readAsStringSync();
    expect(content, contains(from), reason: '$path to customise');
    write(path, content.replaceFirst(from, to));
  }

  /// Puts [script] on the PATH of the CLI as `flutter` and as `dart`.
  void stub(String script) {
    for (final tool in ['flutter', 'dart']) {
      final file = File(p.join(_bin.path, tool))
        ..writeAsStringSync(script.replaceAll('flutter \$*', '$tool \$*'));
      Process.runSync('chmod', ['+x', file.path]);
    }
  }

  Future<void> run(
    List<String> arguments, {
    String directory = '.',
    bool fromSource = false,
  }) async {
    final before = _snapshot();
    final log = File(p.join(_bin.path, 'log'));
    if (log.existsSync()) log.deleteSync();
    final result = await Process.run(
      Platform.resolvedExecutable,
      [
        fromSource ? p.join(_package, 'bin', 'nimvello_cli.dart') : _kernel,
        ...arguments,
      ],
      workingDirectory: p.normalize(p.join(root, directory)),
      environment: {'PATH': '${_bin.path}:/usr/bin:/bin', 'STUB_LOG': log.path},
      stdoutEncoding: utf8,
      stderrEncoding: utf8,
    );
    final after = _snapshot();

    _record.writeln(
      '\$ nimvello ${arguments.join(' ')}'
      '${directory == '.' ? '' : '  (in $directory)'}',
    );
    _record.writeln('exit: ${result.exitCode}');
    _block('stdout', _normalize('${result.stdout}'));
    _block('stderr', _normalize('${result.stderr}'));
    if (log.existsSync()) _block('tools', log.readAsStringSync());
    for (final path in {...before.keys, ...after.keys}.toList()..sort()) {
      if (unpinned.contains(path) || before[path] == after[path]) continue;
      final content = after[path];
      if (content == null) {
        _record.writeln('--- removed $path');
        continue;
      }
      _block(
        '${before.containsKey(path) ? 'changed' : 'added'} $path',
        content,
      );
    }
    _record.writeln();
  }

  void _block(String title, String content) {
    if (content.isEmpty) return;
    _record.writeln('--- $title');
    _record.write(content);
    if (!content.endsWith('\n')) _record.writeln(r'\ no newline at end');
  }

  /// The normalised content of every file, by its path in the scenario.
  Map<String, String> _snapshot() {
    final files = <String, String>{};
    for (final entry in Directory(root).listSync(recursive: true)) {
      if (entry is! File || p.basename(entry.path) == 'pubspec.lock') continue;
      final path = p.posix.joinAll(p.split(p.relative(entry.path, from: root)));
      final bytes = entry.readAsBytesSync();
      String content;
      try {
        content = _normalize(utf8.decode(bytes));
      } on FormatException {
        content = 'binary ${_hash(bytes)}\n';
      }
      files[path] = content;
    }
    return files;
  }

  /// Replaces what differs between machines and releases.
  String _normalize(String text) {
    final checkout = p.dirname(_package);
    var result = text
        .replaceAll(root, '<root>')
        .replaceAll(
          p.relative(checkout, from: p.join(root, 'app')),
          '<packages>',
        );
    for (final (value, placeholder) in [
      (nimvelloPackageConstraint, '<nimvello-constraint>'),
      (nimvelloCliVersion, '<cli-version>'),
      (nimvelloMinDartVersion, '<min-dart>'),
      (nimvelloMinFlutterVersion, '<min-flutter>'),
    ]) {
      result = result.replaceAll(value, placeholder);
    }
    return result;
  }

  void check() {
    final files = _snapshot();
    _record.writeln('=== tree');
    for (final path in files.keys.toList()..sort()) {
      if (unpinned.contains(path)) {
        _record.writeln('(not pinned)      $path');
      } else {
        _record.writeln('${_hash(utf8.encode(files[path]!))}  $path');
      }
    }
    final golden = File(p.join(_goldens, '$name.txt'));
    final actual = _record.toString();
    if (_update) {
      golden.writeAsStringSync(actual);
      return;
    }
    expect(golden.existsSync(), isTrue, reason: 'No golden for $name');
    expect(
      actual,
      golden.readAsStringSync(),
      reason:
          'The CLI behaves differently. If that is intended, run '
          'UPDATE_GOLDENS=1 dart test test/golden_test.dart',
    );
  }
}

/// 64-bit FNV-1a, which needs no package.
String _hash(List<int> bytes) {
  var hash = 0xcbf29ce484222325;
  for (final byte in bytes) {
    hash = (hash ^ byte) * 0x100000001b3;
  }
  return (hash >>> 32).toRadixString(16).padLeft(8, '0') +
      (hash & 0xffffffff).toRadixString(16).padLeft(8, '0');
}
