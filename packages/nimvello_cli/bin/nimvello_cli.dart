import 'dart:convert';
import 'dart:io';

import 'package:nimvello_cli/nimvello_cli.dart';
import 'package:path/path.dart' as p;
import 'package:yaml/yaml.dart';

import 'auth_starter.dart';
import 'module_fields.dart';
import 'offline_module.dart';
import 'users_starter.dart';

Future<void> main(List<String> arguments) async {
  if (arguments.isEmpty || ['help', '--help', '-h'].contains(arguments.first)) {
    _printHelp();
    return;
  }

  if (arguments.skip(1).any((arg) => arg == '--help' || arg == '-h')) {
    final commands = nimvelloCommands.where((c) => c.name == arguments.first);
    if (commands.isNotEmpty) {
      final command = commands.first;
      stdout.writeln('${command.usage}\n${command.summary}');
      return;
    }
  }

  // `_fail` sets `exitCode` and throws `_CliExit` to abort the current command.
  // Catch it here so the process exits with that code instead of crashing with
  // an uncaught-exception stack trace.
  try {
    switch (arguments.first) {
      case 'list':
        _printHelp();
      case 'make:migration':
        _makeDatabaseFile(arguments.skip(1).toList(), migration: true);
      case 'make:repository':
        _makeDatabaseFile(arguments.skip(1).toList(), migration: false);
      case 'new':
        await _new(arguments.skip(1).toList());
      case 'make:module':
        _makeModule(arguments.skip(1).toList());
      case 'make:auth':
        _makeAuth(arguments.skip(1).toList());
      case 'make:theme':
        _makeTheme(arguments.skip(1).toList());
      case 'make:lang':
        _makeLang(arguments.skip(1).toList());
      case 'make:notifications':
        _makeNotifications(arguments.skip(1).toList());
      case 'make:pwa':
        _makePwa(arguments.skip(1).toList());
      case 'install:push':
        _installPush(arguments.skip(1).toList());
      case 'install':
        _install(arguments.skip(1).toList());
      case 'doctor':
        _doctor();
      case 'make:agents':
        _makeAgents();
      case 'search':
        _search(_Args(arguments.skip(1)));
      case 'template':
        _template(_Args(arguments.skip(1)));
      case 'component':
        _component(_Args(arguments.skip(1)));
      case 'docs':
        _docs(_Args(arguments.skip(1)));
      case 'manifest':
        _manifest(_Args(arguments.skip(1)));
      case 'mcp':
        await _mcp(_Args(arguments.skip(1)));
      default:
        throw NimvelloCliError(
          NimvelloErrorCode.unknownCommand,
          'Unknown command: ${arguments.first}',
          suggestions: suggestNames(
            arguments.first,
            nimvelloCommands.map((c) => c.name),
          ),
        );
    }
  } on NimvelloCliError catch (error) {
    _reportError(error, json: arguments.contains('--json'));
  } on _CliExit {
    // Message already printed by `_fail`; `exitCode` is already set.
  } catch (error) {
    // Any other failure (e.g. a FileSystemException while scaffolding) should
    // surface as a clean message and non-zero exit, not a raw stack trace.
    stderr.writeln('An unexpected error occurred: $error');
    exitCode = 1;
  }
}

/// Prints a coded failure: a JSON envelope on stdout under `--json`,
/// otherwise the message and suggestions on stderr. Exits with 64.
void _reportError(NimvelloCliError error, {required bool json}) {
  exitCode = 64;
  if (json) {
    _printJson(nimvelloErrorEnvelope(error));
    return;
  }
  stderr.writeln(error.message);
  if (error.suggestions.isNotEmpty) {
    stderr.writeln(
      'Did you mean: ${error.suggestions.map((s) => s.name).join(', ')}?',
    );
  }
}

void _printJson(Object? value) {
  stdout.writeln(const JsonEncoder.withIndent('  ').convert(value));
}

/// Parsed arguments of a discovery command: positionals, boolean flags, and
/// `--name value` / `--name=value` options. Anything not declared is
/// rejected with `ERR_INVALID_ARGUMENT`.
class _Args {
  _Args(Iterable<String> raw) : _raw = raw.toList();

  final List<String> _raw;
  final List<String> positional = [];
  final Set<String> _flags = {};
  final Map<String, String> _options = {};

  bool get json => _flags.contains('json');
  bool flag(String name) => _flags.contains(name);
  String? option(String name) => _options[name];

  void parse({
    Set<String> flags = const {},
    Set<String> options = const {},
    int maxPositional = 1,
  }) {
    for (var i = 0; i < _raw.length; i++) {
      final arg = _raw[i];
      if (!arg.startsWith('--')) {
        positional.add(arg);
        continue;
      }
      final equals = arg.indexOf('=');
      final name = arg.substring(2, equals < 0 ? arg.length : equals);
      if (name == 'json' || flags.contains(name)) {
        if (equals >= 0) _invalid('--$name does not take a value.');
        _flags.add(name);
      } else if (options.contains(name)) {
        if (equals >= 0) {
          _options[name] = arg.substring(equals + 1);
        } else if (i + 1 < _raw.length) {
          _options[name] = _raw[++i];
        } else {
          _invalid('--$name needs a value.');
        }
      } else {
        _invalid('Unknown option: --$name');
      }
    }
    if (positional.length > maxPositional) {
      _invalid('Unexpected argument: ${positional[maxPositional]}');
    }
  }
}

Never _invalid(String message) =>
    throw NimvelloCliError(NimvelloErrorCode.invalidArgument, message);

void _makeAgents() {
  final file = File(p.join(Directory.current.path, 'AGENTS.md'));
  final existing = file.existsSync() ? file.readAsStringSync() : '';
  final updated = upsertNimvelloAgentsSection(existing);
  if (updated == existing) {
    stdout.writeln('AGENTS.md is already up to date.');
    return;
  }
  file.writeAsStringSync(updated);
  stdout.writeln(
    existing.isEmpty
        ? 'Created AGENTS.md with the Nimvello section.'
        : 'Updated the Nimvello section in AGENTS.md.',
  );
}

void _template(_Args args) {
  args.parse(flags: {'dry-run', 'force'});
  if (args.positional.isEmpty) {
    if (args.json) {
      _printJson(
        nimvelloEnvelope('template.list', {
          'templates': [for (final t in nimvelloTemplates) t.toJson()],
        }, null),
      );
    } else {
      for (final t in nimvelloTemplates) {
        stdout.writeln('${t.id}: ${t.description}');
      }
    }
    return;
  }
  final id = args.positional.single;
  final matches = nimvelloTemplates.where((t) => t.id == id);
  if (matches.isEmpty) {
    throw NimvelloCliError(
      NimvelloErrorCode.unknownTemplate,
      'Unknown template: $id',
    );
  }
  final template = matches.single;
  final dryRun = args.flag('dry-run');
  if (!dryRun) {
    if (FileSystemEntity.typeSync(template.file, followLinks: false) !=
            FileSystemEntityType.notFound &&
        !args.flag('force')) {
      throw NimvelloCliError(
        NimvelloErrorCode.templateConflict,
        '${template.file} already exists. Use --force to overwrite it.',
      );
    }
    _write(template.file, template.source);
  }
  if (args.json) {
    _printJson(
      nimvelloEnvelope('template.detail', {
        ...template.toJson(),
        'dryRun': dryRun,
      }, null),
    );
  } else {
    stdout.writeln('${dryRun ? 'Would create' : 'Created'} ${template.file}');
  }
}

void _makeTheme(List<String> arguments) {
  final args = _Args(arguments)
    ..parse(flags: {'force'}, options: {'preset', 'font'}, maxPositional: 0);
  final preset = args.option('preset') ?? 'aurora';
  if (!{'aurora', 'meadow', 'neutral', 'corporate'}.contains(preset)) {
    _invalid(
      'Unknown preset: $preset. Use aurora, meadow, neutral, or corporate.',
    );
  }
  final path = p.join('lib', 'resources', 'theme', 'app_theme.dart');
  if (File(path).existsSync() && !args.flag('force')) {
    _fail('$path already exists. Use --force to overwrite it.');
  }
  final font = args.option('font');
  final fontArgument = font == null
      ? ''
      : 'textTheme: ThemeData(fontFamily: ${jsonEncode(font).replaceAll(r'$', r'\$')}).textTheme';
  _write(path, '''import 'package:material_ui/material_ui.dart';
import 'package:nimvello_flutter_ui/nimvello_flutter_ui.dart';

class AppTheme {
  const AppTheme._();

  static ThemeData light() => ThemePreset.$preset.light($fontArgument);
  static ThemeData dark() => ThemePreset.$preset.dark($fontArgument);
}
''');
  stdout.writeln('Created $path');
}

void _makeLang(List<String> arguments) {
  final args = _Args(arguments)..parse();
  final locale = args.positional.firstOrNull ?? '';
  if (!RegExp(r'^[a-z]{2,3}(_[A-Z]{2})?$').hasMatch(locale)) {
    _fail('Give a language such as bn or pt_BR.');
  }
  final source = File(p.join('lang', 'en.json'));
  if (!source.existsSync()) {
    _fail(
      'There is no lang/en.json here. Set up an existing app as '
      'docs/localization.md says, then run this again.',
    );
  }
  final target = p.join('lang', '$locale.json');
  if (File(target).existsSync()) {
    stdout.writeln('Kept existing $target.');
  } else {
    source.copySync(target);
    stdout.writeln('Created $target. Translate its texts.');
  }

  final mainFile = File(p.join('lib', 'main.dart'));
  final main = _readIfExists(mainFile);
  final updated = addLocaleToConfig(main, locale);
  if (updated == null) {
    stdout.writeln(
      "Add '$locale' to `locales` in the NimvelloConfig of your app, for "
      "example `locales: ['en', '$locale'],`.",
    );
  } else if (updated != main) {
    mainFile.writeAsStringSync(updated);
    stdout.writeln("Added '$locale' to `locales` in ${mainFile.path}.");
  }
}

void _search(_Args args) {
  args.parse(options: {'type', 'limit'});
  if (args.positional.isEmpty) _invalid('Missing search query.');
  final query = args.positional.first;

  Set<String>? types;
  final type = args.option('type');
  if (type != null) {
    types = type.split(',').map((t) => t.trim()).toSet();
    final unknown = types.difference(nimvelloSearchTypes.toSet());
    if (unknown.isNotEmpty) {
      _invalid(
        'Unknown --type ${unknown.join(', ')}. '
        'Use one of: ${nimvelloSearchTypes.join(', ')}.',
      );
    }
  }
  final limit = int.tryParse(args.option('limit') ?? '10');
  if (limit == null || limit < 1) {
    _invalid('--limit must be a positive integer.');
  }

  // Components come from the installed nimvello_flutter_ui. Without it the other
  // kinds are still searched, and the output says components were left out.
  final project = NimvelloProject.find(Directory.current.path);
  NimvelloUiCatalog? catalog;
  String? componentsSkipped;
  try {
    catalog = NimvelloUiCatalog.load(project);
  } on NimvelloCliError catch (error) {
    if (error.code == NimvelloErrorCode.invalidRegistry ||
        (types != null && types.length == 1 && types.contains('component'))) {
      rethrow;
    }
    componentsSkipped = error.message;
  }

  final hits = nimvelloSearch(
    query,
    catalog: catalog,
    types: types,
    limit: limit,
  );
  if (args.json) {
    _printJson(
      nimvelloEnvelope('search.results', {
        'query': query,
        'componentsSearched': catalog != null,
        'results': [for (final hit in hits) hit.toJson()],
      }, project),
    );
    return;
  }
  if (hits.isEmpty) {
    stdout.writeln('No results for "$query".');
  } else {
    final width = hits
        .map((h) => h.name.length)
        .reduce((a, b) => a > b ? a : b);
    for (final hit in hits) {
      stdout.writeln(
        '${hit.type.padRight(9)}  ${hit.name.padRight(width)}  ${hit.summary}',
      );
    }
  }
  if (componentsSkipped != null &&
      (types == null || types.contains('component'))) {
    stdout.writeln('Components were not searched: $componentsSkipped');
  }
}

void _component(_Args args) {
  args.parse(flags: {'source'}, options: {'detail'});
  final detail = args.option('detail') ?? 'full';
  if (detail != 'brief' && detail != 'full') {
    _invalid('--detail must be brief or full.');
  }
  final project = NimvelloProject.find(Directory.current.path);
  final catalog = NimvelloUiCatalog.load(project);
  final version = catalog.package.version ?? 'unknown version';

  if (args.positional.isEmpty) {
    if (args.json) {
      _printJson(
        nimvelloEnvelope('component.list', {
          'components': [for (final c in catalog.components) catalog.brief(c)],
        }, project),
      );
      return;
    }
    stdout.writeln('nimvello_flutter_ui $version');
    String? category;
    for (final c in catalog.components) {
      if (c.category != category) {
        category = c.category;
        stdout.writeln('\n$category');
      }
      stdout.writeln('  ${c.name}');
    }
    return;
  }

  final component = catalog.find(args.positional.first);
  if (args.flag('source') && !args.json) {
    stdout.writeln(catalog.sourcePath(component));
    return;
  }
  final data = catalog.detail(component, full: detail == 'full');
  if (args.json) {
    _printJson(
      nimvelloEnvelope('component.detail', {
        ...data,
        if (args.flag('source')) 'sourcePath': catalog.sourcePath(component),
      }, project),
    );
    return;
  }

  final d = catalog.declaration(component);
  final out = StringBuffer()
    ..writeln('${component.name} (${d.kind}) — nimvello_flutter_ui $version')
    ..writeln(NimvelloUiCatalog.importLine)
    ..writeln('Category: ${component.category}')
    ..writeln()
    ..writeln(detail == 'full' ? d.documentation : d.summary);
  if (d.on != null) out.writeln('\nOn: ${d.on}');

  void writeSignature(DartSignature s) {
    final returns = s.returnType == null ? '' : ' → ${s.returnType}';
    out.writeln(
      '\n${s.isConst ? 'const ' : ''}${s.isFactory ? 'factory ' : ''}'
      '${s.name}()$returns',
    );
    for (final parameter in s.parameters) {
      final tags = [
        if (parameter.kind != 'named') parameter.kind,
        if (parameter.isRequired) 'required',
        if (parameter.defaultValue != null) 'default ${parameter.defaultValue}',
      ];
      out.writeln(
        '  ${parameter.name}: ${parameter.type ?? '?'}'
        '${tags.isEmpty ? '' : '  (${tags.join(', ')})'}',
      );
      if (detail == 'full' && parameter.documentation.isNotEmpty) {
        final text = parameter.documentation.replaceAll(RegExp(r'\s+'), ' ');
        out.writeln('      $text');
      }
    }
  }

  d.constructors.forEach(writeSignature);
  if (d.signature != null) writeSignature(d.signature!);
  if (d.staticMethods.isNotEmpty) {
    out.writeln('\nStatic methods:');
    d.staticMethods.forEach(writeSignature);
  }
  if (d.values.isNotEmpty) {
    out.writeln('\nValues:');
    for (final value in d.values) {
      final text = value.documentation.replaceAll(RegExp(r'\s+'), ' ');
      out.writeln(
        detail == 'full' && text.isNotEmpty
            ? '  ${value.name} — $text'
            : '  ${value.name}',
      );
    }
  }
  if (d.members.isNotEmpty) out.writeln('\nMembers: ${d.members.join(', ')}');
  stdout.write(out);
  for (final entry in component.guidance.entries) {
    stdout.writeln('\nGuidance (${entry.key}):');
    for (final note in entry.value) {
      stdout.writeln('  - $note');
    }
  }
}

void _docs(_Args args) {
  args.parse();
  final project = NimvelloProject.find(Directory.current.path);
  if (args.positional.isEmpty) {
    if (args.json) {
      _printJson(
        nimvelloEnvelope('docs.list', {
          'topics': [for (final t in nimvelloDocsTopics) t.toJson()],
        }, project),
      );
      return;
    }
    final width = nimvelloDocsTopics
        .map((t) => t.id.length)
        .reduce((a, b) => a > b ? a : b);
    for (final topic in nimvelloDocsTopics) {
      stdout.writeln('${topic.id.padRight(width)}  ${topic.title}');
    }
    return;
  }

  final id = args.positional.first;
  final topic = nimvelloDocsTopics.where((t) => t.id == id).firstOrNull;
  if (topic == null) {
    throw NimvelloCliError(
      NimvelloErrorCode.unknownDocsTopic,
      'No docs topic named $id',
      suggestions: suggestNames(id, nimvelloDocsTopics.map((t) => t.id)),
    );
  }
  if (project == null) {
    throw const NimvelloCliError(
      NimvelloErrorCode.projectRequired,
      'Run this inside a Flutter project so the page matches its installed '
      'Nimvello packages.',
    );
  }

  final file = project.docsFile(topic.path);
  final online = Uri.parse(nimvelloDocsSiteUrl)
      .resolve(
        '${topic.path.substring('docs/'.length, topic.path.length - 3)}/',
      )
      .toString();
  final content = file == null ? null : File(file).readAsStringSync();
  if (args.json) {
    _printJson(
      nimvelloEnvelope('docs.page', {
        ...topic.toJson(),
        'installed': content != null,
        'file': file,
        'content': content,
        'online': online,
      }, project),
    );
    return;
  }
  if (content != null) {
    stdout.write(content);
  } else {
    stdout.writeln(
      '${topic.title}: this page is not part of the installed packages.\n'
      'Online (latest version, may differ from what is installed): $online',
    );
  }
}

