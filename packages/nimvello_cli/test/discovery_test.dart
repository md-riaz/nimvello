import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:nimvello_cli/nimvello_cli.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

/// Creates a project whose package config resolves [packages] (name → root).
Directory _project(Map<String, String> packages) {
  final dir = Directory.systemTemp.createTempSync('nimvello_cli_discovery_');
  addTearDown(() => dir.deleteSync(recursive: true));
  File(p.join(dir.path, 'pubspec.yaml')).writeAsStringSync('name: sample\n');
  File(p.join(dir.path, '.dart_tool', 'package_config.json'))
    ..createSync(recursive: true)
    ..writeAsStringSync(
      jsonEncode({
        'configVersion': 2,
        'packages': [
          for (final entry in packages.entries)
            {
              'name': entry.key,
              'rootUri': Uri.directory(entry.value).toString(),
              'packageUri': 'lib/',
            },
        ],
      }),
    );
  return dir;
}

/// The package root, independent of the working directory (other test files
/// in this process change it).
final _cliRoot = p.dirname(
  p.dirname(
    Isolate.resolvePackageUriSync(
      Uri.parse('package:nimvello_cli/nimvello_cli.dart'),
    )!.toFilePath(),
  ),
);
final _repoPackages = p.dirname(_cliRoot);

Directory _realProject() => _project({
  'nimvello': p.join(_repoPackages, 'nimvello'),
  'nimvello_flutter_ui': p.join(_repoPackages, 'nimvello_flutter_ui'),
});

/// A stand-in `nimvello_flutter_ui` at another version with a different API.
String _fakeUi({Object? guidance}) {
  final dir = Directory.systemTemp.createTempSync('nimvello_ui_fake_');
  addTearDown(() => dir.deleteSync(recursive: true));
  File(p.join(dir.path, 'pubspec.yaml'))
      .writeAsStringSync('name: nimvello_flutter_ui\nversion: 9.9.9\n');
  File(p.join(dir.path, 'components.json')).writeAsStringSync(
    jsonEncode({
      'layers': [
        {
          'layer': 1,
          'title': 'Fake',
          'components': [
            {
              'name': 'NimvelloButton',
              'file': 'src/button.dart',
              'guidance': ?guidance,
            },
          ],
        },
      ],
    }),
  );
  File(p.join(dir.path, 'lib', 'src', 'button.dart'))
    ..createSync(recursive: true)
    ..writeAsStringSync('''
/// A button from another version.
class NimvelloButton {
  /// The text.
  final String caption;

  const NimvelloButton({required this.caption});
}
''');
  return dir.path;
}

Future<ProcessResult> _cli(Directory cwd, List<String> args) => Process.run(
  Platform.resolvedExecutable,
  [p.join(_cliRoot, 'bin', 'nimvello_cli.dart'), ...args],
  workingDirectory: cwd.path,
  stdoutEncoding: utf8,
  stderrEncoding: utf8,
);

Map<String, Object?> _json(ProcessResult result) =>
    jsonDecode(result.stdout as String) as Map<String, Object?>;

