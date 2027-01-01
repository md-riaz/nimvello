import 'dart:convert';
import 'dart:io';

import 'package:nimvello_cli/nimvello_cli.dart';
import 'package:nimvello_cli/src/launch_screen.dart';
import 'package:nimvello_cli/src/linux_runner.dart';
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
        _makeAgents(arguments.skip(1).toList());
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

void _makeAgents(List<String> arguments) {
  final args = _Args(arguments)..parse(flags: {'dry-run'}, maxPositional: 0);
  final file = File(p.join(Directory.current.path, 'AGENTS.md'));
  final existing = file.existsSync() ? file.readAsStringSync() : '';
  final updated = upsertNimvelloAgentsSection(existing);
  if (updated == existing) {
    stdout.writeln('AGENTS.md is already up to date.');
    return;
  }
  final dryRun = args.flag('dry-run');
  if (!dryRun) file.writeAsStringSync(updated);
  stdout.writeln(
    existing.isEmpty
        ? '${dryRun ? 'Would create' : 'Created'} AGENTS.md with the Nimvello section.'
        : '${dryRun ? 'Would update' : 'Updated'} the Nimvello section in AGENTS.md.',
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
  _write(
    path,
    '''// Flutter UI re-exports material_ui; the direct import is kept on purpose.
// ignore: unnecessary_import
import 'package:material_ui/material_ui.dart';
import 'package:nimvello_flutter_ui/nimvello_flutter_ui.dart';

class AppTheme {
  const AppTheme._();

  static ThemeData light() => ThemePreset.$preset.light($fontArgument);
  static ThemeData dark() => ThemePreset.$preset.dark($fontArgument);
}
''',
  );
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
  _readLanguageFile(source);
  if (File(target).existsSync()) {
    _readLanguageFile(File(target));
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

/// Paints the launch screens that `flutter create` wrote in [root] like the
/// theme of the app. See `launch_screen.dart`.
void _colorLaunchScreens(String root) {
  void edit(String path, String? Function(String) change) {
    final file = File(path);
    if (!file.existsSync()) return;
    final changed = change(file.readAsStringSync());
    if (changed != null) file.writeAsStringSync(changed);
  }

  void add(String path, String content) {
    final file = File(path);
    if (!file.existsSync()) {
      file
        ..createSync(recursive: true)
        ..writeAsStringSync(content);
    }
  }

  void addColor(String folder, String hex) {
    final directory = Directory(folder);
    final defined =
        directory.existsSync() &&
        directory.listSync().whereType<File>().any(
          (file) =>
              file.path.endsWith('.xml') &&
              definesAndroidLaunchColor(file.readAsStringSync()),
        );
    if (!defined) {
      add(p.join(folder, androidLaunchColorsFile), androidLaunchColors(hex));
    }
  }

  final res = p.join(root, 'android', 'app', 'src', 'main', 'res');
  if (Directory(res).existsSync()) {
    addColor(p.join(res, 'values'), launchColorLight);
    addColor(p.join(res, 'values-night'), launchColorDark);
    for (final folder in ['drawable', 'drawable-v21']) {
      edit(
        p.join(res, folder, 'launch_background.xml'),
        androidLaunchBackground,
      );
    }
    for (final folder in ['values', 'values-night']) {
      final styles = p.join(res, folder, 'styles.xml');
      edit(styles, androidStyles);
      if (!File(styles).existsSync()) continue;
      final v31 = androidStylesV31(File(styles).readAsStringSync());
      if (v31 != null) add(p.join(res, '$folder-v31', 'styles.xml'), v31);
    }
  }

  final runner = p.join(root, 'ios', 'Runner');
  final storyboard = File(
    p.join(runner, 'Base.lproj', 'LaunchScreen.storyboard'),
  );
  if (storyboard.existsSync()) {
    final changed = iosLaunchStoryboard(storyboard.readAsStringSync());
    if (changed != null) {
      storyboard.writeAsStringSync(changed);
      add(
        p.join(
          runner,
          'Assets.xcassets',
          'LaunchBackground.colorset',
          'Contents.json',
        ),
        iosLaunchColorSet(),
      );
    }
  }

  edit(p.join(root, 'web', 'index.html'), webLaunchBackground);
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
  // `flutter create` writes a README too, so ask before it runs.
  final readme = File(p.join(root.path, 'README.md'));
  final keepReadme = readme.existsSync();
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
    _colorLaunchScreens(root.path);
    final runner = File(p.join(root.path, linuxRunnerCMake));
    if (runner.existsSync()) {
      final linked = linkSystemUnwinder(runner.readAsStringSync());
      if (linked != null) runner.writeAsStringSync(linked);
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
  if (!keepReadme) _write(readme.path, _readme(title));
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

void _makeModule(List<String> raw) {
  final parsed = _Args(raw)
    ..parse(
      flags: {'crud', 'form', 'full', 'offline'},
      maxPositional: raw.length,
    );
  if (parsed.json) _invalid('Unknown option: --json');
  for (final arg in parsed.positional) {
    if (arg.startsWith('-')) _invalid('Unknown option: $arg');
  }
  if (parsed.positional.isEmpty) _fail('Missing module name.');
  final appPubspec = File('pubspec.yaml');
  if (!appPubspec.existsSync()) {
    _fail('Run this inside a Nimvello app (no pubspec.yaml found).');
  }
  if (!pubspecDeclaresDependency(appPubspec.readAsStringSync(), 'nimvello')) {
    _fail('Run this inside a Nimvello app: `nimvello` is not in dependencies.');
  }
  // The name comes first, then the fields, wherever the flags were written.
  final args = [...parsed.positional, ...raw.where((a) => a.startsWith('--'))];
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
  final formRoute = _FormRoute(name, className, full: full);
  final controllerPath = full
      ? 'controllers/${name}_controller.dart'
      : '${name}_controller.dart';
  final controllerFile = File(p.join(base, controllerPath));
  final translator = _Translator(
    controllerFile,
    fieldTexts(name, moduleTexts(name, className, title), fields),
  );
  // Only after the language files were read, so a malformed one stops the
  // command before anything changes.
  if (args.contains('--offline')) _installForOffline();
  final plainController = full
      ? _controller(name, className)
      : _smallController(name, className, offline: offline);
  // As it will be written, to compare with the file that is there.
  final controllerSource = translator.translate({'': plainController})['']!;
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
  // A small module's form page needs the results of its controller. One from an
  // earlier version returns the values themselves.
  if (form &&
      !full &&
      controllerFile.existsSync() &&
      !File(p.join(base, 'pages', '${name}_form_page.dart')).existsSync() &&
      !_returnsResults(controllerFile.readAsStringSync(), const [
        'show',
        'create',
        'updateRecord',
      ])) {
    stdout.writeln(
      'Kept existing module $name. The form page needs show, create and '
      'updateRecord of ${controllerFile.path} to return Future<Result<...>>. '
      'Change them, then run the command again.',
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
      controllerPath: plainController,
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
      controllerPath: plainController,
      if (crud || form)
        'pages/${name}_form_page.dart': _withIds(
          offline,
          _smallFormPage(name, className, title, offline: offline),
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
  final plain = {
    for (final MapEntry(:key, :value) in sources.entries)
      key: withFields(value, fields),
  };
  // A rerun that adds no file keeps the module, so also its language files.
  if (sources.keys.any((path) => !File(p.join(base, path)).existsSync())) {
    translator.addTextsOf(plain);
  }
  final files = translator.translate(plain);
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
  final kept = <String>{};
  for (final entry in files.entries) {
    final path = p.join(base, entry.key);
    final wireForm = form && entry.key == indexPath;
    if (!_writeModuleFile(
      path,
      entry.value,
      replaceExact: wireForm
          ? translator.translate({
              '': indexTemplate(name, className, title, crud, false),
            })['']
          : null,
    )) {
      kept.add(entry.key);
      if (wireForm) {
        stdout.writeln(
          'If the form is not already linked, add an Open form button to '
          'AppBar.actions in $path and use this as its onPressed callback, '
          'with Nimvello imported from package:nimvello/nimvello.dart:\n'
          "() => Nimvello.nav.to<void>('${formRoute.path}')",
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
      retainedSource: kept.isNotEmpty,
    );
  }
  if (form) {
    // The route builds the page, and in a small module its controller.
    _wireFormRoute(
      formRoute,
      compatible:
          !kept.contains('pages/${name}_form_page.dart') &&
          (full || !kept.contains(routesPath)),
    );
  }
  _addToModuleMap(name, '/$name');
  stdout.writeln('Created ${crud ? 'CRUD ' : ''}module: $name');
  if (args.contains('--offline')) stdout.writeln(offlineServerContract(name));
}

/// The route of the page that `make:module --form` adds, with what
/// `app_router.dart` needs to open it.
class _FormRoute {
  _FormRoute(String name, String className, {required bool full})
    // In a `--full` module, `/create` belongs to the CRUD create page.
    : path = '/$name/${full ? 'form' : 'create'}',
      pattern = "(['', '$name', '${full ? 'form' : 'create'}'], _)",
      page = '${className}FormPage',
      imports = [
        if (!full) "import '../modules/$name/${name}_module.dart';",
        "import '../modules/$name/pages/${name}_form_page.dart';",
      ].join('\n'),
      builder = full
          ? '''MaterialPageRoute<void>(
        settings: settings,
        builder: (_) => const ${className}FormPage(),
      )'''
          : '''page(
        settings,
        create: ${className}Module.controller,
        builder: (controller) => ${className}FormPage(controller: controller),
      )''';

  final String path;
  final String pattern;
  final String page;
  final String imports;
  final String builder;

  String get routeCase => '      $pattern => $builder,';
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

/// Whether [source] declares each of [methods] to return a `Future<Result>`.
bool _returnsResults(String source, List<String> methods) => methods.every(
  (method) =>
      RegExp('Future<\\s*Result\\s*<[^;{}()]*>\\s*>\\s+$method\\s*\\(')
          .hasMatch(source),
);

/// Installs the packages that an offline module uses, if the app lacks them.
void _installForOffline() {
  final pubspec = File('pubspec.yaml');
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
///
/// The language files are read here, before the command changes anything.
class _Translator {
  _Translator(File made, this.texts)
    : _files =
          File(p.join('lang', 'en.json')).existsSync() &&
              (!made.existsSync() ||
                  made.readAsStringSync().contains('.trans('))
          ? {
              for (final file in Directory('lang').listSync().whereType<File>())
                if (p.extension(file.path) == '.json')
                  file.path: _readLanguageFile(file),
            }
          : null;

  final Map<String, String> texts;

  /// The content of each language file by path, or `null` without translations.
  final Map<String, Map<String, dynamic>>? _files;

  /// [sources] with their texts read from `lang/`. Writes nothing.
  Map<String, String> translate(Map<String, String> sources) {
    if (_files == null) return sources;
    final used = usedTexts(sources.values, texts);
    return {
      for (final MapEntry(:key, :value) in sources.entries)
        key: translateSource(value, used),
    };
  }

  /// Adds the texts that the plain [sources] have to every language file.
  void addTextsOf(Map<String, String> sources) {
    final used = usedTexts(sources.values, texts);
    for (final MapEntry(key: path, value: lang) in (_files ?? {}).entries) {
      _write(
        path,
        '${const JsonEncoder.withIndent('  ').convert(addTexts(lang, used))}\n',
      );
    }
  }
}

Map<String, dynamic> _readLanguageFile(File file) {
  try {
    // Decoded here, so that other bytes than UTF-8 are a FormatException too.
    final content = jsonDecode(utf8.decode(file.readAsBytesSync()));
    if (content is Map<String, dynamic>) return content;
  } on FormatException {
    // Reported below.
  }
  _fail(
    '${file.path} is not a JSON object. Fix it and run this again. '
    'Nothing was changed.',
  );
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
  var source = _readRouter(path);
  // A small module that had only `--form` has the create route already, in the
  // exact words of the CLI. The CRUD routes replace it.
  if (!full) {
    final form = _FormRoute(name, className, full: false);
    final newline = source.contains('\r\n') ? '\r\n' : '\n';
    final added = [
      for (final text in [form.imports, form.routeCase])
        '${text.replaceAll('\n', newline)}$newline',
    ];
    if (added.every(source.contains)) {
      for (final text in added) {
        source = source.replaceFirst(text, '');
      }
    }
  }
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
  // Only looks for the name. A module with plain texts does not read lang/, so
  // a file that is not UTF-8 must not stop it here.
  final english = File(p.join('lang', 'en.json'));
  final translated =
      source.contains(_destinationsGetter) &&
      english.existsSync() &&
      utf8
          .decode(english.readAsBytesSync(), allowMalformed: true)
          .contains('"$name"');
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
  final updated = _insertAtMarkers(source, {
    _crudImportsMarker: imports,
    _crudRoutesMarker: routes,
    _crudDestinationsMarker: destination,
  });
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
      updated == null) {
    stdout.writeln(
      'Register /$name, /$name/create, /$name/<id> and '
      '/$name/<id>/edit in your app router using ${className}Module.controller. '
      'See the manual routing steps in the Nimvello scaffolding docs.',
    );
    return;
  }
  file.writeAsStringSync(updated);
  stdout.writeln('Registered /$name in $path and the app navigation.');
}

String _readRouter(String path) =>
    FileSystemEntity.typeSync(path, followLinks: false) ==
        FileSystemEntityType.file
    ? File(path).readAsStringSync()
    : '';

/// [source] with each text of [inserts] above its marker line, or `null` when a
/// marker is not there exactly once.
String? _insertAtMarkers(String source, Map<String, String> inserts) {
  final newline = source.contains('\r\n') ? '\r\n' : '\n';
  var updated = source;
  for (final MapEntry(key: marker, value: text) in inserts.entries) {
    final line = RegExp('^${RegExp.escape(marker)}(?=\\r?\$)', multiLine: true);
    if (line.allMatches(source).length != 1) return null;
    updated = updated.replaceFirst(
      line,
      '${text.replaceAll('\n', newline)}$newline$marker',
    );
  }
  return updated;
}

void _wireFormRoute(_FormRoute route, {required bool compatible}) {
  final path = p.join('lib', 'app', 'routes', 'app_router.dart');
  final source = _readRouter(path);
  if (source.contains(route.pattern) && source.contains(route.page)) {
    stdout.writeln('The route ${route.path} is already registered.');
    return;
  }
  final updated = _insertAtMarkers(source, {
    // The CRUD routes of a --full module do not import the form page.
    _crudImportsMarker: route.imports,
    _crudRoutesMarker: route.routeCase,
  });
  final taken = RegExp('''["']${route.path}["'/?]''');
  if (!compatible ||
      updated == null ||
      source.contains(route.pattern) ||
      !source.contains('return switch ((segments, id)) {') ||
      taken.hasMatch(source) ||
      taken.hasMatch(
        _readIfExists(File(p.join('lib', 'app', 'routes', 'app_routes.dart'))),
      )) {
    stdout.writeln(
      'Register ${route.path} in your app router. A newly generated index '
      'page opens the form there. In a generated router, this case does it:\n'
      '${route.routeCase}\n'
      'with these imports:\n${route.imports}',
    );
    return;
  }
  File(path).writeAsStringSync(updated);
  stdout.writeln('Registered ${route.path} in $path.');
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
  final translator = _Translator(
    File(p.join(base, 'pages', 'login_page.dart')),
    authTexts,
  );
  final sources = {
    'auth_module.dart': authModule,
    'controllers/login_controller.dart': loginController(startRoute),
    'pages/login_page.dart': loginPage,
    'widgets/logout_button.dart': logoutButton,
  };
  translator.addTextsOf(sources);
  for (final entry in translator.translate(sources).entries) {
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
      'Nimvello.auth.check where your router builds it. Only in a '
      'GetMaterialApp with GetPage routes, use '
      '`middlewares: Nimvello.authOnly` instead.\n'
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
  final parsed = _Args(args)..parse(flags: {'force'}, maxPositional: 0);
  final force = parsed.flag('force');
  _requirePackage('nimvello_notifications');

  final base = p.join('lib', 'app', 'modules', 'notifications');
  _writeKept(
    p.join(base, 'pages', 'notifications_page.dart'),
    _notificationsPage(),
    force: force,
  );
  _writeKept(
    p.join(base, 'widgets', 'notification_badge.dart'),
    _notificationBadge(),
    force: force,
  );
  _writeNotificationsAi(force: force);
  _writePushReminderDocs(includeFcm: true, includeLocal: true, force: force);
  stdout.writeln('Created notifications module.');
  stdout.writeln(
    'Add a route for NotificationsPage.route that builds '
    'const NotificationsPage() to your app router.',
  );
}

/// Writes [content] to [path], unless the app already has a different file
/// there and [force] is false.
void _writeKept(String path, String content, {required bool force}) {
  if (force) {
    _write(path, content);
  } else {
    _writeModuleFile(path, content);
  }
}

void _makePwa(List<String> args) {
  final parsed = _Args(args)..parse(flags: {'force'}, maxPositional: 0);
  final force = parsed.flag('force');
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

  final manifestPath = p.join('web', 'manifest.json');
  _writeKept(
    manifestPath,
    _pwaManifest(title: title, description: description),
    force: force || _isFlutterManifest(File(manifestPath), name),
  );
  _writeKept(
    p.join('web', 'service_worker.js'),
    _serviceWorkerJs(),
    force: force,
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
          'Registered web/service_worker.js in web/index.html (caches the app '
          'shell + nimvello_db WASM assets for offline use).',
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

/// Whether [file] is the manifest that `flutter create` wrote for the app
/// [name] and nobody changed since, so `make:pwa` may replace it.
bool _isFlutterManifest(File file, String name) {
  if (!file.existsSync()) return false;
  try {
    final manifest = jsonDecode(file.readAsStringSync());
    return manifest is Map &&
        manifest['name'] == name &&
        manifest['short_name'] == name &&
        manifest['background_color'] == '#0175C2' &&
        manifest['theme_color'] == '#0175C2' &&
        manifest['description'] == 'A new Flutter project.';
  } on FormatException {
    return false;
  }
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
  final parsed = _Args(args)
    ..parse(flags: {'fcm', 'local', 'force'}, maxPositional: 0);
  final fcm = parsed.flag('fcm');
  final local = parsed.flag('local');
  final force = parsed.flag('force');
  if (fcm == local) {
    _fail('Use exactly one push installer: install:push --fcm or --local.');
  }
  _requirePackage('nimvello_notifications');

  _writeNotificationsAi(force: force);
  _writePushReminderDocs(includeFcm: fcm, includeLocal: local, force: force);
  if (fcm) {
    _writeKept(
      p.join('web', 'firebase-messaging-sw.js'),
      _firebaseMessagingServiceWorker(),
      force: force,
    );
    stdout.writeln(
      'Set up FCM push. Run `nimvello install nimvello_fcm` for the adapter.',
    );
    return;
  }
  stdout.writeln(
    'Set up local notifications. Run `nimvello install '
    'nimvello_local_notifications` for the adapter.',
  );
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
  for (final arg in positional) {
    if (arg.startsWith('-')) _invalid('Unknown option: $arg');
  }
  if (positional.length > 1) {
    _invalid(
      'Unexpected argument: ${positional[1]}. Install one package at a time.',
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

  if (nimvelloPackagePrerequisites[name] case final required?) {
    _requirePackage(required, noPubGet: true, noWire: noWire);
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

  // Packages that only add a dependency (no plugins: [...] wiring — see
  // NimvelloPackageInstall.wiresPlugin) have nothing for wirePluginIntoBoot to
  // splice in, so skip the wiring step entirely for them; their setup notes
  // (printed below) carry the manual wiring instructions instead.
  if (!noWire && package.wiresPlugin) _wirePlugin(package);

  if (!noPubGet) {
    var success = false;
    String? lastError;
    try {
      // `flutter` and `dart` are batch files on Windows, so they need a shell.
      final flutterResult = Process.runSync(
        'flutter',
        <String>['pub', 'get'],
        workingDirectory: Directory.current.path,
        runInShell: Platform.isWindows,
      );
      success = flutterResult.exitCode == 0;
      if (!success) lastError = flutterResult.stderr.toString();
    } catch (_) {
      // flutter not on PATH — fall through to dart.
    }
    if (!success) {
      try {
        final dartResult = Process.runSync(
          'dart',
          <String>['pub', 'get'],
          workingDirectory: Directory.current.path,
          runInShell: Platform.isWindows,
        );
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
    for (final note in package.notes) {
      stdout.writeln(note);
    }
  }
  stdout.writeln('Installed ${package.name}.');
}

/// Installs [name] if the app lacks it. One that is declared and not wired, as
/// after `--no-wire`, is wired; an app that creates its plugin somewhere keeps
/// its own wiring.
void _requirePackage(
  String name, {
  bool noPubGet = false,
  bool noWire = false,
}) {
  final pubspec = File('pubspec.yaml');
  if (!pubspec.existsSync()) {
    _fail('Run this inside a Nimvello app (no pubspec.yaml found).');
  }
  final package = nimvelloPackageCatalog[name]!;
  if (!pubspecDeclaresDependency(pubspec.readAsStringSync(), name)) {
    _install([
      name,
      if (noPubGet) '--no-pub-get',
      if (noWire) '--no-wire',
    ], notes: false);
  } else if (!noWire && !_libMentions(package.pluginExpr!.split('(').first)) {
    _wirePlugin(package);
  }
}

/// Passes the plugin of [package] to `Nimvello.boot()` in `lib/main.dart`, or
/// says how to.
void _wirePlugin(NimvelloPackageInstall package) {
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
    if (result.alreadyWired) {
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

/// Whether a Dart file under `lib/` has [text].
bool _libMentions(String text) =>
    Directory('lib').existsSync() &&
    Directory('lib')
        .listSync(recursive: true)
        .whereType<File>()
        .any(
          (file) =>
              file.path.endsWith('.dart') &&
              file.readAsStringSync().contains(text),
        );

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
  final runner = File(p.join(Directory.current.path, linuxRunnerCMake));
  if (runner.existsSync() && !linksSystemUnwinder(runner.readAsStringSync())) {
    warn(
      '$linuxRunnerCMake: without a keyring this Linux app aborts at start. '
      'Add this above `target_link_libraries`:\n\n$linuxUnwinderLink',
    );
  }
  if (Platform.isLinux && Directory('linux').existsSync()) {
    final missing = _missingLinuxBuildTools();
    if (missing.isEmpty) {
      stdout.writeln('✓ Linux build tools are installed.');
    } else {
      warn(
        'Linux build tools not found: ${missing.join(', ')}. On Debian or '
        'Ubuntu run `sudo apt-get install clang cmake ninja-build pkg-config '
        'libgtk-3-dev liblzma-dev libsecret-1-dev`.',
      );
    }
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

/// What `flutter build linux` needs on this machine and doesn't find. The
/// libraries can only be looked up when `pkg-config` is there.
List<String> _missingLinuxBuildTools() {
  bool succeeds(String tool, List<String> arguments) {
    try {
      return Process.runSync(tool, arguments).exitCode == 0;
    } on ProcessException {
      return false;
    }
  }

  final missing = [
    for (final tool in ['clang++', 'cmake', 'ninja', 'pkg-config'])
      if (!succeeds(tool, ['--version'])) tool,
  ];
  if (!missing.contains('pkg-config')) {
    for (final library in ['gtk+-3.0', 'libsecret-1']) {
      if (!succeeds('pkg-config', ['--exists', library])) missing.add(library);
    }
  }
  return missing;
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
  _write(p.join(dir, 'notifications.md'), _notificationsAi);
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

String _readme(String title) => '''# $title

A [Nimvello](https://github.com/md-riaz/nimvello) Flutter app.

## Run

```sh
flutter pub get
flutter run --dart-define=API_BASE_URL=https://your.server/api
flutter test
```

If there are no platform folders yet, make them first with
`flutter create --platforms=<list> .`.

## API_BASE_URL

The address of your API. `lib/main.dart` reads it at build time, so pass the same
`--dart-define` to `flutter build`. Without it the app calls
`https://api.example.com/api`, which is a placeholder.

## Commands

Run these from this folder. Without a global install of the CLI, write
`dart run nimvello_cli` in place of `nimvello`.

| Command | What it does |
|---|---|
| `nimvello make:module posts --crud` | Add a feature with list, detail, and form pages |
| `nimvello make:module notes --offline` | Add one that also works without a connection, and print what the server has to do |
| `nimvello make:auth` | Add login and logout |
| `nimvello install <package>` | Add a Nimvello package |
| `nimvello doctor` | Check the app's setup |
| `nimvello help` | List all commands |

## Platform needs

- **Android:** Android 7.0 (API 24) or newer. A release build needs the
  `android.permission.INTERNET` permission in
  `android/app/src/main/AndroidManifest.xml`. `nimvello new` adds it; add it
  yourself if you made the folder later.
- **iOS:** build on macOS with Xcode.
- **Web:** serve the app over HTTPS or from `localhost`, which secure storage
  needs. An API on another origin has to allow the app's origin and the
  `Authorization` and `Content-Type` headers (CORS).
- **macOS:** the network entitlement `com.apple.security.network.client`, which
  `nimvello new` adds when it makes the macOS folder (add it yourself if you
  made the folder later), and Keychain access before you add a login:
  `nimvello docs desktop`.
- **Linux:** to build, `clang cmake ninja-build pkg-config libgtk-3-dev
  liblzma-dev libsecret-1-dev`. Users need `libsecret-1-0` and a keyring such as
  GNOME Keyring to stay signed in. `nimvello doctor` checks the build tools and
  the runner.
- **Windows:** Visual Studio with "Desktop development with C++" and the C++ ATL
  component.
''';

String _analysisOptions() => '''include: package:flutter_lints/flutter.yaml

linter:
  rules:
    prefer_const_constructors: true
''';

String _main(String packageName, String title, String initialRoute) =>
    r'''import 'package:flutter/foundation.dart' show debugPrint, kReleaseMode;
import 'package:material_ui/material_ui.dart';
import 'package:nimvello/material.dart';
import 'package:nimvello/nimvello.dart';

import 'app/routes/app_router.dart';
import 'app/routes/app_routes.dart';
import 'resources/theme/app_theme.dart';

// Everything awaited before runApp delays the first frame. Don't add awaits
// here: put slow work in boot's `afterFirstFrame`, or in the
// `afterFirstFrame` of a NimvelloPlugin.
Future<void> main() async {
  // Prints startup timings in debug and profile builds.
  final timer = kReleaseMode ? null : BootTimer(observer: const PrintStartup());
  WidgetsFlutterBinding.ensureInitialized();
  await Nimvello.boot(
    timer: timer,
    feedback: const MaterialFeedbackPresenter(),
    config: const NimvelloConfig(
      appName: '{{title}}',
      apiBaseUrl: String.fromEnvironment(
        'API_BASE_URL',
        defaultValue: 'https://api.example.com/api',
      ),
      locales: ['en'],
    ),
  );
  runApp(const {{appClass}}());
  if (timer != null) {
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => timer.mark('first_frame'),
    );
  }
}

class PrintStartup extends BootObserver {
  const PrintStartup();

  @override
  void onMeasurement(BootMeasurement measurement) =>
      debugPrint('$measurement');
}

class {{appClass}} extends StatelessWidget {
  const {{appClass}}({this.initialRoute = AppRoutes.{{initialRoute}}, super.key});

  final String initialRoute;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      navigatorKey: Get.key,
      // Feeds Get.currentRoute and Get.arguments, so that Nimvello.nav
      // doesn't push the route that is already open.
      navigatorObservers: [GetObserver(null, Get.routing)],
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
    return AdaptiveShell(
      destinations: destinations.values.toList(),
      selectedIndex: selected,
      onDestinationSelected: (index) {
        if (index != selected) Nimvello.nav.offAll<void>(routes[index]);
      },
      body: body,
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

  Future<Result<List<{{className}}Model>>> load() => run(service.index);

  Future<Result<{{className}}Model>> show(int id) {
    return run(() => service.show(id));
  }

  Future<Result<{{className}}Model>> create(Map<String, dynamic> data) {
    return run(
      () => service.store(data),
      successMessage: '{{className}} created',
    );
  }

  Future<Result<{{className}}Model>> updateRecord(int id, Map<String, dynamic> data) {
    return run(
      () => service.update(id, data),
      successMessage: '{{className}} updated',
    );
  }

  Future<Result<void>> destroy(int id) {
    return run(
      () => service.destroy(id),
      successMessage: '{{className}} deleted',
    );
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
    expect(controller.failure, isNull);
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
      "IconButton(tooltip: 'Open form', icon: const Icon(Icons.edit_note), onPressed: () => Nimvello.nav.to<void>('/$name/form')),";
  return _substitute(
    crud ? page : _importNimvello(page),
    crud ? 'actions: <Widget>[' : "appBar: AppBar(title: const Text('$title'))",
    crud
        ? 'actions: <Widget>[$button'
        : "appBar: AppBar(title: const Text('$title'), actions: [$button])",
  );
}

/// An index without CRUD, which has no import of Nimvello yet.
String _importNimvello(String page) {
  if (RegExp(r'\bshow\b[^;]*\bNimvello\b[^;]*;').hasMatch(page)) return page;
  const show = "import 'package:nimvello/nimvello.dart'\n    show ";
  if (page.contains(show)) return _substitute(page, show, '${show}Nimvello, ');
  const material = "import 'package:material_ui/material_ui.dart';\n";
  return _substitute(
    page,
    material,
    "${material}import 'package:nimvello/nimvello.dart' show Nimvello;\n",
  );
}

/// [source] with the first [from] replaced by [to]. A template that no longer
/// holds [from] is a bug of the CLI, which must not write half a page.
String _substitute(String source, String from, String to) {
  if (!source.contains(from)) {
    throw StateError('A template of the CLI lacks: $from');
  }
  return source.replaceFirst(from, to);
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
${offline ? "import 'package:nimvello_offline/nimvello_offline.dart';\n" : ''}
import '${name}_model.dart';
import '${name}_repository.dart';

class ${className}Controller extends NimvelloFormController {
  final ${className}Repository repository;

  ${className}Controller(this.repository);
${offline ? '''

  /// The records on this device, again after every change.
  Stream<List<${className}Model>> watch() => repository.watchAll();

  /// Sends the changes that wait, and brings the server's records.
  Future<Result<void>> pull() => run(repository.pull);

  /// The refused change of each record that has one, by the record's id.
  Stream<Map<String, OutboxEntry>> watchRefused() => repository.watchRefused();

  /// Says that the server refused a change, once for each. The change stays
  /// until the user retries or discards it.
  void reportRefused() {
    listenStream(watchRefused(), (refused) {
      for (final entry in refused.values) {
        if (!repository.outbox.markReported(entry.id)) continue;
        Nimvello.feedback.error(entry.failure!.message);
      }
    });
  }

  Future<Result<void>> retry(OutboxEntry entry) {
    return run(() => repository.outbox.retry(entry.id));
  }

  /// Gives up on the refused change of a record, and on those made after it.
  Future<Result<void>> discard(String id) => run(() => repository.discard(id));
''' : '''

  Future<Result<List<${className}Model>>> load() => run(repository.index);
'''}
  Future<Result<${className}Model>> show(int id) {
    return run(() => repository.show(id)${offline ? ', reportError: false' : ''});
  }

  Future<Result<${className}Model>> create(Map<String, dynamic> data) {
    return run(
      () => repository.store(data),
      successMessage: '$className created',
    );
  }

  Future<Result<${className}Model>> updateRecord(int id, Map<String, dynamic> data) {
    return run(
      () => repository.update(id, data),
      successMessage: '$className updated',
    );
  }

  Future<Result<void>> destroy(int id) {
    return run(
      () => repository.destroy(id),
      successMessage: '$className deleted',
    );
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
  const build = '  @override\n  Widget build(';
  final create =
      '''
  Future<void> _create() async {
    await Nimvello.nav.to<void>('/$name/create');
    if (!mounted) return;
    setState(() {
      _items = widget.controller.load();
    });
  }

''';
  final appBar = "AppBar(title: const Text('$title')";
  const button =
      "IconButton(tooltip: 'Create', onPressed: _create, icon: const Icon(Icons.add))";
  var result = _importNimvello(page);
  result = _substitute(result, build, '$create$build');
  return _substitute(result, appBar, '$appBar, actions: [$button]');
}

String _smallFormPage(
  String name,
  String className,
  String title, {
  bool offline = false,
}) =>
    '''import 'package:material_ui/material_ui.dart';
import 'package:nimvello/nimvello.dart'
    show ${offline ? 'ConfirmationRequest, ' : ''}Failed, Nimvello, NimvelloFailureMessage, Obx, Result, Success;
${offline ? "import 'package:nimvello_offline/nimvello_offline.dart' show OutboxEntry;\n" : ''}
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
  Future<Result<${className}Model>>? _item;${offline ? '''

  late final Stream<Map<String, OutboxEntry>> _refused;''' : ''}

  @override
  void initState() {
    super.initState();${offline ? '''

    _refused = widget.controller.watchRefused();''' : ''}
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
    if (saved is Failed || !mounted) return;
    final route = ModalRoute.of(context);
    if (route == null || !route.isCurrent) return;
    if (route.canPop) {
      Nimvello.nav.back<void>();
    } else {
      Nimvello.nav.off<void>(${className}Routes.index);
    }
  }
${offline ? '''

  void _leave() {
    final route = ModalRoute.of(context);
    if (route == null || !route.isCurrent) return;
    if (route.canPop) {
      Nimvello.nav.back<void>();
    } else {
      Nimvello.nav.off<void>(${className}Routes.index);
    }
  }

  Future<void> _retry(OutboxEntry entry) async {
    await widget.controller.retry(entry);
    if (mounted) _leave();
  }

  Future<void> _discard(String id) async {
    final confirmed = await Nimvello.feedback.confirm(
      ConfirmationRequest(
        title: 'Discard',
        message: 'Discard the changes that are not saved?',
        confirmLabel: 'Discard',
        cancelLabel: 'Cancel',
        destructive: true,
      ),
    );
    if (!confirmed || !mounted) return;
    await widget.controller.discard(id);
    if (mounted) _leave();
  }

  /// Why the server refused the change, and what the user can do about it.
  Widget _notSaved(String id, OutboxEntry entry) {
    final failure = entry.failure!;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: <Widget>[
        Text('Not saved', style: Theme.of(context).textTheme.titleLarge),
        Text(failure.message),
        for (final MapEntry(key: field, value: messages) in failure.errors.entries)
          Text('\$field: \${messages.join(' ')}'),
        const SizedBox(height: 16),
        OverflowBar(
          spacing: 8,
          children: <Widget>[
            TextButton(onPressed: () => _discard(id), child: const Text('Discard')),
            FilledButton(onPressed: () => _retry(entry), child: const Text('Retry')),
          ],
        ),
      ],
    );
  }

  /// [form], unless the server refused a change of the record: a later save
  /// would wait behind that change for ever.
  Widget _unlessRefused(Widget form) {
    final id = widget.id;
    if (id == null) return form;
    return StreamBuilder<Map<String, OutboxEntry>>(
      stream: _refused,
      builder: (context, snapshot) {
        final entry = snapshot.data?[id];
        return entry == null ? form : _notSaved(id, entry);
      },
    );
  }
''' : ''}
  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    final editing = widget.id != null;
    return Scaffold(
      appBar: AppBar(title: Text(editing ? 'Edit $title' : 'Create $title')),
      body: ${offline ? '_unlessRefused(' : ''}FutureBuilder<Result<${className}Model>>(
        future: _item,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          final ${className}Model? item;
          switch (snapshot.data) {
            case Failed(:final failure):
              return Center(child: Text(failure.message));
            case Success(:final value):
              item = value;
            case null:
              item = null;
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
      )${offline ? ')' : ''},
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
import 'package:nimvello/nimvello.dart'
    show Failed, NimvelloFailureMessage, Result, Success;

import '../controllers/{{name}}_controller.dart';
import '../models/{{name}}_model.dart';

class {{className}}IndexPage extends StatefulWidget {
  final {{className}}Controller controller;

  const {{className}}IndexPage({required this.controller, super.key});

  @override
  State<{{className}}IndexPage> createState() => _{{className}}IndexPageState();
}

class _{{className}}IndexPageState extends State<{{className}}IndexPage> {
  late Future<Result<List<{{className}}Model>>> _items;

  @override
  void initState() {
    super.initState();
    _items = widget.controller.load();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('{{title}}')),
      body: FutureBuilder<Result<List<{{className}}Model>>>(
        future: _items,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          final List<{{className}}Model> items;
          switch (snapshot.requireData) {
            case Failed(:final failure):
              return Center(child: Text(failure.message));
            case Success(:final value):
              items = value;
          }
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
import 'package:nimvello/nimvello.dart'
    show
        ConfirmationRequest,
        Failed,
        Nimvello,
        NimvelloFailureMessage,
        Obx,
        Result,
        Success;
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
  late Future<Result<List<{{className}}Model>>> _items;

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
    await Nimvello.nav.to<void>(route);
    if (mounted) _refresh();
  }

  Future<void> _delete(int id) async {
    final confirmed = await Nimvello.feedback.confirm(
      ConfirmationRequest(
        title: 'Delete',
        message: 'Delete this record?',
        confirmLabel: 'Delete',
        cancelLabel: 'Cancel',
        destructive: true,
      ),
    );
    if (!confirmed || !mounted || widget.controller.loading.value) return;
    final deleted = await widget.controller.destroy(id);
    if (deleted is Success && mounted) _refresh();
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
      body: FutureBuilder<Result<List<{{className}}Model>>>(
        future: _items,
        builder: (context, snapshot) {
          final waiting = snapshot.connectionState == ConnectionState.waiting;
          final error = switch (snapshot.data) {
            Failed(:final failure) when !waiting => failure.message,
            _ => null,
          };
          final table = ResponsiveDataTable<{{className}}Model>(
            rows: switch (snapshot.data) {
              Success(:final value) => value,
              _ => const [],
            },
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
import 'package:nimvello/nimvello.dart'
    show Failed, NimvelloFailureMessage, Result, Success;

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
  late final Future<Result<{{className}}Model>> _item;

  @override
  void initState() {
    super.initState();
    _item = widget.controller.show(widget.id);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('{{title}} details')),
      body: FutureBuilder<Result<{{className}}Model>>(
        future: _item,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          final {{className}}Model item;
          switch (snapshot.requireData) {
            case Failed(:final failure):
              return Center(child: Text(failure.message));
            case Success(:final value):
              item = value;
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
import 'package:nimvello/nimvello.dart' show Failed, Nimvello, Obx;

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
    if (created is Failed || !mounted) return;
    final route = ModalRoute.of(context);
    if (route == null || !route.isCurrent) return;
    if (route.canPop) {
      Nimvello.nav.back<void>();
    } else {
      Nimvello.nav.off<void>({{className}}Routes.index);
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
import 'package:nimvello/nimvello.dart'
    show Failed, Nimvello, NimvelloFailureMessage, Obx, Result, Success;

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
  late final Future<Result<{{className}}Model>> _item;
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
    if (updated is Failed || !mounted) return;
    final route = ModalRoute.of(context);
    if (route == null || !route.isCurrent) return;
    if (route.canPop) {
      Nimvello.nav.back<void>();
    } else {
      Nimvello.nav.off<void>({{className}}Routes.index);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Edit {{title}}')),
      body: FutureBuilder<Result<{{className}}Model>>(
        future: _item,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          final {{className}}Model item;
          switch (snapshot.requireData) {
            case Failed(:final failure):
              return Center(child: Text(failure.message));
            case Success(:final value):
              item = value;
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

String _notificationsPage() =>
    r'''import 'package:material_ui/material_ui.dart';
import 'package:nimvello/nimvello.dart';
import 'package:nimvello_notifications/nimvello_notifications.dart';

import '../widgets/notification_badge.dart';

/// The notifications of the signed-in user. `NimvelloNotifications.notify` loads them,
/// marks them as read and opens their route.
class NotificationsPage extends StatefulWidget {
  static const route = '/notifications';

  const NotificationsPage({super.key});

  @override
  State<NotificationsPage> createState() => _NotificationsPageState();
}

class _NotificationsPageState extends State<NotificationsPage> {
  @override
  void initState() {
    super.initState();
    _fetch();
  }

  Future<void> _fetch() => _report(NimvelloNotifications.notify.fetch);

  /// Tells the user when [action] fails.
  Future<void> _report(Future<void> Function() action) async {
    try {
      await action();
    } on NimvelloFailure catch (failure) {
      Nimvello.feedback.error(failure.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Notifications'),
        actions: [
          const NotificationBadge(child: Icon(Icons.notifications)),
          IconButton(
            tooltip: 'Mark all read',
            onPressed: () => _report(NimvelloNotifications.notify.markAllAsRead),
            icon: const Icon(Icons.done_all),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _fetch,
        child: Obx(() {
          final items = NimvelloNotifications.notify.notifications.toList();
          if (items.isEmpty) {
            return ListView(
              children: const [
                SizedBox(height: 160),
                Center(child: Text('No notifications yet.')),
              ],
            );
          }
          return ListView.separated(
            itemCount: items.length,
            separatorBuilder: (_, _) => const Divider(height: 1),
            itemBuilder: (context, index) {
              final item = items[index];
              return ListTile(
                leading: Icon(
                  item.isRead
                      ? Icons.notifications_none
                      : Icons.notifications_active,
                ),
                title: Text(item.title),
                subtitle: Text(item.body),
                onTap: () => NimvelloNotifications.notify.handleTap(item),
              );
            },
          );
        }),
      ),
    );
  }
}
''';

String _notificationBadge() =>
    r'''import 'package:material_ui/material_ui.dart';
import 'package:nimvello/nimvello.dart';
import 'package:nimvello_notifications/nimvello_notifications.dart';

/// [child] with the number of unread notifications on it.
class NotificationBadge extends StatelessWidget {
  final Widget child;

  const NotificationBadge({required this.child, super.key});

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      final count = NimvelloNotifications.notify.unreadCount.value;
      return Badge(
        isLabelVisible: count > 0,
        label: Text(count > 99 ? '99+' : '$count'),
        child: child,
      );
    });
  }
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

const _notificationsAi = '''# Notification Architecture

`NimvelloNotifications.notify` (a `NotificationService`, registered by
`NimvelloNotificationsPlugin` of `nimvello_notifications`) is the single source
of truth: the notification list, the unread count, the push token, and what a
tap opens. Your API is reached through its `NotificationRepository`, with the
endpoints of the `NotificationConfig` of the plugin.

Adapters come from packages: `nimvello_fcm` for push and
`nimvello_local_notifications` for local display. Without them both do nothing.

A class that uses notifications takes a `NotificationService` in its
constructor. Its tests pass a `FakeNotificationService` from
`package:nimvello_notifications/testing.dart`.

Actions such as `fetch` and `markAllAsRead` throw a `NimvelloFailure`: call them
in `run()`. What fails with no caller is in
`NimvelloNotifications.notify.lastFailure`.

Rules:

- Do not store notification state in controllers.
- Do not copy the notification service, repository, or model into the app.
- Do not use FirebaseMessaging or FlutterLocalNotificationsPlugin in views or
  controllers.
''';

void _writeNotificationsAi({required bool force}) {
  _writeKept(p.join('.ai', 'notifications.md'), _notificationsAi, force: force);
}

void _writePushReminderDocs({
  required bool includeFcm,
  required bool includeLocal,
  required bool force,
}) {
  for (final MapEntry(:key, :value) in {
    'android': _androidReminder(includeFcm: includeFcm),
    'ios': _iosReminder(includeFcm: includeFcm),
    'web': _webReminder(includeFcm: includeFcm),
    'laravel': _laravelReminder(
      includeFcm: includeFcm,
      includeLocal: includeLocal,
    ),
  }.entries) {
    _writeKept(p.join('docs', 'reminders', '$key.md'), value, force: force);
  }
}

String _androidReminder({required bool includeFcm}) =>
    '''# Android Notification Setup Reminder

- Add `android/app/google-services.json` when using FCM.
- Confirm Android Gradle plugin and Google Services plugin setup if FCM is enabled: $includeFcm.
- Add Android 13 notification permission: `<uses-permission android:name="android.permission.POST_NOTIFICATIONS"/>`.
- Create a default notification channel before showing local/foreground notifications.
- Push does nothing until `nimvello_fcm` is installed and Firebase is configured.
''';

String _iosReminder({required bool includeFcm}) =>
    '''# iOS Notification Setup Reminder

- Add `ios/Runner/GoogleService-Info.plist` when using FCM.
- Enable Push Notifications capability if FCM is enabled: $includeFcm.
- Enable Background Modes -> Remote notifications for remote push.
- Upload APNs key to Firebase Console for FCM delivery.
- Request notification permission after login or at a clear user action.
- Push does nothing until `nimvello_fcm` is installed and APNs/FCM is set up.
''';

String _webReminder({required bool includeFcm}) =>
    '''# Web Notification Setup Reminder

- `web/firebase-messaging-sw.js` is generated for FCM installs: $includeFcm.
- Replace placeholder Firebase config values before production use.
- Add Firebase config to `web/index.html` if your app initializes Firebase on web.
- Configure a Web Push certificate / VAPID key in Firebase Console.
- No push arrives without an installed push adapter: Nimvello uses `NoopPushAdapter` then.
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
- A local-only install does not need FCM server credentials: $includeLocal.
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