void _manifest(_Args args) {
  args.parse(maxPositional: 0);
  final project = NimvelloProject.find(Directory.current.path);
  NimvelloUiCatalog? catalog;
  try {
    catalog = NimvelloUiCatalog.load(project);
  } on NimvelloCliError {
    // Outside a project, or without nimvello_flutter_ui: the component count is null.
  }
  final manifest = nimvelloManifest(catalog: catalog);
  if (args.json) {
    _printJson(nimvelloEnvelope('manifest', manifest, project));
    return;
  }
  stdout
    ..writeln(
      '$nimvelloCliName $nimvelloCliVersion (JSON apiVersion '
      '$nimvelloApiVersion)',
    )
    ..writeln('Commands: ${nimvelloCommands.map((c) => c.name).join(', ')}')
    ..writeln(
      'JSON output: '
      '${nimvelloCommands.where((c) => c.json).map((c) => c.name).join(', ')}',
    )
    ..writeln('Packages: ${nimvelloPackageCatalog.keys.join(', ')}')
    ..writeln('Docs topics: ${nimvelloDocsTopics.map((t) => t.id).join(', ')}')
    ..writeln(
      catalog == null
          ? 'Components: unknown (no project with nimvello_flutter_ui here)'
          : 'Components: ${catalog.components.length} in nimvello_flutter_ui '
                '${catalog.package.version ?? ''}',
    )
    ..writeln(
      'Error codes: ${NimvelloErrorCode.all.map((e) => e.code).join(', ')}',
    );
}

Future<void> _mcp(_Args args) async {
  args.parse(options: {'project'}, maxPositional: 0);
  await NimvelloMcpServer(projectDirectory: args.option('project'))
      .serveStdio();
}

void _printHelp() {
  stdout.write(nimvelloHelpText());
}

Future<void> _new(List<String> args) async {
  final parsed = _Args(args)
    ..parse(
      flags: {'with-users', 'no-platforms', 'no-pub-get', 'force'},
      options: {'platforms'},
    );
  if (parsed.positional.isEmpty) _fail('Missing app name.');
  final rootName = parsed.positional.first;
  final noPlatforms = parsed.flag('no-platforms');
  final pubGet = !parsed.flag('no-pub-get');
  if (noPlatforms && parsed.option('platforms') != null) {
    _fail('Use --platforms or --no-platforms, not both.');
  }
  final platforms = noPlatforms
      ? null
      : parsed.option('platforms') ?? 'android,ios,web';
  final withUsers = parsed.flag('with-users');
  final initialRoute = withUsers ? 'users' : 'dashboard';
  if (platforms != null && !RegExp(r'^[a-z]+(,[a-z]+)*$').hasMatch(platforms)) {
    _fail('Invalid platforms list.');
  }
  final appName = p.basename(p.normalize(rootName));
  final packageName = _snake(appName);
  final title = _title(packageName);
  if (isReservedAppName(packageName)) {
    _fail(
      "'$packageName' cannot be the name of an app: it is a Dart word, a "
      'package that the app depends on, or a Flutter class. Choose another '
      'name.',
    );
  }
  if (File(p.join(rootName, 'lib', 'app', 'routes', 'app_router.dart'))
      .existsSync()) {
    _fail('$rootName already holds a Nimvello app. Choose another name.');
  }
  if (!parsed.flag('force') &&
      (File(p.join(rootName, 'pubspec.yaml')).existsSync() ||
          File(p.join(rootName, 'lib', 'main.dart')).existsSync())) {
    _fail(
      '$rootName already holds a project. Choose another name, or pass '
      '--force to overwrite its pubspec.yaml, lib/main.dart and the other '
      'app files.',
    );
  }
  final root = Directory(rootName)..createSync(recursive: true);
  if (platforms != null) {
    final result = await _flutter([
      'create',
      '--no-pub',
      '--project-name=$packageName',
      '--platforms=$platforms',
      '.',
    ], root.path);
    if (result == null) {
      _fail(
        'Flutter was not found on PATH. Install it from '
        'https://docs.flutter.dev/get-started, or pass --no-platforms '
        '--no-pub-get to write the app files only.',
      );
    }
    if (result.exitCode != 0) {
      _fail('flutter create failed: ${_processError(result)}');
    }
    final manifest = File(
      p.join(root.path, 'android', 'app', 'src', 'main', 'AndroidManifest.xml'),
    );
    if (manifest.existsSync()) {
      manifest.writeAsStringSync(
        addInternetPermission(manifest.readAsStringSync()),
      );
    }
    for (final build in ['DebugProfile', 'Release']) {
      final entitlements = File(
        p.join(root.path, 'macos', 'Runner', '$build.entitlements'),
      );
      if (!entitlements.existsSync()) continue;
      entitlements.writeAsStringSync(
        addNetworkEntitlement(entitlements.readAsStringSync()),
      );
    }
  }

  _write(p.join(root.path, 'pubspec.yaml'), _pubspec(packageName, root.path));
  _write(p.join(root.path, 'analysis_options.yaml'), _analysisOptions());
  _write(
    p.join(root.path, 'lib', 'main.dart'),
    _main(packageName, title, initialRoute),
  );
  _write(
    p.join(root.path, 'lib', 'app', 'routes', 'app_routes.dart'),
    _appRoutes(withUsers),
  );
  _write(
    p.join(root.path, 'lib', 'app', 'routes', 'app_router.dart'),
    _appRouter(withUsers),
  );
  _write(
    p.join(
      root.path,
      'lib',
      'app',
      'modules',
      'dashboard',
      'dashboard_module.dart',
    ),
    _dashboardModule(),
  );
  _write(
    p.join(
      root.path,
      'lib',
      'app',
      'modules',
      'dashboard',
      'controllers',
      'dashboard_controller.dart',
    ),
    _dashboardController(),
  );
  _write(
    p.join(
      root.path,
      'lib',
      'app',
      'modules',
      'dashboard',
      'pages',
      'dashboard_page.dart',
    ),
    _dashboardPage(title),
  );
  _write(
    p.join(root.path, 'lib', 'resources', 'theme', 'app_theme.dart'),
    _appTheme(),
  );
  if (withUsers) {
    _write(
      p.join(root.path, 'lib', 'app', 'modules', 'users', 'users_module.dart'),
      usersStarter,
    );
  }
  _write(p.join(root.path, 'lang', 'en.json'), _english);
  _writeAi(root.path, title, withUsers);
  _write(
    p.join(root.path, 'test', 'widget_test.dart'),
    '''import 'package:flutter_test/flutter_test.dart';
import 'package:nimvello/nimvello.dart';
${withUsers ? '' : "import 'package:$packageName/app/modules/dashboard/pages/dashboard_page.dart';\n"}import 'package:$packageName/main.dart';

void main() {
  setUp(() async => Nimvello.testBoot(locales: ['en']));
  tearDown(() async => Nimvello.reset());
  testWidgets('app starts', (tester) async {
    await tester.pumpWidget(const ${_pascal(packageName)}App());
    await tester.pumpAndSettle();
    expect(${withUsers ? "find.text('Ada Lovelace')" : 'find.byType(DashboardPage)'}, findsOneWidget);
  });
}
''',
  );
  final agents = File(p.join(root.path, 'AGENTS.md'));
  _write(agents.path, upsertNimvelloAgentsSection(_readIfExists(agents)));
  stdout.writeln('Created Nimvello app: $rootName');
  var fetched = false;
  if (pubGet) {
    stdout.writeln('Fetching packages...');
    final result = await _flutter(['pub', 'get'], root.path);
    fetched = result?.exitCode == 0;
    if (!fetched) {
      exitCode = 1;
      stderr.writeln(
        'The app is written, but `flutter pub get` failed: '
        '${result == null ? 'Flutter was not found on PATH.' : _processError(result)}',
      );
    }
  }
  final steps = [
    'cd $rootName',
    if (platforms == null) 'flutter create --platforms=<list> .',
    if (!fetched) 'flutter pub get',
    'flutter run',
  ];
  stdout.writeln('\nNext:\n  ${steps.join('\n  ')}');
  if (platforms?.split(',').contains('macos') ?? false) {
    stdout.writeln(
      '\nBefore you add a login on macOS, set up Keychain access: '
      '`nimvello docs desktop`.',
    );
  }
}

/// Runs `flutter` in [directory], or returns `null` when it isn't on PATH.
Future<ProcessResult?> _flutter(List<String> args, String directory) async {
  try {
    return await Process.run(
      'flutter',
      args,
      workingDirectory: directory,
      runInShell: Platform.isWindows,
    );
  } on ProcessException {
    return null;
  }
}

/// What a failed [result] printed: tools differ in which stream they use.
String _processError(ProcessResult result) {
  final error = result.stderr.toString().trim();
  return error.isEmpty ? result.stdout.toString().trim() : error;
}

void _makeDatabaseFile(List<String> args, {required bool migration}) {
  if (args.length != 1 || args.first.startsWith('-')) _fail('Expected a name.');
  if (migration) {
    final pubspec = File(p.join(Directory.current.path, 'pubspec.yaml'));
    if (!pubspec.existsSync() ||
        !pubspecDeclaresDependency(pubspec.readAsStringSync(), 'nimvello_db')) {
      _fail(
        '`nimvello_db` is not declared in pubspec.yaml. '
        'Run `nimvello install nimvello_db` before generating migrations.',
      );
    }
  }
  final name = _snake(args.first);
  final className = _pascal(name);
  final path = migration
      ? p.join('lib', 'database', 'migrations', '${name}_migration.dart')
      : p.join('lib', 'app', 'data', '${name}_repository.dart');
  if (File(path).existsSync()) _fail('File already exists: $path');
  final version = migration ? _nextMigrationVersion() : 0;
  _write(
    path,
    migration
        ? '''import 'package:nimvello_db/nimvello_db.dart';

class ${className}Migration extends DbMigration {
  @override
  int get version => $version;

  @override
  Future<void> up(DbMigrationContext context) async {
    // await context.execute('ALTER TABLE posts ADD COLUMN body TEXT');
  }
}
'''
        : '''class ${className}Repository {
  // Add data access methods here.
}
''',
  );
  stdout.writeln('Created $path');
  if (migration) _registerMigration(name, version);
}

int _nextMigrationVersion() {
  final directory = Directory(p.join('lib', 'database', 'migrations'));
  return nextMigrationVersion([
    if (directory.existsSync())
      for (final file in directory.listSync().whereType<File>())
        if (file.path.endsWith('.dart')) file.readAsStringSync(),
  ]);
}

/// Adds the migration [name] to `lib/database/schema.dart`, and [table] to the
/// tables that a logout empties. The first migration also makes that file and
/// has `lib/main.dart` open it.
void _registerMigration(String name, int version, {String? table}) {
  final schemaFile = File(p.join('lib', 'database', 'schema.dart'));
  final mainFile = File(p.join('lib', 'main.dart'));
  final className = '${_pascal(name)}Migration';
  final exists = schemaFile.existsSync();
  final main = exists ? null : useAppSchema(_readIfExists(mainFile));
  final schema = exists || main != null
      ? addMigrationToSchema(
          exists ? schemaFile.readAsStringSync() : emptySchema,
          file: '${name}_migration.dart',
          className: className,
          table: table,
        )
      : null;
  if (schema == null) {
    stdout.writeln(
      'Add $className() to the migrations of your database. If you pass a '
      'version to it, make that $version.'
      '${table == null ? '' : " Add '$table' to clearOnLogout."}',
    );
    return;
  }
  _write(schemaFile.path, schema);
  if (main != null) mainFile.writeAsStringSync(main);
  stdout.writeln('Added $className to ${schemaFile.path}.');
}

void _makeModule(List<String> args) {
  if (args.isEmpty) _fail('Missing module name.');
  final name = _snake(args.first);
  final className = _pascal(name);
  final title = _title(name);
  final base = p.join('lib', 'app', 'modules', name);
  final fields = _moduleFields(args, base);
  // An existing module keeps the layout it was made with.
  final small = File(p.join(base, '${name}_controller.dart')).existsSync();
  final hasOfflineRepository = _readIfExists(
    File(p.join(base, '${name}_repository.dart')),
  ).contains('extends OfflineFirstRepository<');
  final offline = args.contains('--offline') || hasOfflineRepository;
  if (args.contains('--offline')) {
    if (args.contains('--full')) _fail('Use --offline or --full, not both.');
    if (sqlKeywords.contains(name)) {
      _fail('$name is a word of SQL. Use the plural, or another name.');
    }
    if (Directory(base).existsSync() && !hasOfflineRepository) {
      _fail(
        'Module $name was made without --offline. Generate the offline module '
        'under a different name.',
      );
    }
    _installForOffline();
  }
  final crud = args.contains('--crud') || offline;
  if (small && args.contains('--full')) {
    _fail(
      'Module $name was made without --full. Add the layers it needs by hand, '
      'or generate a --full module under a different name.',
    );
  }
  final full =
      !small &&
      (args.contains('--full') ||
          Directory(p.join(base, 'controllers')).existsSync() ||
          Directory(p.join(base, 'services')).existsSync());
  // The small CRUD scaffold already has a form page.
  final form = args.contains('--form') && (full || !crud);
  final controllerPath = full
      ? 'controllers/${name}_controller.dart'
      : '${name}_controller.dart';
  final controllerFile = File(p.join(base, controllerPath));
  final translate = _translator(
    controllerFile,
    fieldTexts(name, moduleTexts(name, className, title), fields),
  );
  final controllerSource = translate({
    '': full
        ? _controller(name, className)
        : _smallController(name, className, offline: offline),
  })['']!;
  final pages = full
      ? ['index', 'show', 'create', 'edit']
      : ['index', 'show', 'form'];
  if (crud &&
      controllerFile.existsSync() &&
      controllerFile.readAsStringSync().replaceAll('\r\n', '\n') !=
          controllerSource &&
      pages.any(
        (page) =>
            !File(p.join(base, 'pages', '${name}_${page}_page.dart'))
                .existsSync(),
      )) {
    stdout.writeln(
      'Kept existing module $name. Generate a CRUD scaffold under '
      'a different name, or adapt the CRUD pages to your existing controller '
      'and register them manually.',
    );
    return;
  }
  final routesPath = full ? '${name}_routes.dart' : '${name}_module.dart';
  String routesTemplate(String name, String className, bool crud) => full
      ? _moduleRoutes(name, className, crud)
      : _smallModule(name, className, crud, offline: offline);
  final routesSource = routesTemplate(name, className, crud);
  final indexPath = p.join('pages', '${name}_index_page.dart');
  final routesFile = p.join(base, routesPath);
  if (crud &&
      FileSystemEntity.typeSync(p.join(base, indexPath), followLinks: false) ==
          FileSystemEntityType.notFound &&
      FileSystemEntity.typeSync(routesFile, followLinks: false) !=
          FileSystemEntityType.notFound &&
      !_writeModuleFile(
        routesFile,
        routesSource,
        replaceExact: routesTemplate(name, className, false),
      )) {
    stdout.writeln(
      'Skipped CRUD scaffolding for $name because the CLI could not verify '
      'the existing route helpers. The new index needs '
      '${className}Routes.create (a static String), show(int id) and '
      'edit(int id) (static methods returning String). Generate a CRUD '
      'scaffold under a different name, then adapt its index to your '
      'route helpers and register its routes manually.',
    );
    return;
  }
  final pubspec = File('pubspec.yaml');
  final pubspecSource = pubspec.existsSync() ? pubspec.readAsStringSync() : '';
  final pubspecDoc = _parseModulePubspec(pubspecSource);
  final appName = pubspecDoc?['name'];
  final libImport =
      appName is String && RegExp(r'^[a-z_][a-z0-9_]*$').hasMatch(appName)
      ? 'package:$appName'
      : '../../../lib';
  final testImportBase = '$libImport/app/modules/$name';

  final indexTemplate = full ? _indexPage : _smallIndexPage;
  final sources = {
    if (full) ...{
      '${name}_module.dart': _moduleFactory(name, className),
      routesPath: routesSource,
      'models/${name}_model.dart': _model(className),
      'data/${name}_remote_data_source.dart': _remoteDataSource(
        name,
        className,
      ),
      'data/${name}_repository.dart': _repository(name, className),
      'services/${name}_service.dart': _service(name, className),
      controllerPath: controllerSource,
      if (form) ...{
        'controllers/${name}_form_controller.dart': _formController(className),
        'pages/${name}_form_page.dart': _formPage(name, className, title),
      },
      if (crud) ...{
        'pages/${name}_show_page.dart': _showPage(name, className, title),
        'pages/${name}_create_page.dart': _createPage(name, className, title),
        'pages/${name}_edit_page.dart': _editPage(name, className, title),
      },
    } else ...{
      routesPath: routesSource,
      '${name}_model.dart': offline
          ? offlineModel(className)
          : _model(className),
      '${name}_repository.dart': offline
          ? offlineRepository(name, className)
          : _smallRepository(name, className),
      controllerPath: controllerSource,
      if (crud || form)
        'pages/${name}_form_page.dart': _withIds(
          offline,
          _smallFormPage(name, className, title),
        ),
      if (crud)
        'pages/${name}_show_page.dart': _withIds(
          offline,
          _smallImports(name, _showPage(name, className, title)),
        ),
    },
    indexPath: offline
        ? offlineIndexPage(name, className, title)
        : indexTemplate(name, className, title, crud, form),
  };
  final files = translate({
    for (final MapEntry(:key, :value) in sources.entries)
      key: withFields(value, fields),
  });
  final testBase = p.join('test', 'modules', name);
  if (offline) _addOfflineTable(name, fields);
  // The test of an offline module opens the database of that file.
  if (!offline || File(p.join('lib', 'database', 'schema.dart')).existsSync()) {
    _writeModuleFile(
      p.join(testBase, '${name}_controller_test.dart'),
      offline
          ? withFields(
              offlineControllerTest(name, className, libImport),
              fields,
            )
          : _controllerTest(name, className, testImportBase),
    );
  }
  if (form && full) {
    _writeModuleFile(
      p.join(testBase, '${name}_form_controller_test.dart'),
      _formControllerTest(name, className, testImportBase),
    );
  }
  final formPage = full
      ? 'const ${className}FormPage()'
      : '${className}FormPage(controller: widget.controller)';
  var retainedSource = false;
  for (final entry in files.entries) {
    final path = p.join(base, entry.key);
    final wireForm = form && entry.key == indexPath;
    if (!_writeModuleFile(
      path,
      entry.value,
      replaceExact: wireForm
          ? translate({
              '': indexTemplate(name, className, title, crud, false),
            })['']
          : null,
    )) {
      retainedSource = true;
      if (wireForm) {
        stdout.writeln(
          'If the form is not already linked, add this import to $path:\n'
          "import '${name}_form_page.dart';\n"
          'Then add an Open form button to AppBar.actions and use this '
          'as its onPressed callback:\n'
          '() => Navigator.of(context).push(MaterialPageRoute<void>('
          'builder: (_) => $formPage))',
        );
      }
    }
  }
  if (crud) {
    _ensureCrudUiDependency(pubspec, pubspecSource, pubspecDoc);
    _wireCrudRoutes(
      name,
      className,
      title,
      full: full,
      textIds: offline,
      retainedSource: retainedSource,
    );
  }
  _addToModuleMap(name, '/$name');
  stdout.writeln('Created ${crud ? 'CRUD ' : ''}module: $name');
}