void main() {
  group('source scanner', () {
    test('reads constructor parameters, defaults, and field docs', () {
      final d = scanDeclaration('''
/// A thing.
///
/// More detail, with a brace } and a quote ' in the comment.
@immutable
class Thing<T> extends Base {
  /// The label.
  final String label;

  /// Items, keyed.
  final Map<String, List<T>> items;
  final void Function(T value, {bool force})? onChanged;
  static const fallback = Thing(label: 'x');

  const Thing({
    super.key,
    required this.label,
    this.items = const {},
    this.onChanged,
    @Deprecated('use label') String? title = 'a, b',
  });

  Thing.named(int count, [String note = '']) : this(label: '\$count\${note}');
  Thing._private() : this(label: '');

  /// Builds one.
  static Future<T?> show<T>(BuildContext context, {bool modal = true}) async {
    return null;
  }

  Widget build() => Thing(label: label);
}
''', 'Thing')!;
      expect(d.kind, 'class');
      expect(d.summary, 'A thing.');
      expect(d.constructors.map((c) => c.name), ['Thing', 'Thing.named']);

      final main = d.constructors.first;
      expect(main.isConst, isTrue);
      expect(main.parameters.map((x) => x.name), [
        'key',
        'label',
        'items',
        'onChanged',
        'title',
      ]);
      final label = main.parameters[1];
      expect(label.type, 'String');
      expect(label.isRequired, isTrue);
      expect(label.kind, 'named');
      expect(label.documentation, 'The label.');
      expect(main.parameters[0].type, 'Key?');
      expect(main.parameters[2].type, 'Map<String, List<T>>');
      expect(main.parameters[2].defaultValue, 'const {}');
      expect(main.parameters[3].type, 'void Function(T value, {bool force})?');
      expect(main.parameters[4].type, 'String?');
      expect(main.parameters[4].defaultValue, "'a, b'");

      final named = d.constructors.last;
      expect(named.parameters.map((x) => '${x.kind} ${x.type} ${x.name}'), [
        'positional int count',
        'optionalPositional String note',
      ]);

      expect(d.staticMethods.single.name, 'show');
      expect(d.staticMethods.single.returnType, 'Future<T?>');
      expect(d.staticMethods.single.documentation, 'Builds one.');
      expect(d.staticMethods.single.parameters.map((x) => x.name), [
        'context',
        'modal',
      ]);
    });

    test('reads enums, extensions, functions, and typedefs', () {
      const source = '''
/// Sizes.
enum Size {
  /// Small, compact.
  small,
  large(2);

  const Size([this.scale = 1]);
  final int scale;
}

/// Helpers.
extension Tokens on BuildContext {
  /// The tokens.
  int get tokens => 1;
  int _hidden() => 2;
}

/// Builds a theme.
ThemeData buildTheme({required Brightness brightness, String? font}) {
  return ThemeData();
}

/// A callback.
typedef Callback = void Function(int);
''';
      final size = scanDeclaration(source, 'Size')!;
      expect(size.kind, 'enum');
      expect(size.values.map((v) => v.name), ['small', 'large']);
      expect(size.values.first.documentation, 'Small, compact.');

      final tokens = scanDeclaration(source, 'Tokens')!;
      expect(tokens.kind, 'extension');
      expect(tokens.on, 'BuildContext');
      expect(tokens.members, ['tokens']);

      final build = scanDeclaration(source, 'buildTheme')!;
      expect(build.kind, 'function');
      expect(build.signature!.returnType, 'ThemeData');
      expect(build.signature!.parameters.map((x) => x.name), [
        'brightness',
        'font',
      ]);

      expect(scanDeclaration(source, 'Callback')!.kind, 'typedef');
      expect(scanDeclaration(source, 'Missing'), isNull);
    });
  });

  group('installed nimvello_flutter_ui', () {
    test(
      'curated guidance covers the shipped shell, table, and form surfaces',
      () {
        final catalog = NimvelloUiCatalog.load(
          NimvelloProject.find(_realProject().path),
        );
        for (final name in [
          'AdaptiveShell',
          'ResponsiveDataTable',
          'SearchField',
          'ExpansionSection',
        ]) {
          final component = catalog.find(name);
          expect(component.guidance.keys, [
            'keyboard',
            'labels',
            'themeOverrides',
          ]);
          for (final notes in component.guidance.values) {
            expect(notes, isNotEmpty, reason: name);
            expect(notes.every((note) => note.trim().isNotEmpty), isTrue);
          }
          expect(catalog.detail(component)['guidance'], component.guidance);
          expect(
            catalog.detail(component, full: false)['guidance'],
            component.guidance,
          );
        }
        expect(
          catalog.detail(catalog.find('ThemePreset')),
          isNot(contains('guidance')),
        );
      },
    );

    test('malformed guidance is an invalid registry', () {
      for (final guidance in [
        'not a map',
        {'keyboard': 'not a list'},
        {
          'keyboard': [1],
        },
      ]) {
        final project = _project({
          'nimvello_flutter_ui': _fakeUi(guidance: guidance),
        });
        expect(
          () => NimvelloUiCatalog.load(NimvelloProject.find(project.path)),
          throwsA(
            isA<NimvelloCliError>().having(
              (error) => error.code,
              'code',
              NimvelloErrorCode.invalidRegistry,
            ),
          ),
        );
      }
    });

    test('every registered component is described with typed parameters', () {
      final project = NimvelloProject.find(_realProject().path);
      final catalog = NimvelloUiCatalog.load(project);
      expect(catalog.components, isNotEmpty);
      for (final component in catalog.components) {
        final d = catalog.declaration(component);
        final signatures = [
          ...d.constructors,
          ...d.staticMethods,
          if (d.signature != null) d.signature!,
        ];
        for (final signature in signatures) {
          for (final parameter in signature.parameters) {
            expect(parameter.name, isNotEmpty);
          }
        }
        if (d.kind == 'enum') {
          expect(d.values, isNotEmpty, reason: component.name);
        }
        if (d.kind == 'class') {
          expect(
            d.constructors.isNotEmpty || d.staticMethods.isNotEmpty,
            isTrue,
            reason: component.name,
          );
        }
      }
    });

    test('find ignores case and the Nimvello prefix, and suggests', () {
      final catalog = NimvelloUiCatalog.load(
        NimvelloProject.find(_realProject().path),
      );
      expect(catalog.find('responsivedatatable').name, 'ResponsiveDataTable');
      expect(catalog.find('themePreset').name, 'ThemePreset');
      expect(
        () => catalog.find('NimvelloDatTable'),
        throwsA(
          isA<NimvelloCliError>()
              .having((e) => e.code, 'code', NimvelloErrorCode.unknownComponent)
              .having(
                (e) => e.suggestions.map((s) => s.name),
                'suggestions',
                contains('ResponsiveDataTable'),
              ),
        ),
      );
    });

    test('search ranks names over descriptions and covers every kind', () {
      final catalog = NimvelloUiCatalog.load(
        NimvelloProject.find(_realProject().path),
      );
      final table = nimvelloSearch('data-table', catalog: catalog);
      expect(table.first.name, 'ResponsiveDataTable');
      expect(table.first.type, 'component');

      expect(
        nimvelloSearch('skelton', catalog: catalog).first.reason,
        'similar name',
      );
      expect(
        nimvelloSearch('offline').map((h) => '${h.type}:${h.name}'),
        containsAll(['package:nimvello_offline', 'docs:offline']),
      );
      expect(
        nimvelloSearch('doctor', types: {'command'}).single.name,
        'doctor',
      );
      expect(nimvelloSearch('zzzz', catalog: catalog), isEmpty);
    });
  });

  group('project resolution', () {
    test('no pubspec means no project', () {
      final dir = Directory.systemTemp.createTempSync('nimvello_cli_none_');
      addTearDown(() => dir.deleteSync(recursive: true));
      expect(NimvelloProject.find(dir.path), isNull);
      expect(
        () => NimvelloUiCatalog.load(null),
        throwsA(
          isA<NimvelloCliError>().having(
            (e) => e.code,
            'code',
            NimvelloErrorCode.projectRequired,
          ),
        ),
      );
    });

    test(
      'an unresolved project and a missing package have their own codes',
      () {
        final dir = Directory.systemTemp.createTempSync('nimvello_cli_unres_');
        addTearDown(() => dir.deleteSync(recursive: true));
        File(p.join(dir.path, 'pubspec.yaml')).writeAsStringSync('name: x\n');
        expect(
          () => NimvelloProject.find(dir.path),
          throwsA(
            isA<NimvelloCliError>().having(
              (e) => e.code,
              'code',
              NimvelloErrorCode.projectRequired,
            ),
          ),
        );

        final withoutUi = NimvelloProject.find(
          _project({'nimvello': p.join(_repoPackages, 'nimvello')}).path,
        );
        expect(
          () => NimvelloUiCatalog.load(withoutUi),
          throwsA(
            isA<NimvelloCliError>().having(
              (e) => e.code,
              'code',
              NimvelloErrorCode.packageNotInstalled,
            ),
          ),
        );
      },
    );

    test('found from a subdirectory; reports only Nimvello packages', () {
      final dir = _project({
        'nimvello_flutter_ui': p.join(_repoPackages, 'nimvello_flutter_ui'),
        'nimvello_sample_app': p.join(_repoPackages, 'nimvello_cli'),
        'path': p.join(_repoPackages, 'nimvello_cli'),
      });
      final nested = Directory(p.join(dir.path, 'lib', 'src'))
        ..createSync(recursive: true);
      final project = NimvelloProject.find(nested.path)!;
      expect(p.equals(project.root, dir.path), isTrue);
      expect(project.nimvelloVersions.keys, ['nimvello_flutter_ui']);
      expect(project.nimvelloVersions['nimvello_flutter_ui'], isNotNull);
    });
  });

  group('registries', () {
    test('template ids are unique and searchable', () {
      final ids = nimvelloTemplates.map((t) => t.id).toList();
      expect(ids.toSet().length, ids.length);
      expect(ids.length, 7);
      expect(
        nimvelloSearch('crud-list', types: {'template'}).first.name,
        'crud-list',
      );
      expect(
        nimvelloSearch('crud-list').any((h) => h.type == 'template'),
        isTrue,
      );
      expect((nimvelloManifest()['templates'] as List).length, ids.length);
    });
    test('ids, codes, and output types are unique', () {
      final topics = nimvelloDocsTopics.map((t) => t.id).toList();
      expect(topics.toSet().length, topics.length);
      final codes = NimvelloErrorCode.all.map((e) => e.code).toList();
      expect(codes.toSet().length, codes.length);
      expect(codes.every((c) => c.startsWith('ERR_')), isTrue);
      expect(nimvelloOutputTypes.toSet().length, nimvelloOutputTypes.length);
    });

    test('every command that claims JSON documents the flag', () {
      for (final command in nimvelloCommands) {
        expect(
          command.arguments.contains('--json'),
          command.json,
          reason: command.name,
        );
      }
    });
  });

  group('managed AGENTS.md section', () {
    test('is created, appended, replaced in place, and detected as stale', () {
      final fresh = upsertNimvelloAgentsSection('');
      expect(fresh, startsWith('# AGENTS.md\n'));
      expect(nimvelloAgentsSectionIsStale(fresh), isFalse);
      expect(upsertNimvelloAgentsSection(fresh), fresh);

      const mine = '# Rules\n\nKeep my notes.\n';
      final appended = upsertNimvelloAgentsSection(mine);
      expect(appended, startsWith(mine));
      expect(appended, contains(nimvelloAgentsStartMarker));

      final old =
          '$mine\n$nimvelloAgentsStartMarker\nold text\n'
          '$nimvelloAgentsEndMarker\n\n## After\n';
      expect(nimvelloAgentsSectionIsStale(old), isTrue);
      final refreshed = upsertNimvelloAgentsSection(old);
      expect(refreshed, startsWith(mine));
      expect(refreshed, endsWith('\n\n## After\n'));
      expect(refreshed, isNot(contains('old text')));
      expect(nimvelloAgentsSectionIsStale(refreshed), isFalse);
      expect(nimvelloAgentsSectionIsStale(mine), isFalse);
    });

    test('names only commands that exist', () {
      final names = nimvelloCommands.map((c) => c.name).toSet();
      final mentioned = RegExp(r'nimvello_cli ([a-z:]+)')
          .allMatches(nimvelloAgentsSection())
          .map((m) => m.group(1)!);
      expect(mentioned, isNotEmpty);
      expect(names, containsAll(mentioned));
    });
  });

  group('commands', () {
    test('templates preview, generate, and protect existing files', () async {
      final dir = Directory.systemTemp.createTempSync('nimvello_template_');
      addTearDown(() => dir.deleteSync(recursive: true));
      final template = nimvelloTemplates.first;
      final file = File(p.join(dir.path, template.file));
      final list = await _cli(dir, ['template', '--json']);
      expect(((_json(list)['data'] as Map)['templates'] as List).length, 7);
      final search = await _cli(dir, [
        'search',
        template.id,
        '--type=template',
        '--json',
      ]);
      expect(
        (((_json(search)['data'] as Map)['results'] as List).first
            as Map)['type'],
        'template',
      );
      final preview = await _cli(dir, [
        'template',
        template.id,
        '--dry-run',
        '--json',
      ]);
      expect((_json(preview)['data'] as Map)['id'], template.id);
      expect(file.existsSync(), isFalse);
      final created = await _cli(dir, ['template', template.id, '--json']);
      expect(created.exitCode, 0);
      expect(file.existsSync(), isTrue);
      file.writeAsStringSync('keep');
      final conflict = await _cli(dir, ['template', template.id, '--json']);
      expect(conflict.exitCode, 64);
      expect(_json(conflict)['code'], 'ERR_TEMPLATE_CONFLICT');
      expect(file.readAsStringSync(), 'keep');
      expect(
        (await _cli(dir, ['template', template.id, '--force'])).exitCode,
        0,
      );
      expect(file.readAsStringSync(), template.source);
      final unknown = await _cli(dir, ['template', 'missing', '--json']);
      expect(_json(unknown)['code'], 'ERR_UNKNOWN_TEMPLATE');
    });
    test(
      'component renders installed guidance in human and JSON formats',
      () async {
        final guidance = {
          'keyboard': ['Installed-version keyboard note'],
          'labels': ['Installed-version label note'],
          'themeOverrides': ['Installed-version theme note'],
        };
        final project = _project({
          'nimvello_flutter_ui': _fakeUi(guidance: guidance),
        });
        for (final detail in ['brief', 'full']) {
          final json = await _cli(project, [
            'component',
            'NimvelloButton',
            '--detail',
            detail,
            '--json',
          ]);
          expect(json.exitCode, 0, reason: json.stderr.toString());
          expect((_json(json)['data'] as Map)['guidance'], guidance);
          final human = await _cli(project, [
            'component',
            'NimvelloButton',
            '--detail',
            detail,
          ]);
          expect(human.exitCode, 0, reason: human.stderr.toString());
          for (final entry in guidance.entries) {
            expect(human.stdout, contains('Guidance (${entry.key}):'));
            expect(human.stdout, contains(entry.value.single));
          }
        }
      },
    );

    test('component --json answers from the installed version', () async {
      final real = await _cli(_realProject(), [
        'component',
        'ThemePreset',
        '--json',
      ]);
      expect(real.exitCode, 0, reason: real.stderr.toString());
      final envelope = _json(real);
      expect(envelope['apiVersion'], nimvelloApiVersion);
      expect(envelope['type'], 'component.detail');
      final data = envelope['data'] as Map;
      expect(
        data['import'],
        "import 'package:nimvello_flutter_ui/nimvello_flutter_ui.dart';",
      );
      final parameters =
          ((data['constructors'] as List).first as Map)['parameters'] as List;
      expect(parameters.map((x) => (x as Map)['name']), contains('seedColor'));
      final answeredBy = (envelope['meta'] as Map)['answeredBy'] as Map;
      expect(answeredBy['cli'], nimvelloCliVersion);
      expect(answeredBy['project'], isTrue);
      expect(
        (answeredBy['packages'] as Map).keys,
        contains('nimvello_flutter_ui'),
      );

      final fake = await _cli(_project({'nimvello_flutter_ui': _fakeUi()}), [
        'component',
        'NimvelloButton',
        '--detail',
        'brief',
        '--json',
      ]);
      final fakeEnvelope = _json(fake);
      final fakeData = fakeEnvelope['data'] as Map;
      expect(
        (((fakeData['constructors'] as List).first as Map)['parameters']
                as List)
            .map((x) => (x as Map)['name']),
        ['caption'],
      );
      expect(fakeData.containsKey('documentation'), isFalse);
      expect(fakeData.containsKey('guidance'), isFalse);
      expect(
        (((fakeEnvelope['meta'] as Map)['answeredBy'] as Map)['packages']
            as Map)['nimvello_flutter_ui'],
        '9.9.9',
      );
    });

    test('errors carry a stable code and exit 64', () async {
      final project = _realProject();
      final unknown = await _cli(project, ['component', 'Nope', '--json']);
      expect(unknown.exitCode, 64);
      expect(_json(unknown)['code'], 'ERR_UNKNOWN_COMPONENT');

      final typo = await _cli(project, ['docs', 'archtecture', '--json']);
      expect(_json(typo)['code'], 'ERR_UNKNOWN_DOCS_TOPIC');
      expect(
        ((_json(typo)['suggestions'] as List).first as Map)['name'],
        'architecture',
      );

      final option = await _cli(project, ['search', 'x', '--nope', '--json']);
      expect(_json(option)['code'], 'ERR_INVALID_ARGUMENT');

      final command = await _cli(project, ['serch', '--json']);
      expect(command.exitCode, 64);
      expect(_json(command)['code'], 'ERR_UNKNOWN_COMMAND');
      expect(
        ((_json(command)['suggestions'] as List).first as Map)['name'],
        'search',
      );

      final outside = Directory.systemTemp.createTempSync('nimvello_cli_out_');
      addTearDown(() => outside.deleteSync(recursive: true));
      final noProject = await _cli(outside, ['component', '--json']);
      expect(_json(noProject)['code'], 'ERR_PROJECT_REQUIRED');

      final plain = await _cli(project, ['component', 'NimvelloDatTable']);
      expect(plain.exitCode, 64);
      expect(plain.stdout, isEmpty);
      expect(plain.stderr, contains('Did you mean: ResponsiveDataTable'));
    });

    test(
      'docs serves the installed page, or says it is not installed',
      () async {
        final installed = await _cli(_realProject(), [
          'docs',
          'architecture',
          '--json',
        ]);
        final data = _json(installed)['data'] as Map;
        expect(data['installed'], isTrue);
        expect(
          data['content'],
          File(p.join(_repoPackages, '..', 'docs', 'architecture.md'))
              .readAsStringSync(),
        );

        final hosted = await _cli(
          _project({'nimvello_flutter_ui': _fakeUi()}),
          ['docs', 'architecture'],
        );
        expect(hosted.exitCode, 0);
        expect(hosted.stdout, contains('not part of the installed packages'));
        expect(
          hosted.stdout,
          contains('https://md-riaz.github.io/nimvello/architecture/'),
        );

        final bundledCli = Directory.systemTemp.createTempSync(
          'nimvello_docs_',
        );
        addTearDown(() => bundledCli.deleteSync(recursive: true));
        File(p.join(bundledCli.path, 'doc', 'architecture.md'))
          ..createSync(recursive: true)
          ..writeAsStringSync('# Bundled architecture\n');
        final bundledProject = _project({'nimvello_cli': bundledCli.path});
        final bundled = await _cli(bundledProject, [
          'docs',
          'architecture',
          '--json',
        ]);
        expect(
          (_json(bundled)['data'] as Map)['content'],
          '# Bundled architecture\n',
        );

        final list = await _cli(Directory.systemTemp, ['docs', '--json']);
        expect(
          ((_json(list)['data'] as Map)['topics'] as List).length,
          nimvelloDocsTopics.length,
        );
      },
    );

    test('search and manifest work outside a project', () async {
      final outside = Directory.systemTemp.createTempSync('nimvello_cli_out_');
      addTearDown(() => outside.deleteSync(recursive: true));

      final search = await _cli(outside, ['search', 'offline', '--json']);
      expect(search.exitCode, 0, reason: search.stderr.toString());
      final data = _json(search)['data'] as Map;
      expect(data['componentsSearched'], isFalse);
      expect(data['results'], isNotEmpty);

      final onlyComponents = await _cli(outside, [
        'search',
        'button',
        '--type=component',
        '--json',
      ]);
      expect(_json(onlyComponents)['code'], 'ERR_PROJECT_REQUIRED');

      final manifest = await _cli(outside, ['manifest', '--json']);
      final m = _json(manifest)['data'] as Map;
      expect((m['counts'] as Map)['components'], isNull);
      expect(
        (m['commands'] as List).map((c) => (c as Map)['name']),
        nimvelloCommands.map((c) => c.name),
      );
      expect(
        (m['errorCodes'] as List).map((e) => (e as Map)['code']),
        NimvelloErrorCode.all.map((e) => e.code),
      );
      expect(
        ((_json(manifest)['meta'] as Map)['answeredBy'] as Map)['project'],
        isFalse,
      );
    });

    test('new writes AGENTS.md and a nimvello_cli dev dependency', () async {
      final dir = Directory.systemTemp.createTempSync('nimvello_cli_new_');
      addTearDown(() => dir.deleteSync(recursive: true));
      final result = await _cli(dir, [
        'new',
        'shop',
        '--no-platforms',
        '--no-pub-get',
      ]);
      expect(result.exitCode, 0, reason: result.stderr.toString());

      final app = p.join(dir.path, 'shop');
      final main = File(p.join(app, 'lib', 'main.dart')).readAsStringSync();
      expect(main, contains('return MaterialApp('));
      expect(main, contains('feedback: const MaterialFeedback()'));
      final theme = File(
        p.join(app, 'lib', 'resources', 'theme', 'app_theme.dart'),
      ).readAsStringSync();
      expect(theme, isNot(contains('NimvelloTheme')));
      final agents = File(p.join(app, 'AGENTS.md')).readAsStringSync();
      expect(nimvelloAgentsSectionIsStale(agents), isFalse);
      expect(agents, contains(nimvelloAgentsStartMarker));

      final pubspec = File(p.join(app, 'pubspec.yaml')).readAsStringSync();
      final dev = pubspec.substring(pubspec.indexOf('dev_dependencies:'));
      final cliPath = RegExp(r'nimvello_cli:\n    path: (\S+)')
          .firstMatch(dev)!
          .group(1)!;
      expect(
        File(p.join(app, cliPath, 'bin', 'nimvello_cli.dart')).existsSync(),
        isTrue,
      );
    });

    test('make:agents keeps the rest of AGENTS.md', () async {
      final dir = Directory.systemTemp.createTempSync('nimvello_cli_agents_');
      addTearDown(() => dir.deleteSync(recursive: true));
      final file = File(p.join(dir.path, 'AGENTS.md'))
        ..writeAsStringSync('# Mine\n');

      expect((await _cli(dir, ['make:agents'])).exitCode, 0);
      final first = file.readAsStringSync();
      expect(first, startsWith('# Mine\n'));
      expect(first, contains(nimvelloAgentsStartMarker));

      final again = await _cli(dir, ['make:agents']);
      expect(again.stdout, contains('already up to date'));
      expect(file.readAsStringSync(), first);
    });
  });
}