/// The fields among the arguments of `make:module`, or only `name`.
List<ModuleField> _moduleFields(List<String> args, String base) {
  final written = args.skip(1).where((arg) => !arg.startsWith('--'));
  if (written.isEmpty) return const [ModuleField('name')];
  if (args.contains('--full') ||
      !(args.contains('--crud') || args.contains('--offline'))) {
    _fail('Fields need --crud or --offline, without --full.');
  }
  if (Directory(base).existsSync()) {
    _fail(
      '$base already exists, and make:module does not change its files. Add '
      'the fields by hand.',
    );
  }
  try {
    return parseFields(written, offline: args.contains('--offline'));
  } on FormatException catch (error) {
    _fail(error.message);
  }
}

/// Installs the packages that an offline module uses, if the app lacks them.
void _installForOffline() {
  final pubspec = File('pubspec.yaml');
  if (!pubspec.existsSync()) {
    _fail('Run this inside a Nimvello app (no pubspec.yaml found).');
  }
  final missing = [
    for (final package in ['nimvello_db', 'nimvello_offline'])
      if (!pubspecDeclaresDependency(pubspec.readAsStringSync(), package))
        package,
  ];
  for (final package in missing) {
    _install([
      package,
      if (package != missing.last) '--no-pub-get',
    ], notes: false);
  }
  final mainFile = File(p.join('lib', 'main.dart'));
  final main = _readIfExists(mainFile);
  final updated = reportRejectedWrites(main);
  if (updated != main) mainFile.writeAsStringSync(updated);
}

/// Writes the migration that creates the table of the offline module [name].
void _addOfflineTable(String name, List<ModuleField> fields) {
  final migration = 'create_$name';
  final file = File(
    p.join('lib', 'database', 'migrations', '${migration}_migration.dart'),
  );
  if (file.existsSync()) {
    final schema = _readIfExists(
      File(p.join('lib', 'database', 'schema.dart')),
    );
    if (!schema.contains("'$name'")) {
      stdout.writeln(
        'Kept existing ${file.path}. It has to create the table $name with '
        'the columns id TEXT PRIMARY KEY, ${tableColumns(fields)}. '
        'Add \'$name\' to '
        'clearOnLogout, so that the next user does not see the records.',
      );
    }
    return;
  }
  final version = _nextMigrationVersion();
  _write(file.path, """import 'package:nimvello_db/nimvello_db.dart';

class ${_pascal(migration)}Migration extends DbMigration {
  @override
  int get version => $version;

  @override
  Future<void> up(DbMigrationContext context) async {
    await context.execute('''
      CREATE TABLE $name (
        id TEXT PRIMARY KEY,
        ${tableColumns(fields)}
      )
    ''');
  }
}
""");
  stdout.writeln('Created ${file.path}');
  _registerMigration(migration, version, table: name);
}

/// The ids of an offline module are texts, because the app makes them.
String _withIds(bool text, String source) =>
    text ? source.replaceAll(RegExp(r'\bint(?=\??\s+id\b)'), 'String') : source;

/// Moves the [texts] of generated sources into `lang/`, in an app that has
/// `lang/en.json`. Files that were made with plain texts keep them: [made] is
/// one of those that a second run finds.
Map<String, String> Function(Map<String, String> sources) _translator(
  File made,
  Map<String, String> texts,
) {
  final translated =
      File(p.join('lang', 'en.json')).existsSync() &&
      (!made.existsSync() || made.readAsStringSync().contains('.trans('));
  if (!translated) return (sources) => sources;
  return (sources) {
    final used = usedTexts(sources.values, texts);
    for (final file in Directory('lang').listSync().whereType<File>()) {
      if (p.extension(file.path) != '.json') continue;
      final lang = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
      _write(
        file.path,
        '${const JsonEncoder.withIndent('  ').convert(addTexts(lang, used))}\n',
      );
    }
    return {
      for (final MapEntry(:key, :value) in sources.entries)
        key: translateSource(value, used),
    };
  };
}

/// Records a module in the generated `.ai/module-map.json`, if there is one.
void _addToModuleMap(String name, String route) {
  final file = File(p.join('.ai', 'module-map.json'));
  if (!file.existsSync()) return;
  final map = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
  final modules = map['modules'] as List<dynamic>;
  if (modules.any((entry) => entry is Map && entry['name'] == name)) return;
  modules.add({'name': name, 'route': route});
  file.writeAsStringSync(
    '${const JsonEncoder.withIndent('  ').convert(map)}\n',
  );
}

bool _writeModuleFile(String path, String content, {String? replaceExact}) {
  final type = FileSystemEntity.typeSync(path, followLinks: false);
  if (type == FileSystemEntityType.notFound) {
    _write(path, content);
    return true;
  }
  if (type == FileSystemEntityType.file) {
    final file = File(path);
    if (file.readAsStringSync().replaceAll('\r\n', '\n') == content) {
      return true;
    }
    if (replaceExact != null) {
      final expected = utf8.encode(replaceExact);
      final actual = file.readAsBytesSync();
      if (actual.length == expected.length &&
          expected.indexed.every((entry) => actual[entry.$1] == entry.$2)) {
        file.writeAsStringSync(content);
        stdout.writeln('Updated $path.');
        return true;
      }
    }
  }
  stdout.writeln('Kept existing $path.');
  return false;
}

YamlMap? _parseModulePubspec(String source) {
  try {
    final doc = loadYaml(source);
    return doc is YamlMap ? doc : null;
  } on YamlException {
    return null;
  }
}

void _ensureCrudUiDependency(File file, String source, YamlMap? doc) {
  const name = 'nimvello_flutter_ui';
  if (doc?['dependencies'] case final Map dependencies) {
    if (dependencies.containsKey(name)) return;
    final devDependencies = doc?['dev_dependencies'];
    if (dependencies.containsKey('nimvello') &&
        !(devDependencies is Map && devDependencies.containsKey(name))) {
      final constraint = _siblingConstraint(
        source,
        name,
        nimvelloPackageConstraint,
      );
      final updated = addDependencyToPubspec(source, name, constraint);
      if (_parseModulePubspec(updated)?['dependencies'] case {name: _}) {
        file.writeAsStringSync(updated);
        stdout.writeln('Added $name to pubspec.yaml. Run flutter pub get.');
        return;
      }
    }
  }
  stdout.writeln(
    'Declare $name under dependencies in pubspec.yaml and run '
    'flutter pub get. Use the same path or Git source as nimvello if applicable.',
  );
}

const _destinationsGetter =
    'static Map<String, ShellDestination> get _destinations => {';
const _crudImportsMarker = '// nimvello:crud-imports';
const _crudRoutesMarker = '      // nimvello:crud-routes';
const _crudDestinationsMarker = '    // nimvello:crud-destinations';

void _wireCrudRoutes(
  String name,
  String className,
  String title, {
  required bool full,
  required bool textIds,
  required bool retainedSource,
}) {
  final path = p.join('lib', 'app', 'routes', 'app_router.dart');
  final file = File(path);
  final source =
      FileSystemEntity.typeSync(path, followLinks: false) ==
          FileSystemEntityType.file
      ? file.readAsStringSync()
      : '';
  final moduleImport = '../modules/$name/${name}_module.dart';
  final indexRoute = '${className}Routes.index';
  final indexCase = "(['', '$name'], _)";
  final createCase = "(['', '$name', 'create'], _)";
  final showCase = textIds
      ? "(['', '$name', final id], _)"
      : "(['', '$name', _], final int id)";
  final editCase = textIds
      ? "(['', '$name', final id, 'edit'], _)"
      : "(['', '$name', _, 'edit'], final int id)";
  final pages = full
      ? ['index', 'create', 'show', 'edit']
      : ['index', 'form', 'show'];
  final createPage = full ? 'Create' : 'Form';
  final editPage = full ? 'Edit' : 'Form';
  final imports = [
    "import '$moduleImport';",
    if (full) "import '../modules/$name/${name}_routes.dart';",
    for (final page in pages)
      "import '../modules/$name/pages/${name}_${page}_page.dart';",
  ].join('\n');
  final routes =
      '''      $indexCase => page(
        settings,
        create: ${className}Module.controller,
        builder: (controller) => _shell(
          $indexRoute,
          ${className}IndexPage(controller: controller),
        ),
      ),
      $createCase => page(
        settings,
        create: ${className}Module.controller,
        builder: (controller) => $className${createPage}Page(controller: controller),
      ),
      $showCase => page(
        settings,
        create: ${className}Module.controller,
        builder: (controller) => ${className}ShowPage(controller: controller, id: id),
      ),
      $editCase => page(
        settings,
        create: ${className}Module.controller,
        builder: (controller) => $className${editPage}Page(controller: controller, id: id),
      ),''';
  // The map of an app from an earlier version is const.
  final translated =
      source.contains(_destinationsGetter) &&
      _readIfExists(File(p.join('lang', 'en.json'))).contains('"$name"');
  final destination =
      '''    $indexRoute: ShellDestination(
      icon: Icons.folder_outlined,
      label: ${translated ? "'$name.title'.trans()" : "'$title'"},
    ),''';
  if (source.contains(moduleImport) &&
      [indexCase, createCase, showCase, editCase].every(source.contains) &&
      source.contains('$indexRoute: ShellDestination(')) {
    stdout.writeln('CRUD routes for /$name are already registered.');
    return;
  }

  final appRoutes = File(p.join('lib', 'app', 'routes', 'app_routes.dart'));
  final reservedPath = RegExp('''["']/$name(?:["'/])''');
  final inserts = {
    _crudImportsMarker: imports,
    _crudRoutesMarker: routes,
    _crudDestinationsMarker: destination,
  };
  final markers = {
    for (final marker in inserts.keys)
      marker: RegExp('^${RegExp.escape(marker)}(?=\\r?\$)', multiLine: true),
  };
  if (retainedSource ||
      source.contains(moduleImport) ||
      source.contains('${className}Routes') ||
      !source.contains('return switch ((segments, id)) {') ||
      !(source.contains(_destinationsGetter) ||
          source.contains('static const _destinations = {')) ||
      !source.contains('static Widget _shell(String route, Widget body)') ||
      reservedPath.hasMatch(source) ||
      (appRoutes.existsSync() &&
          reservedPath.hasMatch(appRoutes.readAsStringSync())) ||
      markers.values.any((pattern) => pattern.allMatches(source).length != 1)) {
    stdout.writeln(
      'Register /$name, /$name/create, /$name/<id> and '
      '/$name/<id>/edit in your app router using ${className}Module.controller. '
      'See the manual routing steps in the Nimvello scaffolding docs.',
    );
    return;
  }

  final newline = source.contains('\r\n') ? '\r\n' : '\n';
  var updated = source;
  for (final entry in inserts.entries) {
    updated = updated.replaceFirst(
      markers[entry.key]!,
      '${entry.value.replaceAll('\n', newline)}$newline${entry.key}',
    );
  }
  file.writeAsStringSync(updated);
  stdout.writeln('Registered /$name in $path and the app navigation.');
}

void _makeAuth(List<String> arguments) {
  _Args(arguments).parse(flags: {'sanctum'}, maxPositional: 0);
  final routesFile = File(p.join('lib', 'app', 'routes', 'app_routes.dart'));
  final routerFile = File(p.join('lib', 'app', 'routes', 'app_router.dart'));
  final mainFile = File(p.join('lib', 'main.dart'));
  final routes = _readIfExists(routesFile);
  final router = _readIfExists(routerFile);
  final main = _readIfExists(mainFile);
  final startRoute = startRouteName(main) ?? 'dashboard';

  final base = p.join('lib', 'app', 'modules', 'auth');
  var kept = false;
  final translate = _translator(
    File(p.join(base, 'pages', 'login_page.dart')),
    authTexts,
  );
  for (final entry in translate({
    'auth_module.dart': authModule,
    'controllers/login_controller.dart': loginController(startRoute),
    'pages/login_page.dart': loginPage,
    'widgets/logout_button.dart': logoutButton,
  }).entries) {
    if (!_writeModuleFile(p.join(base, entry.key), entry.value)) kept = true;
  }
  _addToModuleMap('auth', '/login');
  stdout.writeln('Created auth module.');

  if (routerOpensLogin(router)) {
    stdout.writeln('${routerFile.path} already opens the login page.');
    if (!routerGuardsRoutes(router)) {
      stdout.writeln(
        'Check that it sends guests there from every other route. This case, '
        'first in the switch, does it:\n${loginRouteCases(startRoute)}',
      );
    }
    return;
  }
  final newRoutes = addLoginRouteName(routes);
  final newRouter = wireLoginIntoRouter(router, startRoute: startRoute);
  if (newRoutes == null ||
      newRouter == null ||
      !hasRouteName(routes, startRoute) ||
      !authModuleFitsRoute(
        module: _readIfExists(File(p.join(base, 'auth_module.dart'))),
        controller: _readIfExists(
          File(p.join(base, 'controllers', 'login_controller.dart')),
        ),
        page: _readIfExists(File(p.join(base, 'pages', 'login_page.dart'))),
      )) {
    stdout.writeln(
      'This app has its own router or login, so finish these steps '
      'yourself:\n'
      "1. Add `static const login = '/login';` to AppRoutes.\n"
      '2. Open LoginPage(controller: AuthModule.loginController()) on that '
      'route.\n'
      '3. Send guests there from every other route: check '
      'Nimvello.auth.check, or use Nimvello.authOnly on a GetPage.\n'
      '4. Put LogoutButton() in an app bar.',
    );
    return;
  }
  routesFile.writeAsStringSync(newRoutes);
  routerFile.writeAsStringSync(newRouter);
  stdout.writeln(
    kept
        ? 'Registered /login. Guests see it first. The kept files decide what '
              'happens after signing in.'
        : 'Registered /login. Guests see it first, then the route they opened.',
  );

  // A kept button can need arguments that only the app knows.
  final fitsAppBar = _readIfExists(
    File(p.join(base, 'widgets', 'logout_button.dart')),
  ).contains('const LogoutButton({super.key});');
  var hasLogout = false;
  for (final (path, title, importPath) in [
    (
      p.join('dashboard', 'pages', 'dashboard_page.dart'),
      'Dashboard',
      '../../auth/widgets/logout_button.dart',
    ),
    (
      p.join('users', 'users_module.dart'),
      'Users',
      '../auth/widgets/logout_button.dart',
    ),
  ]) {
    final file = File(p.join('lib', 'app', 'modules', path));
    final page = fitsAppBar
        ? addLogoutButton(
            _readIfExists(file),
            title: title,
            importPath: importPath,
          )
        : null;
    if (page == null) continue;
    file.writeAsStringSync(page);
    hasLogout = true;
    stdout.writeln('Added a logout button to $title.');
  }
  if (!hasLogout) stdout.writeln('Put LogoutButton() in an app bar.');

  final startTest = File(p.join('test', 'widget_test.dart'));
  if (startTest.existsSync()) {
    final signedIn = signInForStartTest(startTest.readAsStringSync());
    if (signedIn == null) {
      stdout.writeln(
        'Guests now start on the login page. Call Nimvello.actingAs(user) in '
        'tests that need a signed-in user.',
      );
    } else {
      startTest.writeAsStringSync(signedIn);
    }
  }
  final package = _parseModulePubspec(
    _readIfExists(File('pubspec.yaml')),
  )?['name'];
  final app = RegExp(r'runApp\(const (\w+)\(\)\)').firstMatch(main)?.group(1);
  if (package is String && app != null) {
    _writeModuleFile(
      p.join('test', 'modules', 'auth', 'auth_flow_test.dart'),
      authFlowTest(package, app),
    );
  }
}

String _readIfExists(File file) =>
    file.existsSync() ? file.readAsStringSync() : '';

void _makeNotifications(List<String> args) {
  _enableNotifications();
  if (args.isNotEmpty) _fail('make:notifications does not accept arguments.');

  final base = p.join('lib', 'app', 'modules', 'notifications');
  _write(p.join(base, 'notifications_feature.dart'), _notificationsFeature());
  _write(p.join(base, 'notifications_binding.dart'), _notificationsBinding());
  _write(p.join(base, 'notifications_routes.dart'), _notificationsRoutes());
  _write(
    p.join(base, 'presentation', 'notifications_controller.dart'),
    _notificationsController(),
  );
  _write(
    p.join(base, 'presentation', 'views', 'notifications_index_page.dart'),
    _notificationsIndexPage(),
  );
  _write(
    p.join(base, 'presentation', 'views', 'notification_details_page.dart'),
    _notificationDetailsPage(),
  );
  _write(
    p.join(base, 'presentation', 'widgets', 'notification_tile.dart'),
    _notificationTile(),
  );
  _write(
    p.join(base, 'presentation', 'widgets', 'notification_badge.dart'),
    _notificationBadge(),
  );
  _write(
    p.join(base, 'application', 'notification_service.dart'),
    _notificationService(),
  );
  _write(
    p.join(base, 'domain', 'repositories', 'notification_repository.dart'),
    _notificationRepositoryContract(),
  );
  _write(
    p.join(base, 'domain', 'entities', 'app_notification.dart'),
    _appNotificationEntity(),
  );
  _write(
    p.join(base, 'domain', 'entities', 'push_message.dart'),
    _pushMessageEntity(),
  );
  _write(
    p.join(base, 'domain', 'entities', 'device_token.dart'),
    _deviceTokenEntity(),
  );
  _write(
    p.join(base, 'data', 'repositories', 'notification_repository_impl.dart'),
    _notificationRepositoryImpl(),
  );
  _write(
    p.join(base, 'data', 'datasources', 'notification_remote_datasource.dart'),
    _notificationRemoteDataSource(),
  );
  _write(p.join(base, 'data', 'adapters', 'push_adapter.dart'), _pushAdapter());
  _write(
    p.join(base, 'data', 'adapters', 'fcm_push_adapter.dart'),
    _fcmPushAdapter(),
  );
  _write(
    p.join(base, 'data', 'adapters', 'local_notification_adapter.dart'),
    _localNotificationAdapter(),
  );
  _write(
    p.join(base, 'data', 'adapters', 'noop_push_adapter.dart'),
    _noopPushAdapter(),
  );
  _writeNotificationsAi();
  _writePushReminderDocs(includeFcm: true, includeLocal: true);
  stdout.writeln('Created notifications module.');
}

void _makePwa(List<String> args) {
  final pubspecFile = File(p.join(Directory.current.path, 'pubspec.yaml'));
  if (!pubspecFile.existsSync()) {
    _fail('Run this inside a Nimvello app (no pubspec.yaml found).');
  }

  final pubspecContent = pubspecFile.readAsStringSync();
  final nameMatch = RegExp(
    r'^name:\s*(.+)$',
    multiLine: true,
  ).firstMatch(pubspecContent);
  final name = nameMatch?.group(1)?.trim();
  if (name == null || name.isEmpty) {
    _fail('Could not read the app name from pubspec.yaml.');
  }
  final title = _title(name);

  final descriptionMatch = RegExp(
    r'^description:\s*(.+)$',
    multiLine: true,
  ).firstMatch(pubspecContent);
  final rawDescription = descriptionMatch?.group(1)?.trim();
  final description = rawDescription == null || rawDescription.isEmpty
      ? '$title, built with Nimvello.'
      : rawDescription;

  if (!Directory('web').existsSync()) {
    _fail(
      'No web/ directory found. Enable web first: '
      '`flutter create --platforms web .`, then re-run `nimvello make:pwa`.',
    );
  }

  _write(
    p.join('web', 'manifest.json'),
    _pwaManifest(title: title, description: description),
  );
  _write(p.join('web', 'service_worker.js'), _serviceWorkerJs());

  stdout.writeln(
    'Wrote web/manifest.json (installable PWA manifest for "$title").',
  );

  final indexHtmlFile = File(p.join('web', 'index.html'));
  if (!indexHtmlFile.existsSync()) {
    stdout.writeln(
      'web/index.html not found -- add the service worker registration '
      'snippet from docs/pwa.md yourself.',
    );
  } else {
    final indexHtml = indexHtmlFile.readAsStringSync();
    if (indexHtml.contains('service_worker.js')) {
      stdout.writeln(
        'web/index.html already registers service_worker.js -- left as-is.',
      );
    } else {
      final bodyClose = indexHtml.lastIndexOf('</body>');
      if (bodyClose == -1) {
        stdout.writeln(
          'web/index.html has no </body> tag -- add the service worker '
          'registration snippet from docs/pwa.md yourself.',
        );
      } else {
        final patched = indexHtml.replaceRange(
          bodyClose,
          bodyClose,
          _serviceWorkerRegistrationSnippet(),
        );
        indexHtmlFile.writeAsStringSync(patched);
        stdout.writeln(
          'Wrote web/service_worker.js and registered it in web/index.html '
          '(caches the app shell + nimvello_db WASM assets for offline use).',
        );
      }
    }
  }

  stdout.writeln(
    "Place nimvello_db's sqlite3.wasm and drift_worker.dart.js in web/ so the "
    'service worker caches them too -- see docs/packages/db.md.',
  );
  stdout.writeln(
    'Customize the manifest colors/icons and bump CACHE in '
    'service_worker.js when you want to force-refresh a deploy.',
  );
  stdout.writeln(
    'Build and serve over HTTPS to test offline: flutter build web && '
    '(serve build/web). Full guide: docs/pwa.md.',
  );
}

String _pwaManifest({required String title, required String description}) {
  final manifest = <String, Object?>{
    'name': title,
    'short_name': title,
    'start_url': '.',
    'display': 'standalone',
    'orientation': 'any',
    'background_color': '#FFFFFF',
    'theme_color': '#111827',
    'description': description,
    'prefer_related_applications': false,
    'categories': <String>['productivity'],
    'icons': <Map<String, Object?>>[
      <String, Object?>{
        'src': 'icons/Icon-192.png',
        'sizes': '192x192',
        'type': 'image/png',
      },
      <String, Object?>{
        'src': 'icons/Icon-512.png',
        'sizes': '512x512',
        'type': 'image/png',
      },
      <String, Object?>{
        'src': 'icons/Icon-maskable-192.png',
        'sizes': '192x192',
        'type': 'image/png',
        'purpose': 'maskable',
      },
      <String, Object?>{
        'src': 'icons/Icon-maskable-512.png',
        'sizes': '512x512',
        'type': 'image/png',
        'purpose': 'maskable',
      },
    ],
  };
  return '${const JsonEncoder.withIndent('    ').convert(manifest)}\n';
}

String _serviceWorkerRegistrationSnippet() => '''  <script>
    // Registered by `nimvello make:pwa`: caches the app shell + nimvello_db WASM
    // assets for offline use. See docs/pwa.md.
    if ('serviceWorker' in navigator) {
      window.addEventListener('load', function () {
        navigator.serviceWorker.register('service_worker.js');
      });
    }
  </script>
''';

String _serviceWorkerJs() => '''// Generated by `nimvello make:pwa`. Caches the Flutter app shell and nimvello_db's
// WASM assets so the app works offline. Flutter no longer ships a default
// service worker (flutter/flutter#156910), so Nimvello provides this one.
//
// Bump CACHE (e.g. v1 -> v2) to force every client to discard the old cache
// on the next load -- useful if a deploy ever appears stale.
const CACHE = 'nimvello-app-shell-v1';
// Stable prefix shared by every CACHE version this worker has ever used, so
// cleanup can recognize this app's own old caches across version bumps.
const CACHE_PREFIX = 'nimvello-app-shell';

self.addEventListener('install', (event) => {
  // Activate this worker as soon as it finishes installing, without waiting
  // for existing tabs to close.
  self.skipWaiting();
});

self.addEventListener('activate', (event) => {
  event.waitUntil((async () => {
    // caches.keys() is origin-wide, not scoped to this service worker -- it
    // returns every cache on the origin, including ones owned by other
    // apps/PWAs served from the same origin. Only delete keys that belong to
    // this app (start with CACHE_PREFIX) and aren't the current CACHE, so we
    // drop our own stale versions without touching anyone else's caches.
    const keys = await caches.keys();
    await Promise.all(
      keys
        .filter((key) => key.startsWith(CACHE_PREFIX) && key !== CACHE)
        .map((key) => caches.delete(key)),
    );
    await self.clients.claim();
  })());
});

self.addEventListener('fetch', (event) => {
  const request = event.request;
  if (request.method !== 'GET') return; // never cache writes (API calls etc.)

  const url = new URL(request.url);
  if (url.origin !== self.location.origin) return; // only same-origin assets

  // Navigations: network-first, so a fresh deploy is served when online and
  // the cached shell (index.html) is served when offline.
  if (request.mode === 'navigate') {
    event.respondWith((async () => {
      const cache = await caches.open(CACHE);
      try {
        const fresh = await fetch(request);
        cache.put(request, fresh.clone());
        return fresh;
      } catch (_) {
        return (await cache.match(request)) ||
            (await cache.match('index.html')) ||
            Response.error();
      }
    })());
    return;
  }

  // Everything else same-origin (main.dart.js, canvaskit, fonts, sqlite3.wasm,
  // drift_worker.dart.js, ...): stale-while-revalidate -- serve from cache
  // instantly, refresh the cache in the background.
  event.respondWith((async () => {
    const cache = await caches.open(CACHE);
    const cached = await cache.match(request);
    const network = fetch(request).then((response) => {
      if (response && response.status === 200) cache.put(request, response.clone());
      return response;
    }).catch(() => cached);
    return cached || network;
  })());
});
''';

void _installPush(List<String> args) {
  final fcm = args.contains('--fcm');
  final local = args.contains('--local');
  if (args.length != 1 || fcm == local) {
    _fail('Use exactly one push installer: install:push --fcm or --local.');
  }
  _enableNotifications();

  _writeNotificationsAi();
  _writePushReminderDocs(includeFcm: fcm, includeLocal: local);
  if (fcm) {
    _write(
      p.join('web', 'firebase-messaging-sw.js'),
      _firebaseMessagingServiceWorker(),
    );
    stdout.writeln('Installed FCM push placeholders.');
    return;
  }

  _write(
    p.join(
      'lib',
      'app',
      'modules',
      'notifications',
      'data',
      'adapters',
      'local_notification_adapter.dart',
    ),
    _localNotificationAdapter(),
  );
  stdout.writeln('Installed local notification placeholder.');
}

void _install(List<String> args, {bool notes = true}) {
  final flags = <String>{'--no-pub-get', '--no-wire'};
  final positional = args.where((arg) => !flags.contains(arg)).toList();
  final noPubGet = args.contains('--no-pub-get');
  final noWire = args.contains('--no-wire');

  if (positional.isEmpty) {
    _fail(
      'Missing package name. Available packages: '
      '${nimvelloPackageCatalog.keys.join(', ')}',
    );
  }
  final name = positional.first;
  final package = nimvelloPackageCatalog[name];
  if (package == null) {
    _fail(
      "Unknown package '$name'. Available packages: "
      '${nimvelloPackageCatalog.keys.join(', ')}',
    );
  }

  final pubspecFile = File(p.join(Directory.current.path, 'pubspec.yaml'));
  if (!pubspecFile.existsSync()) {
    _fail('Run this inside a Nimvello app (no pubspec.yaml found).');
  }

  final pubspec = pubspecFile.readAsStringSync();
  final source = _siblingConstraint(
    pubspec,
    package.name,
    nimvelloPackageConstraint,
  );
  if (source == nimvelloPackageConstraint &&
      nimvelloUnpublishedPackages.contains(name)) {
    _fail(
      '$name is not on pub.dev yet. It can only be installed in an app that '
      'takes Nimvello from Git.',
    );
  }
  var updatedPubspec = addDependencyToPubspec(pubspec, package.name, source);
  if (source.contains('git:') && nimvelloSharedPackages.contains(name)) {
    updatedPubspec = addOverrideToPubspec(updatedPubspec, package.name, source);
  }
  pubspecFile.writeAsStringSync(updatedPubspec);
  stdout.writeln('Added ${package.name} to pubspec.yaml.');

  if (name == 'nimvello_fcm' || name == 'nimvello_local_notifications') {
    _enableNotifications();
  }

  // Packages that only add a dependency (no plugins: [...] wiring — see
  // NimvelloPackageInstall.wiresPlugin) have nothing for wirePluginIntoBoot to
  // splice in, so skip the wiring step entirely for them; their setup notes
  // (printed below) carry the manual wiring instructions instead.
  var alreadyWired = false;
  if (!noWire && package.wiresPlugin) {
    final mainFile = File(p.join(Directory.current.path, 'lib', 'main.dart'));
    if (!mainFile.existsSync()) {
      stdout.writeln(
        'Could not find lib/main.dart. Wire it manually: add '
        '${package.importLine} and pass plugins: [${package.pluginExpr}] '
        'to Nimvello.boot(...).',
      );
    } else {
      final result = wirePluginIntoBoot(
        mainFile.readAsStringSync(),
        importLine: package.importLine!,
        pluginExpr: package.pluginExpr!,
      );
      mainFile.writeAsStringSync(result.content);
      alreadyWired = result.alreadyWired;
      if (alreadyWired) {
        final plugin = package.pluginExpr!.split('(').first;
        stdout.writeln(
          'lib/main.dart already creates $plugin, so it was left as it is.',
        );
        if (!bootWiresPlugin(result.content, package.pluginExpr!)) {
          stdout.writeln('Check that it is passed to Nimvello.boot().');
        }
      } else if (result.wired) {
        stdout.writeln('Wired ${package.pluginExpr} into Nimvello.boot().');
      } else {
        stdout.writeln(
          'Could not find Nimvello.boot(...) in lib/main.dart. Wire it '
          'manually: add plugins: [${package.pluginExpr}] to Nimvello.boot(...).',
        );
      }
    }
  }

  if (!noPubGet) {
    var success = false;
    String? lastError;
    try {
      final flutterResult = Process.runSync('flutter', <String>[
        'pub',
        'get',
      ], workingDirectory: Directory.current.path);
      success = flutterResult.exitCode == 0;
      if (!success) lastError = flutterResult.stderr.toString();
    } catch (_) {
      // flutter not on PATH — fall through to dart.
    }
    if (!success) {
      try {
        final dartResult = Process.runSync('dart', <String>[
          'pub',
          'get',
        ], workingDirectory: Directory.current.path);
        success = dartResult.exitCode == 0;
        if (!success) lastError = dartResult.stderr.toString();
      } catch (_) {
        // dart not on PATH either — leave `lastError` as whatever the
        // flutter attempt captured (or null, if that one threw too).
      }
    }
    if (!success) {
      exitCode = 1;
      stderr.writeln(
        '${package.name} is in pubspec.yaml, but `flutter pub get` failed. '
        'Run it again to fetch the package.',
      );
      if (lastError != null && lastError.trim().isNotEmpty) {
        stderr.writeln(lastError.trim());
      }
      return;
    }
    if (pubspecDeclaresDependency(updatedPubspec, 'nimvello_db')) {
      _copyWebDatabaseFiles();
    }
  }

  if (noWire && package.wiresPlugin) {
    // --no-wire only means something for a package that would otherwise get
    // spliced into plugins: [...] — for a package that never wires that way
    // (package.wiresPlugin == false), the notes below already carry the
    // manual-wiring instructions, so print those instead of this message.
    stdout.writeln(
      '--no-wire was passed: the dependency was added but Nimvello.boot() '
      'was NOT updated. Add plugins: [${package.pluginExpr}] yourself.',
    );
  } else if (notes) {
    // The first note of such a package says that it was wired.
    for (final note in package.notes.skip(alreadyWired ? 1 : 0)) {
      stdout.writeln(note);
    }
  }
  stdout.writeln('Installed ${package.name}.');
}

/// Turns the notifications of a new app on, which `nimvello new` leaves off.
void _enableNotifications() {
  final mainFile = File(p.join('lib', 'main.dart'));
  final main = _readIfExists(mainFile);
  final updated = enableNotifications(main);
  if (updated == main) return;
  mainFile.writeAsStringSync(updated);
  stdout.writeln('Turned notifications on in ${mainFile.path}.');
}

/// Puts the two files that the database needs in a browser into `web/`. They
/// come from the fetched drift package, so their versions match.
void _copyWebDatabaseFiles() {
  if (!Directory('web').existsSync()) return;
  final config = File(p.join('.dart_tool', 'package_config.json'));
  if (!config.existsSync()) return;
  final packages =
      (jsonDecode(config.readAsStringSync()) as Map)['packages'] as List;
  for (final package in packages.cast<Map<dynamic, dynamic>>()) {
    if (package['name'] != 'drift') continue;
    final drift = config.absolute.uri
        .resolve('${package['rootUri']}/')
        .toFilePath();
    for (final MapEntry(key: target, value: source) in {
      'sqlite3.wasm': 'extension/devtools/build/sqlite3.wasm',
      'drift_worker.dart.js': 'drift_worker.js',
    }.entries) {
      final from = File(p.join(drift, source));
      final to = p.join('web', target);
      if (File(to).existsSync() || !from.existsSync()) continue;
      from.copySync(to);
      stdout.writeln('Created $to.');
    }
  }
}

String _siblingConstraint(String pubspec, String name, String fallback) {
  final doc = loadYaml(pubspec);
  if (doc is! Map || doc['dependencies'] is! Map) return fallback;
  final source = doc['dependencies']['nimvello'];
  if (source is! Map) return fallback;
  final path = source['path'];
  if (path is String) {
    return _yamlBlock({
      'path': p.posix.join(p.posix.dirname(path.replaceAll('\\', '/')), name),
    });
  }
  final git = source['git'];
  if (git is String) {
    return _yamlBlock({
      'git': {'url': git, 'path': name},
    });
  }
  if (git is Map && git['url'] is String) {
    final originalPath = git['path'];
    return _yamlBlock({
      if (git['ref'] == null && source['version'] != null)
        'version': source['version'],
      'git': {
        'url': git['url'],
        'ref': ?git['ref'],
        'tag_pattern': ?git['tag_pattern'],
        'path': originalPath is String
            ? p.posix.join(p.posix.dirname(originalPath), name)
            : name,
      },
    });
  }
  return fallback;
}

/// [map] as the YAML that follows a dependency's name in a pubspec.
String _yamlBlock(Map<String, Object?> map, [int indent = 4]) => [
  for (final MapEntry(:key, :value) in map.entries)
    if (value is Map<String, Object?>)
      '\n${' ' * indent}$key:${_yamlBlock(value, indent + 2)}'
    else
      '\n${' ' * indent}$key: ${_yamlText('$value')}',
].join();

/// Quotes [text] unless it is a plain URL, path or name.
String _yamlText(String text) =>
    RegExp(r'^(?!(true|false|null)$)[a-zA-Z.][\w./:@-]*[\w/]$').hasMatch(text)
    ? text
    : jsonEncode(text);

void _doctor() {
  stdout.writeln('Nimvello doctor');
  stdout.writeln('Project: ${Directory.current.path}');

  // Check 1 (hard fail): must be run inside a Nimvello project.
  final pubspecFile = File(p.join(Directory.current.path, 'pubspec.yaml'));
  if (!pubspecFile.existsSync()) {
    _fail('✗ No pubspec.yaml — run `nimvello doctor` from your app root.');
  }
  final pubspecContent = pubspecFile.readAsStringSync();
  if (!pubspecDeclaresDependency(pubspecContent, 'nimvello')) {
    _fail('✗ Not a Nimvello project: `nimvello` is not in dependencies.');
  }
  stdout.writeln('✓ pubspec.yaml declares a `nimvello` dependency.');

  var hasWarning = false;
  void warn(String message) {
    hasWarning = true;
    stdout.writeln('⚠ $message');
  }

  final libDirectory = Directory(p.join(Directory.current.path, 'lib'));
  final libDartContents = libDirectory.existsSync()
      ? libDirectory
            .listSync(recursive: true)
            .whereType<File>()
            .where((file) => file.path.endsWith('.dart'))
            .map((file) => file.readAsStringSync())
            .toList()
      : <String>[];
  // Check 2: lib/main.dart exists and the app calls Nimvello.boot().
  final mainFile = File(p.join(Directory.current.path, 'lib', 'main.dart'));
  var mainContent = '';
  if (!mainFile.existsSync()) {
    warn('lib/main.dart not found.');
  } else {
    mainContent = mainFile.readAsStringSync();
    if (!libDartContents.any(mainCallsNimvelloBoot)) {
      warn('lib/ does not call Nimvello.boot()');
    } else {
      stdout.writeln(
        mainCallsNimvelloBoot(mainContent)
            ? '✓ lib/main.dart calls Nimvello.boot().'
            : '✓ lib/ calls Nimvello.boot().',
      );
    }
  }

  for (final warning in doctorPackageWarnings(
    pubspecContent,
    libDartContents: libDartContents,
    mainContent: mainFile.existsSync() ? mainContent : null,
  )) {
    warn(warning);
  }
  if (pubspecDeclaresDependency(pubspecContent, 'nimvello_fcm')) {
    if (Directory('android').existsSync() &&
        !File(p.join('android', 'app', 'google-services.json')).existsSync()) {
      warn(
        'Android FCM configuration not found at android/app/google-services.json; check your Firebase setup.',
      );
    }
    if (Directory('ios').existsSync() &&
        !File(p.join('ios', 'Runner', 'GoogleService-Info.plist'))
            .existsSync()) {
      warn(
        'iOS FCM configuration not found at ios/Runner/GoogleService-Info.plist; check your Firebase setup.',
      );
    }
  }

  // Check 4: toolchain versions against the Nimvello baseline. Never let a
  // missing executable crash doctor — mirrors the guarded Process.runSync
  // pattern in `_install`.
  // The managed AGENTS.md section is optional; when present it must match
  // what this CLI version writes.
  final agentsFile = File(p.join(Directory.current.path, 'AGENTS.md'));
  if (agentsFile.existsSync() &&
      agentsFile.readAsStringSync().contains(nimvelloAgentsStartMarker)) {
    if (nimvelloAgentsSectionIsStale(agentsFile.readAsStringSync())) {
      warn(
        'AGENTS.md: the managed Nimvello section is out of date. '
        'Run `nimvello make:agents` to refresh it.',
      );
    } else {
      stdout.writeln('✓ AGENTS.md: the managed Nimvello section is current.');
    }
  }

  final dartVersion = parseDartVersion(Platform.version);
  if (dartVersion == null) {
    warn(
      'Dart: could not read a version from "${Platform.version}" '
      '(required >=$nimvelloMinDartVersion).',
    );
  } else if (versionAtLeast(dartVersion, nimvelloMinDartVersion)) {
    stdout.writeln(
      '✓ Dart: $dartVersion (required >=$nimvelloMinDartVersion).',
    );
  } else {
    warn(
      'Dart: $dartVersion is below the required >=$nimvelloMinDartVersion. '
      'Run `flutter upgrade` — Flutter >=$nimvelloMinFlutterVersion bundles a '
      'compatible Dart SDK.',
    );
  }

  String? flutterOutput;
  String flutterProblem = 'not found on PATH';
  try {
    final result = Process.runSync('flutter', <String>[
      '--version',
    ], runInShell: Platform.isWindows);
    if (result.exitCode == 0) {
      flutterOutput = result.stdout.toString();
    } else {
      // Executable ran but reported failure — the reason is on stderr.
      final stderrLine = result.stderr.toString().split('\n').first.trim();
      flutterProblem = stderrLine.isEmpty
          ? '`flutter --version` failed with exit code ${result.exitCode}'
          : '`flutter --version` failed: $stderrLine';
    }
  } catch (_) {
    // Keep the default "not found on PATH".
  }
  final flutterVersion = flutterOutput == null
      ? null
      : parseFlutterVersion(flutterOutput);
  if (flutterOutput != null && flutterVersion == null) {
    flutterProblem = '`flutter --version` printed no version';
  }
  if (flutterVersion == null) {
    warn(
      'Flutter: $flutterProblem (required >=$nimvelloMinFlutterVersion). '
      'Install Flutter >=$nimvelloMinFlutterVersion and put it on PATH.',
    );
  } else if (versionAtLeast(flutterVersion, nimvelloMinFlutterVersion)) {
    stdout.writeln(
      '✓ Flutter: $flutterVersion (required >=$nimvelloMinFlutterVersion).',
    );
  } else {
    warn(
      'Flutter: $flutterVersion is below the required '
      '>=$nimvelloMinFlutterVersion. Run `flutter upgrade`.',
    );
  }

  if (hasWarning) {
    stdout.writeln(
      'Nimvello doctor finished with warnings — see ⚠ lines above.',
    );
  } else {
    stdout.writeln('Nimvello doctor: all checks passed.');
  }
}

void _writeAi(String root, String title, bool withUsers) {
  final dir = p.join(root, '.ai');
  _write(p.join(dir, 'project-context.md'), '''# Project Context

$title is a Nimvello Flutter app generated by Nimvello CLI.

Primary entry points:
- `lib/main.dart` boots Nimvello services and configures the app shell.
- `lib/app/routes` owns route names and the route factory.
- `lib/app/modules` contains feature-local modules.
''');
  _write(p.join(dir, 'architecture.md'), '''# Architecture

Use this flow for feature work:

Page -> Controller -> Repository -> Nimvello.api

Rules:
- Pages render UI and call controller methods.
- Controllers coordinate state, validation, navigation, and user feedback.
- Repositories are the only layer that calls `Nimvello.api`. `ApiRepository` covers a REST resource; override or add methods where the API differs.
- Models expose `fromJson` and `toJson` for analyzer-friendly API boundaries.

Add a layer only when it has work to do:
- A service between controller and repository, for business rules that span repositories or that several controllers share.
- A data source under the repository, when the data comes from more than one place, such as the API and a local cache.

`make:module --full` generates both. A module that already has them keeps them.
''');
  _write(p.join(dir, 'conventions.md'), '''# Conventions

Feature modules live in `lib/app/modules/<module>`.

CRUD module layout:
- `<module>_module.dart` local dependency factory and route constants/helpers.
- `<module>_model.dart` DTO/domain model.
- `<module>_repository.dart` API access.
- `<module>_controller.dart` view controller.
- `pages/<module>_index_page.dart`, plus `show` and `form` pages for CRUD. The form page creates and edits.

`make:module --full` puts the files in `models/`, `data/`, `services/`, and `controllers/` instead, with a service, a data source, and separate `create` and `edit` pages.

Texts for the user are in `lang/<locale>.json`. Read them with `'posts.created'.trans({'name': name})`, and add a language with `nimvello make:lang <locale>`.

Do not import transitive packages directly from app code unless they are declared in `pubspec.yaml`.
''');
  _write(p.join(dir, 'api-contract.md'), '''# API Contract

Default API shape follows Laravel Sanctum JSON endpoints.

Optional Sanctum authentication (generated by `nimvello make:auth`):
- `POST /auth/login` expects `email` and `password`.
- Login response must include `token` or `access_token`, plus `user`.
- `POST /auth/logout` revokes the active token.
- `GET /auth/me` returns the current user.

CRUD modules expect RESTful resources:
- `GET /<resource>` returns a list or `{ "data": [...] }`.
- `GET /<resource>/{id}` returns an object or `{ "data": {...} }`.
- `POST /<resource>` creates a resource.
- `PUT /<resource>/{id}` updates a resource.
- `DELETE /<resource>/{id}` deletes a resource.
''');
  _write(p.join(dir, 'module-map.json'), '''{
  "modules": [
    {"name": "dashboard", "route": "/dashboard"}${withUsers ? ',\n    {"name": "users", "route": "/users"}' : ''}
  ]
}
''');
  _write(p.join(dir, 'agent-rules.md'), '''# Agent Rules

- Keep generated modules analyzer-friendly.
- Follow Page -> Controller -> Repository. Add a service or a data source only when `architecture.md` calls for one.
- Keep feature dependencies local to each module factory.
- Add routes in `lib/app/routes/app_routes.dart` and `app_router.dart` when exposing a module from app navigation.
- Avoid broad refactors while adding one feature.
''');
  _write(p.join(dir, 'tasks.md'), '''# Tasks

- Set `apiBaseUrl` in `lib/main.dart`.
- Add feature routes to `AppRoutes` and `AppRouter` as modules are created. `make:module --crud` registers routes in the generated router's marked insertion points.
''');
  _write(p.join(dir, 'notifications.md'), '''# Notification Architecture

Nimvello notifications use:

- NotificationService as the single source of truth.
- NotificationRepository for Laravel API access.
- FcmPushAdapter for remote push when Firebase is configured.
- LocalNotificationAdapter for local display.
- NoopPushAdapter for mock/noop mode during local development.
- Feature-aware routing and permission-aware display.

Rules:

- Do not store notification state in controllers.
- Do not directly use FirebaseMessaging inside views/controllers.
- Do not directly use FlutterLocalNotificationsPlugin inside views/controllers.
- Use Nimvello.notify when the runtime facade is available, otherwise inject NotificationService from the generated binding.
''');
}

String _pubspec(String name, String root) {
  final git = _gitSource();
  final nimvelloPath = git == null ? _nimvelloPackagePath(root) : null;
  final packagesPath = nimvelloPath == null
      ? null
      : p.posix.dirname(nimvelloPath);
  String dependency(String package) => git != null
      ? git.dependency(package)
      : packagesPath == null
      ? '  $package: $nimvelloPackageConstraint'
      : '  $package:\n    path: ${p.posix.join(packagesPath, package)}';
  return '''name: $name
description: Nimvello generated app.
publish_to: 'none'
version: 1.0.0+1

environment:
  sdk: ^$nimvelloMinDartVersion
  flutter: '>=$nimvelloMinFlutterVersion'

dependencies:
  flutter:
    sdk: flutter
${dependency('nimvello')}
${dependency('nimvello_flutter_ui')}
  material_ui: ^1.11.1

dev_dependencies:
  flutter_test:
    sdk: flutter
  flutter_lints: ^6.0.0
${dependency('nimvello_cli')}

flutter:
  uses-material-design: true
  assets:
    - lang/
''';
}

String _analysisOptions() => '''include: package:flutter_lints/flutter.yaml

linter:
  rules:
    prefer_const_constructors: true
''';

String _main(String packageName, String title, String initialRoute) =>
    r'''import 'package:material_ui/material_ui.dart';
import 'package:nimvello/nimvello.dart';

import 'app/routes/app_router.dart';
import 'app/routes/app_routes.dart';
import 'resources/theme/app_theme.dart';

final messengerKey = GlobalKey<ScaffoldMessengerState>();

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Nimvello.boot(
    feedback: const MaterialFeedback(),
    config: const NimvelloConfig(
      appName: '{{title}}',
      apiBaseUrl: String.fromEnvironment(
        'API_BASE_URL',
        defaultValue: 'https://api.example.com/api',
      ),
      locales: ['en'],
      // `nimvello make:notifications` and the push packages turn this on.
      notifications: NotificationConfig(enabled: false),
    ),
  );
  runApp(const {{appClass}}());
}

class MaterialFeedback implements FeedbackPresenter {
  const MaterialFeedback();

  void _show(String message) {
    messengerKey.currentState?.showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  void success(String message) => _show(message);

  @override
  void error(String message) => _show(message);

  @override
  Future<bool> confirm(ConfirmationRequest request) async {
    final context = Get.key.currentContext;
    if (context == null) return false;
    return await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(request.title),
        content: Text(request.message),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: Text(request.cancelLabel)),
          TextButton(
            style: request.destructive
                ? TextButton.styleFrom(foregroundColor: Theme.of(context).colorScheme.error)
                : null,
            onPressed: () => Navigator.pop(context, true),
            child: Text(request.confirmLabel),
          ),
        ],
      ),
    ) ?? false;
  }
}

class {{appClass}} extends StatelessWidget {
  const {{appClass}}({this.initialRoute = AppRoutes.{{initialRoute}}, super.key});

  final String initialRoute;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      scaffoldMessengerKey: messengerKey,
      navigatorKey: Get.key,
      navigatorObservers: [GetObserver()],
      title: '{{title}}',
      debugShowCheckedModeBanner: false,
      locale: Nimvello.locale,
      supportedLocales: Nimvello.supportedLocales,
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      initialRoute: initialRoute,
      onGenerateInitialRoutes: (name) => [
        AppRouter.onGenerateRoute(RouteSettings(name: name)),
      ],
      onGenerateRoute: AppRouter.onGenerateRoute,
    );
  }
}
'''
        .replaceAll('{{title}}', title)
        .replaceAll('{{initialRoute}}', initialRoute)
        .replaceAll('{{appClass}}', '${_pascal(packageName)}App');

String _appRoutes(bool withUsers) =>
    '''class AppRoutes {
  static const dashboard = '/dashboard';
${withUsers ? "  static const users = '/users';\n" : ''}}
''';

String _appRouter(bool withUsers) =>
    '''import 'package:material_ui/material_ui.dart';
import 'package:nimvello/nimvello.dart';
import 'package:nimvello_flutter_ui/nimvello_flutter_ui.dart' show AdaptiveShell, ShellDestination;

import '../modules/dashboard/dashboard_module.dart';
import '../modules/dashboard/pages/dashboard_page.dart';
${withUsers ? "import '../modules/users/users_module.dart';\n" : ''}// nimvello:crud-imports
import 'app_routes.dart';

class AppRouter {
  const AppRouter._();

  static Route<dynamic> onGenerateRoute(RouteSettings settings) {
    return switch (settings.name) {
      AppRoutes.dashboard => page(
          settings,
          create: DashboardModule.controller,
          builder: (controller) => _shell(
            AppRoutes.dashboard,
            DashboardPage(controller: controller),
          ),
        ),
${withUsers ? usersRoute : ''}      _ => _crudRoute(settings) ?? MaterialPageRoute<void>(
          settings: settings,
          builder: (_) => UnknownRoutePage(routeName: settings.name),
        ),
    };
  }

  static Route<dynamic>? _crudRoute(RouteSettings settings) {
    final uri = Uri.tryParse(settings.name ?? '');
    if (uri == null || uri.hasScheme || uri.hasAuthority) return null;
    final segments = uri.path.split('/');
    final record = segments.length >= 3 ? segments[2] : '';
    final parsedId = int.tryParse(record, radix: 10);
    final id = parsedId?.toString() == record ? parsedId : null;
    return switch ((segments, id)) {
      // nimvello:crud-routes
      _ => null,
    };
  }

  $_destinationsGetter
    AppRoutes.dashboard: ShellDestination(icon: Icons.dashboard_outlined, label: 'dashboard.title'.trans()),
${withUsers ? usersDestination : ''}    // nimvello:crud-destinations
  };

  static Widget _shell(String route, Widget body) {
    final destinations = _destinations;
    if (destinations.length < 2) return body;
    final routes = destinations.keys.toList();
    final selected = routes.indexOf(route);
    return Builder(
      builder: (context) => AdaptiveShell(
        destinations: destinations.values.toList(),
        selectedIndex: selected,
        onDestinationSelected: (index) {
          if (index == selected) return;
          Navigator.of(context).pushNamedAndRemoveUntil<void>(routes[index], (_) => false);
        },
        body: body,
      ),
    );
  }

  static MaterialPageRoute<void> page<C extends NimvelloController>(
    RouteSettings settings, {
    required C Function() create,
    required Widget Function(C) builder,
  }) {
    return MaterialPageRoute<void>(
      settings: settings,
      builder: (_) => _RouteController(create: create, builder: builder),
    );
  }
}

class _RouteController<C extends NimvelloController> extends StatefulWidget {
  final C Function() create;
  final Widget Function(C) builder;

  const _RouteController({required this.create, required this.builder});

  @override
  State<_RouteController<C>> createState() => _RouteControllerState<C>();
}

class _RouteControllerState<C extends NimvelloController>
    extends State<_RouteController<C>> {
  late final C _controller;

  @override
  void initState() {
    super.initState();
    _controller = widget.create();
    _controller.onStart();
  }

  @override
  void dispose() {
    _controller.onDelete();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(_controller);
}

class UnknownRoutePage extends StatelessWidget {
  final String? routeName;

  const UnknownRoutePage({required this.routeName, super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text('common.route_not_found'.trans())),
      body: Center(child: Text(routeName ?? '')),
    );
  }
}
''';

String _dashboardModule() => '''import 'controllers/dashboard_controller.dart';

class DashboardModule {
  const DashboardModule._();

  static DashboardController controller() => DashboardController();
}
''';

String _dashboardController() => r'''import 'package:nimvello/nimvello.dart';

class DashboardController extends NimvelloController {
  String get apiBaseUrl => Nimvello.config.apiBaseUrl;
}
''';

const _english = '''{
  "common": {
    "route_not_found": "Route not found"
  },
  "dashboard": {
    "title": "Dashboard",
    "api_base_url": "API base URL",
    "next_step": "Next step",
    "next_step_hint": "Run nimvello make:module posts --crud to add a feature to the app navigation."
  }
}
''';

String _dashboardPage(String title) =>
    r'''import 'package:material_ui/material_ui.dart';
import 'package:nimvello/nimvello.dart';

import '../controllers/dashboard_controller.dart';

class DashboardPage extends StatelessWidget {
  final DashboardController controller;

  const DashboardPage({required this.controller, super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text('dashboard.title'.trans())),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: <Widget>[
          Text('{{title}}', style: Theme.of(context).textTheme.headlineMedium),
          const SizedBox(height: 16),
          Card(
            child: ListTile(
              leading: const Icon(Icons.cloud),
              title: Text('dashboard.api_base_url'.trans()),
              subtitle: Text(controller.apiBaseUrl),
            ),
          ),
          Card(
            child: ListTile(
              leading: const Icon(Icons.extension),
              title: Text('dashboard.next_step'.trans()),
              subtitle: Text('dashboard.next_step_hint'.trans()),
            ),
          ),
        ],
      ),
    );
  }
}
'''
        .replaceAll('{{title}}', title);

String _appTheme() => '''import 'package:material_ui/material_ui.dart';

class AppTheme {
  const AppTheme._();

  static ThemeData light() => ThemeData(colorScheme: ColorScheme.fromSeed(seedColor: Colors.indigo));
  static ThemeData dark() => ThemeData(colorScheme: ColorScheme.fromSeed(seedColor: Colors.indigo, brightness: Brightness.dark));
}
''';

String _moduleFactory(String name, String className) =>
    '''import 'controllers/${name}_controller.dart';
import 'data/${name}_remote_data_source.dart';
import 'data/${name}_repository.dart';
import 'services/${name}_service.dart';

class ${className}Module {
  const ${className}Module._();

  static ${className}Controller controller() {
    final dataSource = const ${className}RemoteDataSource();
    final repository = ${className}Repository(dataSource);
    final service = ${className}Service(repository);
    return ${className}Controller(service);
  }
}
''';

String _moduleRoutes(String name, String className, bool crud) {
  final crudRoutes = crud
      ? r'''
  static String show(int id) => '$index/$id';
  static const create = '$index/create';
  static String edit(int id) => '$index/$id/edit';
'''
      : '';
  return '''class ${className}Routes {
  static const index = '/$name';
$crudRoutes}
''';
}

String _model(String className) =>
    r'''class {{className}}Model {
  final int? id;
  final String name;
  final Map<String, dynamic> attributes;

  const {{className}}Model({
    this.id,
    required this.name,
    this.attributes = const <String, dynamic>{},
  });

  factory {{className}}Model.fromJson(Map<String, dynamic> json) {
    return {{className}}Model(
      id: _toInt(json['id']),
      name: json['name']?.toString() ?? '',
      attributes: Map<String, dynamic>.unmodifiable(json),
    );
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      ...attributes,
      'id': id,
      'name': name,
    };
  }

  static int? _toInt(Object? value) {
    if (value == null) return null;
    if (value is int) return value;
    return int.tryParse(value.toString());
  }
}
'''
        .replaceAll('{{className}}', className);

String _remoteDataSource(String name, String className) =>
    r'''import 'package:nimvello/nimvello.dart';

import '../models/{{name}}_model.dart';

class {{className}}RemoteDataSource implements RemoteDataSource<{{className}}Model, int> {
  final String endpoint;

  const {{className}}RemoteDataSource({this.endpoint = '/{{name}}'});

  @override
  Future<List<{{className}}Model>> index() async {
    final response = await Nimvello.api.get<List<{{className}}Model>>(
      endpoint,
      parser: (value) {
        final data = _unwrapData(value);
        final items = data is List ? data : const <Object?>[];
        return items.map(_modelFromJson).toList(growable: false);
      },
    );
    return response.data ?? <{{className}}Model>[];
  }

  @override
  Future<{{className}}Model> show(int id) async {
    final response = await Nimvello.api.get<{{className}}Model>(
      '$endpoint/$id',
      parser: _modelFromJson,
    );
    return response.data ?? {{className}}Model.fromJson(const <String, dynamic>{});
  }

  @override
  Future<{{className}}Model> store(Map<String, dynamic> data) async {
    final response = await Nimvello.api.post<{{className}}Model>(
      endpoint,
      data: data,
      parser: _modelFromJson,
    );
    return response.data ?? {{className}}Model.fromJson(data);
  }

  @override
  Future<{{className}}Model> update(int id, Map<String, dynamic> data) async {
    final response = await Nimvello.api.put<{{className}}Model>(
      '$endpoint/$id',
      data: data,
      parser: _modelFromJson,
    );
    return response.data ?? {{className}}Model.fromJson(<String, dynamic>{...data, 'id': id});
  }

  @override
  Future<void> destroy(int id) async {
    await Nimvello.api.delete<Object?>('$endpoint/$id');
  }

  Object? _unwrapData(Object? value) {
    if (value is Map && value.containsKey('data')) return value['data'];
    return value;
  }

  {{className}}Model _modelFromJson(Object? value) {
    final data = _unwrapData(value);
    if (data is Map) {
      return {{className}}Model.fromJson(Map<String, dynamic>.from(data));
    }
    return {{className}}Model.fromJson(const <String, dynamic>{});
  }
}
'''
        .replaceAll('{{name}}', name)
        .replaceAll('{{className}}', className);

String _repository(String name, String className) =>
    '''import 'package:nimvello/nimvello.dart';

import '../models/${name}_model.dart';

class ${className}Repository implements Repository<${className}Model, int> {
  final RemoteDataSource<${className}Model, int> remoteDataSource;

  const ${className}Repository(this.remoteDataSource);

  @override
  Future<List<${className}Model>> index() => remoteDataSource.index();

  @override
  Future<${className}Model> show(int id) => remoteDataSource.show(id);

  @override
  Future<${className}Model> store(Map<String, dynamic> data) => remoteDataSource.store(data);

  @override
  Future<${className}Model> update(int id, Map<String, dynamic> data) => remoteDataSource.update(id, data);

  @override
  Future<void> destroy(int id) => remoteDataSource.destroy(id);
}
''';

String _service(String name, String className) =>
    '''import '../data/${name}_repository.dart';
import '../models/${name}_model.dart';

class ${className}Service {
  final ${className}Repository repository;

  const ${className}Service(this.repository);

  Future<List<${className}Model>> index() => repository.index();
  Future<${className}Model> show(int id) => repository.show(id);
  Future<${className}Model> store(Map<String, dynamic> data) => repository.store(data);
  Future<${className}Model> update(int id, Map<String, dynamic> data) => repository.update(id, data);
  Future<void> destroy(int id) => repository.destroy(id);
}
''';

String _controller(String name, String className) =>
    r'''import 'package:nimvello/nimvello.dart';

import '../models/{{name}}_model.dart';
import '../services/{{name}}_service.dart';

class {{className}}Controller extends NimvelloFormController {
  final {{className}}Service service;

  {{className}}Controller(this.service);

  Future<List<{{className}}Model>> load() async {
    final result = await run<List<{{className}}Model>>(service.index);
    return result ?? <{{className}}Model>[];
  }

  Future<{{className}}Model?> show(int id) {
    return run<{{className}}Model>(() => service.show(id));
  }

  Future<{{className}}Model?> create(Map<String, dynamic> data) {
    return run<{{className}}Model>(
      () => service.store(data),
      successMessage: '{{className}} created',
    );
  }

  Future<{{className}}Model?> updateRecord(int id, Map<String, dynamic> data) {
    return run<{{className}}Model>(
      () => service.update(id, data),
      successMessage: '{{className}} updated',
    );
  }

  Future<bool> destroy(int id) async {
    final deleted = await run<bool>(
      () async {
        await service.destroy(id);
        return true;
      },
      successMessage: '{{className}} deleted',
    );
    return deleted ?? false;
  }
}
'''
        .replaceAll('{{name}}', name)
        .replaceAll('{{className}}', className);

String _controllerTest(String name, String className, String importBase) =>
    '''
import 'package:flutter_test/flutter_test.dart';

import '$importBase/${name}_module.dart';

void main() {
  test('$className controller starts idle without an error', () {
    final controller = ${className}Module.controller();

    expect(controller.loading.value, isFalse);
    expect(controller.error.value, isEmpty);
    controller.onClose();
  });
}
''';

String _indexPage(
  String name,
  String className,
  String title,
  bool crud,
  bool form,
) {
  final page = _indexPageTemplate(name, className, title, crud);
  if (!form) return page;
  final button =
      "IconButton(tooltip: 'Open form', icon: const Icon(Icons.edit_note), onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const ${className}FormPage()))),";
  return "import '${name}_form_page.dart';\n$page".replaceFirst(
    crud ? 'actions: <Widget>[' : "appBar: AppBar(title: const Text('$title'))",
    crud
        ? 'actions: <Widget>[$button'
        : "appBar: AppBar(title: const Text('$title'), actions: [$button])",
  );
}

String _formController(String className) =>
    '''import 'package:nimvello/nimvello.dart';

class ${className}FormController extends NimvelloFormController {
  bool validate(String name) {
    final error = const NimvelloValidator().required(name);
    setErrors(error == null ? {} : {'name': [error]});
    return error == null;
  }
}
''';

String _formPage(String name, String className, String title) =>
    '''import 'package:material_ui/material_ui.dart';
import 'package:nimvello/nimvello.dart' show Obx;
import '../controllers/${name}_form_controller.dart';

class ${className}FormPage extends StatefulWidget {
  const ${className}FormPage({super.key});
  @override
  State<${className}FormPage> createState() => _${className}FormPageState();
}

class _${className}FormPageState extends State<${className}FormPage> {
  final controller = ${className}FormController();
  final name = TextEditingController();

  @override
  void dispose() {
    name.dispose();
    controller.onClose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('$title form')),
    body: SingleChildScrollView(child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(children: [
        Obx(() => TextField(controller: name, decoration: InputDecoration(
          labelText: 'Name', errorText: controller.firstError('name'),
        ))),
        FilledButton(onPressed: () => controller.validate(name.text), child: const Text('Validate')),
      ]),
    )),
  );
}
''';

String _formControllerTest(String name, String className, String importBase) =>
    '''import 'package:flutter_test/flutter_test.dart';
import '$importBase/controllers/${name}_form_controller.dart';

void main() {
  test('validates the name field', () {
    final controller = ${className}FormController();
    expect(controller.validate('  '), isFalse);
    expect(controller.firstError('name'), isNotNull);
    expect(controller.validate('Example'), isTrue);
    expect(controller.firstError('name'), isNull);
    controller.onClose();
  });
}
''';

String _smallModule(
  String name,
  String className,
  bool crud, {
  bool offline = false,
}) =>
    '''import '${name}_controller.dart';
import '${name}_repository.dart';

class ${className}Module {
  const ${className}Module._();

  static ${className}Controller controller() =>
      ${className}Controller(${offline ? '' : 'const '}${className}Repository());
}

${_withIds(offline, _moduleRoutes(name, className, crud))}''';

String _smallRepository(String name, String className) =>
    '''import 'package:nimvello/nimvello.dart';

import '${name}_model.dart';

class ${className}Repository extends ApiRepository<${className}Model, int> {
  const ${className}Repository() : super('/$name', ${className}Model.fromJson);
}
''';

String _smallController(
  String name,
  String className, {
  bool offline = false,
}) => _withIds(offline, '''import 'package:nimvello/nimvello.dart';

import '${name}_model.dart';
import '${name}_repository.dart';

class ${className}Controller extends NimvelloFormController {
  final ${className}Repository repository;

  ${className}Controller(this.repository);
${offline ? '''

  /// The records on this device, again after every change.
  Stream<List<${className}Model>> watch() => repository.watchAll();

  /// Sends the changes that wait, and brings the server's records.
  Future<void> pull() => run(repository.pull);
''' : '''

  Future<List<${className}Model>> load() async {
    return await run(repository.index) ?? [];
  }
'''}
  Future<${className}Model?> show(int id) {
    return run(() => repository.show(id));
  }

  Future<${className}Model?> create(Map<String, dynamic> data) {
    return run(
      () => repository.store(data),
      successMessage: '$className created',
    );
  }

  Future<${className}Model?> updateRecord(int id, Map<String, dynamic> data) {
    return run(
      () => repository.update(id, data),
      successMessage: '$className updated',
    );
  }

  Future<bool> destroy(int id) async {
    await run(
      () => repository.destroy(id),
      successMessage: '$className deleted',
    );
    return error.value.isEmpty;
  }
}
''');

/// Points the imports of a `--full` page at the files of a small module.
String _smallImports(String name, String page) {
  return page
      .replaceAll("'../controllers/", "'../")
      .replaceAll("'../models/", "'../")
      .replaceAll("'../${name}_routes.dart'", "'../${name}_module.dart'");
}

String _smallIndexPage(
  String name,
  String className,
  String title,
  bool crud,
  bool form,
) {
  final page = _smallImports(
    name,
    _indexPageTemplate(name, className, title, crud),
  );
  if (!form) return page;
  final model = "import '../${name}_model.dart';\n";
  const build = '  @override\n  Widget build(';
  final create =
      '''
  Future<void> _create() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ${className}FormPage(controller: widget.controller),
      ),
    );
    if (!mounted) return;
    setState(() {
      _items = widget.controller.load();
    });
  }

''';
  final appBar = "AppBar(title: const Text('$title')";
  const button =
      "IconButton(tooltip: 'Create', onPressed: _create, icon: const Icon(Icons.add))";
  return page
      .replaceFirst(model, "${model}import '${name}_form_page.dart';\n")
      .replaceFirst(build, '$create$build')
      .replaceFirst(appBar, '$appBar, actions: [$button]');
}

String _smallFormPage(String name, String className, String title) =>
    '''import 'package:material_ui/material_ui.dart';
import 'package:nimvello/nimvello.dart' show Obx;

import '../${name}_controller.dart';
import '../${name}_model.dart';
import '../${name}_module.dart';

/// Creates a record, or edits the one with [id].
class ${className}FormPage extends StatefulWidget {
  final ${className}Controller controller;
  final int? id;

  const ${className}FormPage({required this.controller, this.id, super.key});

  @override
  State<${className}FormPage> createState() => _${className}FormPageState();
}

class _${className}FormPageState extends State<${className}FormPage> {
  final _data = <String, dynamic>{};
  Future<${className}Model?>? _item;

  @override
  void initState() {
    super.initState();
    final id = widget.id;
    if (id != null) _item = widget.controller.show(id);
  }

  Future<void> _save(${className}Model? item) async {
    final controller = widget.controller;
    if (controller.loading.value) return;
    if (!controller.validateForm()) return;
    controller.formKey.currentState!.save();
    final id = widget.id;
    final data = <String, dynamic>{...?item?.toJson(), ..._data};
    final saved = id == null
        ? await controller.create(data)
        : await controller.updateRecord(id, data);
    if (saved == null || !mounted) return;
    if (ModalRoute.of(context)?.isCurrent != true) return;
    final navigator = Navigator.of(context);
    if (navigator.canPop()) {
      navigator.pop();
    } else {
      navigator.pushReplacementNamed<void, void>(${className}Routes.index);
    }
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    final editing = widget.id != null;
    return Scaffold(
      appBar: AppBar(title: Text(editing ? 'Edit $title' : 'Create $title')),
      body: FutureBuilder<${className}Model?>(
        future: _item,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          final item = snapshot.data;
          if (editing && item == null) {
            return Center(child: Text(controller.errorMessage ?? 'Record not found.'));
          }
          return Form(
            key: controller.formKey,
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: <Widget>[
                TextFormField(
                  initialValue: item?.name,
                  decoration: const InputDecoration(labelText: 'Name'),
                  validator: controller.rules('name', 'required|max:255'),
                  onSaved: (value) => _data['name'] = value?.trim(),
                ),
                const SizedBox(height: 16),
                Obx(() => FilledButton(
                  onPressed: controller.loading.value ? null : () => _save(item),
                  child: const Text('Save'),
                )),
              ],
            ),
          );
        },
      ),
    );
  }
}
''';

String _indexPageTemplate(
  String name,
  String className,
  String title,
  bool crud,
) {
  if (!crud) {
    return r'''import 'package:material_ui/material_ui.dart';

import '../controllers/{{name}}_controller.dart';
import '../models/{{name}}_model.dart';

class {{className}}IndexPage extends StatefulWidget {
  final {{className}}Controller controller;

  const {{className}}IndexPage({required this.controller, super.key});

  @override
  State<{{className}}IndexPage> createState() => _{{className}}IndexPageState();
}

class _{{className}}IndexPageState extends State<{{className}}IndexPage> {
  late Future<List<{{className}}Model>> _items;

  @override
  void initState() {
    super.initState();
    _items = widget.controller.load();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('{{title}}')),
      body: FutureBuilder<List<{{className}}Model>>(
        future: _items,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          final items = snapshot.data ?? <{{className}}Model>[];
          if (items.isEmpty) return const Center(child: Text('No records found.'));
          return ListView.separated(
            itemCount: items.length,
            separatorBuilder: (_, _) => const Divider(height: 1),
            itemBuilder: (context, index) {
              final item = items[index];
              return ListTile(title: Text(item.name.isEmpty ? 'Untitled' : item.name));
            },
          );
        },
      ),
    );
  }
}
'''
        .replaceAll('{{name}}', name)
        .replaceAll('{{className}}', className)
        .replaceAll('{{title}}', title);
  }

  return r'''import 'package:material_ui/material_ui.dart';
import 'package:nimvello/nimvello.dart' show Obx;
import 'package:nimvello_flutter_ui/nimvello_flutter_ui.dart'
    show DesignTokens, ResponsiveDataColumn, ResponsiveDataTable;

import '../controllers/{{name}}_controller.dart';
import '../models/{{name}}_model.dart';
import '../{{name}}_routes.dart';

class {{className}}IndexPage extends StatefulWidget {
  final {{className}}Controller controller;

  const {{className}}IndexPage({required this.controller, super.key});

  @override
  State<{{className}}IndexPage> createState() => _{{className}}IndexPageState();
}

class _{{className}}IndexPageState extends State<{{className}}IndexPage> {
  late Future<List<{{className}}Model>> _items;

  @override
  void initState() {
    super.initState();
    _items = widget.controller.load();
  }

  void _refresh() {
    if (widget.controller.loading.value) return;
    setState(() {
      _items = widget.controller.load();
    });
  }

  Future<void> _open(String route) async {
    if (widget.controller.loading.value) return;
    await Navigator.of(context).pushNamed<void>(route);
    if (mounted) _refresh();
  }

  Future<void> _delete(int id) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete this record?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Delete')),
        ],
      ),
    );
    if (confirmed != true || !mounted || widget.controller.loading.value) return;
    final deleted = await widget.controller.destroy(id);
    if (widget.controller.error.value.isNotEmpty) return;
    if (deleted && mounted) _refresh();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tableTheme = theme.extension<DesignTokens>() == null
        ? theme.copyWith(extensions: [
            ...theme.extensions.values,
            theme.brightness == Brightness.dark ? DesignTokens.dark : DesignTokens.light,
          ])
        : theme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('{{title}}'),
        actions: <Widget>[
          IconButton(tooltip: 'Refresh', onPressed: _refresh, icon: const Icon(Icons.refresh)),
          Obx(() => IconButton(
            tooltip: 'Create',
            onPressed: widget.controller.loading.value
                ? null
                : () => _open({{className}}Routes.create),
            icon: const Icon(Icons.add),
          )),
        ],
      ),
      body: FutureBuilder<List<{{className}}Model>>(
        future: _items,
        builder: (context, snapshot) {
          final waiting = snapshot.connectionState == ConnectionState.waiting;
          final error = waiting ? null : widget.controller.errorMessage;
          final table = ResponsiveDataTable<{{className}}Model>(
            rows: snapshot.data ?? const [],
            columns: [
              ResponsiveDataColumn(
                id: 'name',
                label: 'Name',
                cell: (item) => Text(item.name.isEmpty ? 'Untitled' : item.name),
              ),
              ResponsiveDataColumn(
                id: 'id',
                label: 'ID',
                numeric: true,
                cell: (item) => Text(item.id?.toString() ?? '—'),
              ),
            ],
            loading: waiting,
            error: error == null ? null : Text(error),
            empty: const Text('No records found.'),
            rowLabel: (item) => item.name,
            onRowTap: (item) {
              final id = item.id;
              if (id != null) _open({{className}}Routes.show(id));
            },
            rowActions: (item) {
              final id = item.id;
              if (id == null) return const SizedBox.shrink();
              return Wrap(
                spacing: 4,
                children: <Widget>[
                  IconButton(
                    tooltip: 'Edit',
                    onPressed: () => _open({{className}}Routes.edit(id)),
                    icon: const Icon(Icons.edit),
                  ),
                  IconButton(
                    tooltip: 'Delete',
                    onPressed: () => _delete(id),
                    icon: const Icon(Icons.delete_outline),
                  ),
                ],
              );
            },
          );
          return SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Theme(data: tableTheme, child: table),
          );
        },
      ),
    );
  }
}
'''
      .replaceAll('{{name}}', name)
      .replaceAll('{{className}}', className)
      .replaceAll('{{title}}', title);
}

String _showPage(String name, String className, String title) =>
    r'''import 'dart:convert';

import 'package:material_ui/material_ui.dart';

import '../controllers/{{name}}_controller.dart';
import '../models/{{name}}_model.dart';

class {{className}}ShowPage extends StatefulWidget {
  final {{className}}Controller controller;
  final int id;

  const {{className}}ShowPage({required this.controller, required this.id, super.key});

  @override
  State<{{className}}ShowPage> createState() => _{{className}}ShowPageState();
}

class _{{className}}ShowPageState extends State<{{className}}ShowPage> {
  late final Future<{{className}}Model?> _item;

  @override
  void initState() {
    super.initState();
    _item = widget.controller.show(widget.id);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('{{title}} details')),
      body: FutureBuilder<{{className}}Model?>(
        future: _item,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          final item = snapshot.data;
          if (item == null) {
            return Center(child: Text(widget.controller.errorMessage ?? 'Record not found.'));
          }
          return ListView(
            padding: const EdgeInsets.all(16),
            children: <Widget>[
              Text(item.name.isEmpty ? 'Untitled' : item.name, style: Theme.of(context).textTheme.headlineSmall),
              const SizedBox(height: 16),
              SelectableText(const JsonEncoder.withIndent('  ').convert(item.toJson())),
            ],
          );
        },
      ),
    );
  }
}
'''
        .replaceAll('{{name}}', name)
        .replaceAll('{{className}}', className)
        .replaceAll('{{title}}', title);

String _createPage(String name, String className, String title) =>
    r'''import 'package:material_ui/material_ui.dart';
import 'package:nimvello/nimvello.dart' show Obx;

import '../controllers/{{name}}_controller.dart';
import '../{{name}}_routes.dart';

class {{className}}CreatePage extends StatefulWidget {
  final {{className}}Controller controller;

  const {{className}}CreatePage({required this.controller, super.key});

  @override
  State<{{className}}CreatePage> createState() => _{{className}}CreatePageState();
}

class _{{className}}CreatePageState extends State<{{className}}CreatePage> {
  final _nameController = TextEditingController();

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (widget.controller.loading.value || !widget.controller.validateForm()) return;
    final created = await widget.controller.create(<String, dynamic>{
      'name': _nameController.text.trim(),
    });
    if (widget.controller.error.value.isNotEmpty || created == null || !mounted) return;
    if (ModalRoute.of(context)?.isCurrent != true) return;
    final navigator = Navigator.of(context);
    if (navigator.canPop()) {
      navigator.pop();
    } else {
      navigator.pushReplacementNamed<void, void>({{className}}Routes.index);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Create {{title}}')),
      body: Form(
        key: widget.controller.formKey,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: <Widget>[
            TextFormField(
              controller: _nameController,
              decoration: const InputDecoration(labelText: 'Name'),
              validator: widget.controller.rules('name', 'required'),
            ),
            const SizedBox(height: 16),
            Obx(() => FilledButton(
              onPressed: widget.controller.loading.value ? null : _save,
              child: const Text('Save'),
            )),
          ],
        ),
      ),
    );
  }
}
'''
        .replaceAll('{{name}}', name)
        .replaceAll('{{className}}', className)
        .replaceAll('{{title}}', title);

String _editPage(String name, String className, String title) =>
    r'''import 'package:material_ui/material_ui.dart';
import 'package:nimvello/nimvello.dart' show Obx;

import '../controllers/{{name}}_controller.dart';
import '../models/{{name}}_model.dart';
import '../{{name}}_routes.dart';

class {{className}}EditPage extends StatefulWidget {
  final {{className}}Controller controller;
  final int id;

  const {{className}}EditPage({required this.controller, required this.id, super.key});

  @override
  State<{{className}}EditPage> createState() => _{{className}}EditPageState();
}

class _{{className}}EditPageState extends State<{{className}}EditPage> {
  late final Future<{{className}}Model?> _item;
  String? _name;

  @override
  void initState() {
    super.initState();
    _item = widget.controller.show(widget.id);
  }

  Future<void> _save({{className}}Model item) async {
    if (widget.controller.loading.value || !widget.controller.validateForm()) return;
    widget.controller.formKey.currentState?.save();
    final updated = await widget.controller.updateRecord(widget.id, <String, dynamic>{
      ...item.toJson(),
      'name': _name,
    });
    if (widget.controller.error.value.isNotEmpty || updated == null || !mounted) return;
    if (ModalRoute.of(context)?.isCurrent != true) return;
    final navigator = Navigator.of(context);
    if (navigator.canPop()) {
      navigator.pop();
    } else {
      navigator.pushReplacementNamed<void, void>({{className}}Routes.index);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Edit {{title}}')),
      body: FutureBuilder<{{className}}Model?>(
        future: _item,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          final item = snapshot.data;
          if (item == null) {
            return Center(child: Text(widget.controller.errorMessage ?? 'Record not found.'));
          }
          return Form(
            key: widget.controller.formKey,
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: <Widget>[
                TextFormField(
                  initialValue: item.name,
                  decoration: const InputDecoration(labelText: 'Name'),
                  validator: widget.controller.rules('name', 'required'),
                  onSaved: (value) => _name = value?.trim(),
                ),
                const SizedBox(height: 16),
                Obx(() => FilledButton(
                  onPressed: widget.controller.loading.value ? null : () => _save(item),
                  child: const Text('Save'),
                )),
              ],
            ),
          );
        },
      ),
    );
  }
}
'''
        .replaceAll('{{name}}', name)
        .replaceAll('{{className}}', className)
        .replaceAll('{{title}}', title);

String _notificationsFeature() => r'''import 'notifications_binding.dart';
import 'notifications_routes.dart';
import 'presentation/views/notifications_index_page.dart';

class NotificationsFeature {
  const NotificationsFeature._();

  static const route = NotificationsRoutes.index;
  static const binding = NotificationsBinding();

  static NotificationsIndexPage page() {
    return NotificationsIndexPage(controller: binding.controller());
  }
}
''';

String _notificationsBinding() =>
    r'''import 'application/notification_service.dart';
import 'data/adapters/local_notification_adapter.dart';
import 'data/adapters/noop_push_adapter.dart';
import 'data/datasources/notification_remote_datasource.dart';
import 'data/repositories/notification_repository_impl.dart';
import 'presentation/notifications_controller.dart';

class NotificationsBinding {
  const NotificationsBinding();

  NotificationService service() {
    final remoteDataSource = NotificationRemoteDataSource();
    final repository = NotificationRepositoryImpl(remoteDataSource);
    return NotificationService(
      repository: repository,
      pushAdapter: const NoopPushAdapter(),
      localAdapter: const LocalNotificationAdapter(),
    );
  }

  NotificationsController controller() {
    return NotificationsController(service());
  }
}
''';

String _notificationsRoutes() => r'''class NotificationsRoutes {
  static const index = '/notifications';

  static String details(String id) => '$index/$id';
}
''';

String _notificationsController() =>
    r'''import '../application/notification_service.dart';
import '../domain/entities/app_notification.dart';

class NotificationsController {
  final NotificationService service;

  const NotificationsController(this.service);

  Future<void> init() => service.initForUser();
  Future<void> refresh() => service.fetch();
  Future<void> markAsRead(String id) => service.markAsRead(id);
  Future<void> markAllAsRead() => service.markAllAsRead();
  Future<void> handleTap(AppNotification notification) => service.handleTap(notification);
}
''';

String _notificationsIndexPage() =>
    r'''import 'package:material_ui/material_ui.dart';

import '../../domain/entities/app_notification.dart';
import '../notifications_controller.dart';
import '../widgets/notification_badge.dart';
import '../widgets/notification_tile.dart';
import 'notification_details_page.dart';

class NotificationsIndexPage extends StatefulWidget {
  final NotificationsController controller;

  const NotificationsIndexPage({required this.controller, super.key});

  @override
  State<NotificationsIndexPage> createState() => _NotificationsIndexPageState();
}

class _NotificationsIndexPageState extends State<NotificationsIndexPage> {
  bool _loading = true;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      await widget.controller.init();
    } catch (error) {
      _error = error;
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _open(AppNotification notification) async {
    await widget.controller.handleTap(notification);
    if (!mounted) return;
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => NotificationDetailsPage(notification: notification),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Notifications'),
        actions: <Widget>[
          NotificationBadge(countListenable: widget.controller.service.unreadCount),
          IconButton(
            tooltip: 'Mark all read',
            onPressed: () => widget.controller.markAllAsRead(),
            icon: const Icon(Icons.done_all),
          ),
        ],
      ),
      body: _buildBody(),
    );
  }

  Widget _buildBody() {
    if (_loading) return const Center(child: CircularProgressIndicator());
    final error = _error;
    if (error != null) return Center(child: Text(error.toString()));

    return ValueListenableBuilder<List<AppNotification>>(
      valueListenable: widget.controller.service.notifications,
      builder: (context, notifications, _) {
        if (notifications.isEmpty) {
          return RefreshIndicator(
            onRefresh: () => widget.controller.refresh(),
            child: ListView(
              children: const <Widget>[
                SizedBox(height: 160),
                Center(child: Text('No notifications yet.')),
              ],
            ),
          );
        }
        return RefreshIndicator(
          onRefresh: () => widget.controller.refresh(),
          child: ListView.separated(
            itemCount: notifications.length,
            separatorBuilder: (_, __) => const Divider(height: 1),
            itemBuilder: (context, index) {
              final notification = notifications[index];
              return NotificationTile(
                notification: notification,
                onTap: () => _open(notification),
                onMarkRead: () => widget.controller.markAsRead(notification.id),
              );
            },
          ),
        );
      },
    );
  }
}
''';

String _notificationDetailsPage() =>
    r'''import 'package:material_ui/material_ui.dart';

import '../../domain/entities/app_notification.dart';

class NotificationDetailsPage extends StatelessWidget {
  final AppNotification notification;

  const NotificationDetailsPage({required this.notification, super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Notification')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: <Widget>[
          Text(notification.title, style: Theme.of(context).textTheme.headlineSmall),
          const SizedBox(height: 8),
          Text(notification.body),
          const SizedBox(height: 16),
          if (notification.route != null) Text('Route: ${notification.route}'),
          if (notification.feature != null) Text('Feature: ${notification.feature}'),
          if (notification.permission != null) Text('Permission: ${notification.permission}'),
        ],
      ),
    );
  }
}
''';

String _notificationTile() => r'''import 'package:material_ui/material_ui.dart';

import '../../domain/entities/app_notification.dart';

class NotificationTile extends StatelessWidget {
  final AppNotification notification;
  final VoidCallback? onTap;
  final VoidCallback? onMarkRead;

  const NotificationTile({
    required this.notification,
    this.onTap,
    this.onMarkRead,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    return ListTile(
      leading: Icon(notification.isRead ? Icons.notifications_none : Icons.notifications_active),
      title: Text(notification.title),
      subtitle: Text(notification.body),
      onTap: onTap,
      trailing: notification.isRead
          ? null
          : TextButton(onPressed: onMarkRead, child: const Text('Read')),
    );
  }
}
''';

String _notificationBadge() =>
    r'''import 'package:material_ui/material_ui.dart';

class NotificationBadge extends StatelessWidget {
  final ValueListenable<int> countListenable;

  const NotificationBadge({required this.countListenable, super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: countListenable,
      builder: (context, count, _) {
        if (count == 0) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Center(child: Text(count > 99 ? '99+' : '$count')),
        );
      },
    );
  }
}
''';

String _notificationService() => r'''import 'package:flutter/foundation.dart';

import '../data/adapters/local_notification_adapter.dart';
import '../data/adapters/push_adapter.dart';
import '../domain/entities/app_notification.dart';
import '../domain/repositories/notification_repository.dart';

class NotificationService {
  final NotificationRepository repository;
  final PushAdapter pushAdapter;
  final LocalNotificationAdapter localAdapter;

  final ValueNotifier<List<AppNotification>> notifications = ValueNotifier(<AppNotification>[]);
  final ValueNotifier<int> unreadCount = ValueNotifier<int>(0);
  final ValueNotifier<bool> permissionGranted = ValueNotifier<bool>(false);
  final ValueNotifier<String?> pushToken = ValueNotifier<String?>(null);
  final ValueNotifier<bool> initialized = ValueNotifier<bool>(false);

  NotificationService({
    required this.repository,
    required this.pushAdapter,
    required this.localAdapter,
  });

  Future<void> initForUser() async {
    permissionGranted.value = await pushAdapter.requestPermission();
    pushToken.value = await pushAdapter.registerDeviceToken();
    await fetch();
    initialized.value = true;
  }

  Future<void> disposeForUser() async {
    await pushAdapter.dispose();
    notifications.value = <AppNotification>[];
    unreadCount.value = 0;
    pushToken.value = null;
    initialized.value = false;
  }

  Future<void> fetch() async {
    final items = await repository.fetch();
    notifications.value = items;
    unreadCount.value = items.where((item) => !item.isRead).length;
  }

  Future<void> markAsRead(String id) async {
    await repository.markAsRead(id);
    notifications.value = notifications.value
        .map((item) => item.id == id ? item.copyWith(readAt: DateTime.now()) : item)
        .toList(growable: false);
    unreadCount.value = notifications.value.where((item) => !item.isRead).length;
  }

  Future<void> markAllAsRead() async {
    await repository.markAllAsRead();
    final now = DateTime.now();
    notifications.value = notifications.value
        .map((item) => item.isRead ? item : item.copyWith(readAt: now))
        .toList(growable: false);
    unreadCount.value = 0;
  }

  Future<void> showLocal({required String title, required String body, Map<String, Object?> data = const <String, Object?>{}}) {
    return localAdapter.show(title: title, body: body, data: data);
  }

  Future<void> scheduleLocal({required String id, required String title, required String body, required DateTime dateTime}) {
    return localAdapter.schedule(id: id, title: title, body: body, dateTime: dateTime);
  }

  Future<void> cancelLocal(String id) => localAdapter.cancel(id);
  Future<void> cancelAllLocal() => localAdapter.cancelAll();

  Future<void> handleTap(AppNotification notification) async {
    if (!notification.isRead) await markAsRead(notification.id);
  }
}
''';

String _notificationRepositoryContract() =>
    r'''import '../entities/app_notification.dart';
import '../entities/device_token.dart';

abstract class NotificationRepository {
  Future<List<AppNotification>> fetch();
  Future<void> markAsRead(String id);
  Future<void> markAllAsRead();
  Future<void> registerDevice(DeviceToken token);
  Future<void> unregisterDevice(String token);
}
''';

String _appNotificationEntity() => r'''class AppNotification {
  final String id;
  final String type;
  final String title;
  final String body;
  final String? feature;
  final String? permission;
  final String? route;
  final Map<String, Object?> data;
  final DateTime? readAt;
  final DateTime? createdAt;

  const AppNotification({
    required this.id,
    required this.type,
    required this.title,
    required this.body,
    this.feature,
    this.permission,
    this.route,
    this.data = const <String, Object?>{},
    this.readAt,
    this.createdAt,
  });

  bool get isRead => readAt != null;

  factory AppNotification.fromJson(Map<String, Object?> json) {
    return AppNotification(
      id: json['id']?.toString() ?? '',
      type: json['type']?.toString() ?? 'in_app',
      title: json['title']?.toString() ?? '',
      body: json['body']?.toString() ?? '',
      feature: json['feature']?.toString(),
      permission: json['permission']?.toString(),
      route: json['route']?.toString(),
      data: _map(json['data']),
      readAt: _date(json['read_at']),
      createdAt: _date(json['created_at']),
    );
  }

  AppNotification copyWith({DateTime? readAt}) {
    return AppNotification(
      id: id,
      type: type,
      title: title,
      body: body,
      feature: feature,
      permission: permission,
      route: route,
      data: data,
      readAt: readAt ?? this.readAt,
      createdAt: createdAt,
    );
  }

  Map<String, Object?> toJson() => <String, Object?>{
        'id': id,
        'type': type,
        'title': title,
        'body': body,
        'feature': feature,
        'permission': permission,
        'route': route,
        'data': data,
        'read_at': readAt?.toIso8601String(),
        'created_at': createdAt?.toIso8601String(),
      };

  static Map<String, Object?> _map(Object? value) {
    if (value is Map) return Map<String, Object?>.from(value);
    return const <String, Object?>{};
  }

  static DateTime? _date(Object? value) {
    if (value == null) return null;
    return DateTime.tryParse(value.toString());
  }
}
''';

String _pushMessageEntity() => r'''class PushMessage {
  final String title;
  final String body;
  final Map<String, Object?> data;

  const PushMessage({
    required this.title,
    required this.body,
    this.data = const <String, Object?>{},
  });
}
''';

String _deviceTokenEntity() => r'''class DeviceToken {
  final String token;
  final String platform;
  final String provider;

  const DeviceToken({
    required this.token,
    required this.platform,
    this.provider = 'fcm',
  });

  Map<String, Object?> toJson() => <String, Object?>{
        'token': token,
        'platform': platform,
        'provider': provider,
      };
}
''';

String _notificationRepositoryImpl() =>
    r'''import '../../domain/entities/app_notification.dart';
import '../../domain/entities/device_token.dart';
import '../../domain/repositories/notification_repository.dart';
import '../datasources/notification_remote_datasource.dart';

class NotificationRepositoryImpl implements NotificationRepository {
  final NotificationRemoteDataSource remoteDataSource;

  const NotificationRepositoryImpl(this.remoteDataSource);

  @override
  Future<List<AppNotification>> fetch() => remoteDataSource.fetch();

  @override
  Future<void> markAsRead(String id) => remoteDataSource.markAsRead(id);

  @override
  Future<void> markAllAsRead() => remoteDataSource.markAllAsRead();

  @override
  Future<void> registerDevice(DeviceToken token) => remoteDataSource.registerDevice(token);

  @override
  Future<void> unregisterDevice(String token) => remoteDataSource.unregisterDevice(token);
}
''';

String _notificationRemoteDataSource() =>
    r'''import 'package:nimvello/nimvello.dart';

import '../../domain/entities/app_notification.dart';
import '../../domain/entities/device_token.dart';

class NotificationRemoteDataSource {
  final String notificationsEndpoint;
  final String deviceEndpoint;

  const NotificationRemoteDataSource({
    this.notificationsEndpoint = '/notifications',
    this.deviceEndpoint = '/devices',
  });

  Future<List<AppNotification>> fetch() async {
    final response = await Nimvello.api.get<List<AppNotification>>(
      notificationsEndpoint,
      parser: (value) {
        final data = _unwrapData(value);
        final items = data is List ? data : const <Object?>[];
        return items.map(_notificationFromJson).toList(growable: false);
      },
    );
    return response.data ?? <AppNotification>[];
  }

  Future<void> markAsRead(String id) async {
    await Nimvello.api.patch<Object?>('$notificationsEndpoint/$id/read');
  }

  Future<void> markAllAsRead() async {
    await Nimvello.api.patch<Object?>('$notificationsEndpoint/read-all');
  }

  Future<void> registerDevice(DeviceToken token) async {
    await Nimvello.api.post<Object?>(deviceEndpoint, data: token.toJson());
  }

  Future<void> unregisterDevice(String token) async {
    await Nimvello.api.delete<Object?>(deviceEndpoint, data: <String, Object?>{'token': token});
  }

  Object? _unwrapData(Object? value) {
    if (value is Map && value.containsKey('data')) return value['data'];
    return value;
  }

  AppNotification _notificationFromJson(Object? value) {
    final data = _unwrapData(value);
    if (data is Map) return AppNotification.fromJson(Map<String, Object?>.from(data));
    return const AppNotification(id: '', type: 'in_app', title: '', body: '');
  }
}
''';

String _pushAdapter() => r'''abstract class PushAdapter {
  Future<bool> requestPermission();
  Future<String?> registerDeviceToken();
  Future<void> dispose();
}
''';

String _fcmPushAdapter() => r'''import 'push_adapter.dart';

class FcmPushAdapter implements PushAdapter {
  const FcmPushAdapter();

  @override
  Future<bool> requestPermission() async {
    // Placeholder: add firebase_messaging in the app, then request permission here.
    return false;
  }

  @override
  Future<String?> registerDeviceToken() async {
    // Placeholder: return FirebaseMessaging.instance.getToken() when FCM is configured.
    return null;
  }

  @override
  Future<void> dispose() async {}
}
''';

String _localNotificationAdapter() => r'''class LocalNotificationAdapter {
  const LocalNotificationAdapter();

  Future<void> show({required String title, required String body, Map<String, Object?> data = const <String, Object?>{}}) async {
    // Placeholder: wire flutter_local_notifications here when local tray display is enabled.
  }

  Future<void> schedule({required String id, required String title, required String body, required DateTime dateTime}) async {
    // Placeholder: schedule with flutter_local_notifications if your app needs reminders.
  }

  Future<void> cancel(String id) async {}
  Future<void> cancelAll() async {}
}
''';

String _noopPushAdapter() => r'''import 'push_adapter.dart';

class NoopPushAdapter implements PushAdapter {
  const NoopPushAdapter();

  @override
  Future<bool> requestPermission() async => true;

  @override
  Future<String?> registerDeviceToken() async => null;

  @override
  Future<void> dispose() async {}
}
''';

String _firebaseMessagingServiceWorker() => r'''importScripts('https://www.gstatic.com/firebasejs/10.0.0/firebase-app-compat.js');
importScripts('https://www.gstatic.com/firebasejs/10.0.0/firebase-messaging-compat.js');

firebase.initializeApp({
  apiKey: 'YOUR_API_KEY',
  authDomain: 'YOUR_PROJECT.firebaseapp.com',
  projectId: 'YOUR_PROJECT_ID',
  messagingSenderId: 'YOUR_SENDER_ID',
  appId: 'YOUR_APP_ID',
});

const messaging = firebase.messaging();

messaging.onBackgroundMessage((payload) => {
  const notification = payload.notification || {};
  self.registration.showNotification(notification.title || 'Notification', {
    body: notification.body || '',
    data: payload.data || {},
  });
});
''';

void _writeNotificationsAi() {
  _write(p.join('.ai', 'notifications.md'), '''# Notification Architecture

Nimvello notifications use:

- NotificationService as the single source of truth.
- NotificationRepository for Laravel API access.
- FcmPushAdapter for remote push when Firebase is configured.
- LocalNotificationAdapter for local display.
- NoopPushAdapter for mock/noop mode during local development.
- Feature-aware routing and permission-aware display.

Rules:

- Do not store notification state in controllers.
- Do not directly use FirebaseMessaging inside views/controllers.
- Do not directly use FlutterLocalNotificationsPlugin inside views/controllers.
- Use Nimvello.notify when the runtime facade is available, otherwise inject NotificationService from the generated binding.
''');
}

void _writePushReminderDocs({
  required bool includeFcm,
  required bool includeLocal,
}) {
  _write(
    p.join('docs', 'reminders', 'android.md'),
    _androidReminder(includeFcm: includeFcm),
  );
  _write(
    p.join('docs', 'reminders', 'ios.md'),
    _iosReminder(includeFcm: includeFcm),
  );
  _write(
    p.join('docs', 'reminders', 'web.md'),
    _webReminder(includeFcm: includeFcm),
  );
  _write(
    p.join('docs', 'reminders', 'laravel.md'),
    _laravelReminder(includeFcm: includeFcm, includeLocal: includeLocal),
  );
}

String _androidReminder({required bool includeFcm}) =>
    '''# Android Notification Setup Reminder

- Add `android/app/google-services.json` when using FCM.
- Confirm Android Gradle plugin and Google Services plugin setup if FCM is enabled: $includeFcm.
- Add Android 13 notification permission: `<uses-permission android:name="android.permission.POST_NOTIFICATIONS"/>`.
- Create a default notification channel before showing local/foreground notifications.
- Keep `NoopPushAdapter` bound for mock/noop mode until Firebase credentials are ready.
''';

String _iosReminder({required bool includeFcm}) =>
    '''# iOS Notification Setup Reminder

- Add `ios/Runner/GoogleService-Info.plist` when using FCM.
- Enable Push Notifications capability if FCM is enabled: $includeFcm.
- Enable Background Modes -> Remote notifications for remote push.
- Upload APNs key to Firebase Console for FCM delivery.
- Request notification permission after login or at a clear user action.
- Keep `NoopPushAdapter` bound for mock/noop mode until APNs/FCM setup is ready.
''';

String _webReminder({required bool includeFcm}) =>
    '''# Web Notification Setup Reminder

- `web/firebase-messaging-sw.js` is generated for FCM installs: $includeFcm.
- Replace placeholder Firebase config values before production use.
- Add Firebase config to `web/index.html` if your app initializes Firebase on web.
- Configure a Web Push certificate / VAPID key in Firebase Console.
- Use mock/noop mode for local development when no browser push credentials exist.
''';

String _laravelReminder({
  required bool includeFcm,
  required bool includeLocal,
}) =>
    '''# Laravel Notification Setup Reminder

- Laravel remains notification source of truth.
- Provide endpoints for `/notifications`, `/notifications/{id}/read`, `/notifications/read-all`, and `/devices`.
- Store `type`, `feature`, `permission`, `title`, `body`, `route`, `data`, `read_at`, and timestamps.
- Register device tokens only when FCM is enabled: $includeFcm.
- Local-only install writes app placeholders and does not require FCM server credentials: $includeLocal.
- Mock/noop mode should return stable notification JSON without sending real push.
''';

String _pascal(String value) {
  return value
      .split(RegExp(r'[_\-\s]+'))
      .where((part) => part.isNotEmpty)
      .map((part) => part[0].toUpperCase() + part.substring(1))
      .join();
}

String _snake(String value) {
  final normalized = value
      .trim()
      .replaceAllMapped(
        RegExp(r'([a-z0-9])([A-Z])'),
        (match) => '${match[1]}_${match[2]}',
      )
      .replaceAll(RegExp(r'[^A-Za-z0-9]+'), '_')
      .replaceAll(RegExp(r'_+'), '_')
      .replaceAll(RegExp(r'^_|_$'), '')
      .toLowerCase();
  if (normalized.isEmpty) {
    _fail('Name must contain at least one letter or number.');
  }
  if (RegExp(r'^[0-9]').hasMatch(normalized)) return 'app_$normalized';
  return normalized;
}

String _title(String value) {
  return value
      .split('_')
      .where((part) => part.isNotEmpty)
      .map((part) => part[0].toUpperCase() + part.substring(1))
      .join(' ');
}

/// The Git repository this CLI was activated from, read from the lockfile
/// that pub keeps beside the tool.
NimvelloGitSource? _gitSource() {
  final config = Platform.packageConfig;
  final starts = [
    if (config != null) p.dirname(_filePath(config)),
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
String _filePath(String location) => location.startsWith('file:')
    ? Uri.parse(location).toFilePath()
    : p.absolute(location);

String? _nimvelloPackagePath(String generatedRoot) {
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

void _write(String path, String content) {
  final file = File(path);
  file.parent.createSync(recursive: true);
  file.writeAsStringSync(content);
}

Never _fail(String message) {
  stderr.writeln(message);
  exitCode = 64;
  throw const _CliExit();
}

class _CliExit implements Exception {
  const _CliExit();
}
