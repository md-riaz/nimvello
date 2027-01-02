import 'dart:convert';
import 'dart:io';

import 'package:nimvello_cli/nimvello_cli.dart';
import 'package:path/path.dart' as p;

import '../shared/args.dart';
import '../shared/failure.dart';
import '../shared/project_plan.dart';
import '../shared/pubspec_yaml.dart';

void runInstall(List<String> args) {
  final plan = ProjectPlan();
  planInstall(plan, args);
  plan.apply();
}

/// Plans `nimvello install` with [args].
void planInstall(ProjectPlan plan, List<String> args, {bool notes = true}) {
  final flags = <String>{'--no-pub-get', '--no-wire'};
  final positional = args.where((arg) => !flags.contains(arg)).toList();
  final noPubGet = args.contains('--no-pub-get');
  final noWire = args.contains('--no-wire');

  if (positional.isEmpty) {
    fail(
      'Missing package name. Available packages: '
      '${nimvelloPackageCatalog.keys.join(', ')}',
    );
  }
  for (final arg in positional) {
    if (arg.startsWith('-')) invalidArgument('Unknown option: $arg');
  }
  if (positional.length > 1) {
    invalidArgument(
      'Unexpected argument: ${positional[1]}. Install one package at a time.',
    );
  }
  final name = positional.first;
  final package = nimvelloPackageCatalog[name];
  if (package == null) {
    fail(
      "Unknown package '$name'. Available packages: "
      '${nimvelloPackageCatalog.keys.join(', ')}',
    );
  }

  final pubspecPath = p.join(Directory.current.path, 'pubspec.yaml');
  if (!plan.exists(pubspecPath)) {
    fail('Run this inside a Nimvello app (no pubspec.yaml found).');
  }

  if (nimvelloPackagePrerequisites[name] case final required?) {
    requirePackage(plan, required, noPubGet: true, noWire: noWire);
  }

  final pubspec = plan.read(pubspecPath);
  final source = siblingConstraint(
    pubspec,
    package.name,
    nimvelloPackageConstraint,
  );
  if (source == nimvelloPackageConstraint &&
      nimvelloUnpublishedPackages.contains(name)) {
    fail(
      '$name is not on pub.dev yet. It can only be installed in an app that '
      'takes Nimvello from Git.',
    );
  }
  var updatedPubspec = addDependencyToPubspec(pubspec, package.name, source);
  if (source.contains('git:') && nimvelloSharedPackages.contains(name)) {
    updatedPubspec = addOverrideToPubspec(updatedPubspec, package.name, source);
  }
  plan
    ..write(pubspecPath, updatedPubspec)
    ..say('Added ${package.name} to pubspec.yaml.');

  // Packages that only add a dependency (no plugins: [...] wiring — see
  // NimvelloPackageInstall.wiresPlugin) have nothing for wirePluginIntoBoot to
  // splice in, so skip the wiring step entirely for them; their setup notes
  // (printed below) carry the manual wiring instructions instead.
  if (!noWire && package.wiresPlugin) wirePlugin(plan, package);

  // The process cannot be rolled back, so it runs after the whole plan has
  // been checked. What follows depends on how it went.
  plan.run((next) {
    if (!noPubGet) {
      if (!pubGet(package.name)) return;
      if (pubspecDeclaresDependency(updatedPubspec, 'nimvello_db')) {
        copyWebDatabaseFiles(next);
      }
    }

    if (noWire && package.wiresPlugin) {
      // --no-wire only means something for a package that would otherwise get
      // spliced into plugins: [...] — for a package that never wires that way
      // (package.wiresPlugin == false), the notes below already carry the
      // manual-wiring instructions, so print those instead of this message.
      next.say(
        '--no-wire was passed: the dependency was added but Nimvello.boot() '
        'was NOT updated. Add plugins: [${package.pluginExpr}] yourself.',
      );
    } else if (notes) {
      for (final note in package.notes) {
        next.say(note);
      }
    }
    next.say('Installed ${package.name}.');
  });
}

/// Fetches the packages after [name] was added. Reports a failure.
bool pubGet(String name) {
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
      '$name is in pubspec.yaml, but `flutter pub get` failed. '
      'Run it again to fetch the package.',
    );
    if (lastError != null && lastError.trim().isNotEmpty) {
      stderr.writeln(lastError.trim());
    }
    return false;
  }
  return true;
}

/// Installs [name] if the app lacks it. One that is declared and not wired, as
/// after `--no-wire`, is wired; an app that creates its plugin somewhere keeps
/// its own wiring.
void requirePackage(
  ProjectPlan plan,
  String name, {
  bool noPubGet = false,
  bool noWire = false,
}) {
  const pubspec = 'pubspec.yaml';
  if (!plan.exists(pubspec)) {
    fail('Run this inside a Nimvello app (no pubspec.yaml found).');
  }
  final package = nimvelloPackageCatalog[name]!;
  if (!pubspecDeclaresDependency(plan.read(pubspec), name)) {
    planInstall(plan, [
      name,
      if (noPubGet) '--no-pub-get',
      if (noWire) '--no-wire',
    ], notes: false);
  } else if (!noWire &&
      !libMentions(plan, package.pluginExpr!.split('(').first)) {
    wirePlugin(plan, package);
  }
}

/// Passes the plugin of [package] to `Nimvello.boot()` in `lib/main.dart`, or
/// says how to.
void wirePlugin(ProjectPlan plan, NimvelloPackageInstall package) {
  final mainPath = p.join(Directory.current.path, 'lib', 'main.dart');
  if (!plan.exists(mainPath)) {
    plan.say(
      'Could not find lib/main.dart. Wire it manually: add '
      '${package.importLine} and pass plugins: [${package.pluginExpr}] '
      'to Nimvello.boot(...).',
    );
  } else {
    final result = wirePluginIntoBoot(
      plan.read(mainPath),
      importLine: package.importLine!,
      pluginExpr: package.pluginExpr!,
    );
    plan.write(mainPath, result.content);
    if (result.alreadyWired) {
      final plugin = package.pluginExpr!.split('(').first;
      plan.say(
        'lib/main.dart already creates $plugin, so it was left as it is.',
      );
      if (!bootWiresPlugin(result.content, package.pluginExpr!)) {
        plan.say('Check that it is passed to Nimvello.boot().');
      }
    } else if (result.wired) {
      plan.say('Wired ${package.pluginExpr} into Nimvello.boot().');
    } else {
      plan.say(
        'Could not find Nimvello.boot(...) in lib/main.dart. Wire it '
        'manually: add plugins: [${package.pluginExpr}] to Nimvello.boot(...).',
      );
    }
  }
}

/// Whether a Dart file under `lib/` has [text].
bool libMentions(ProjectPlan plan, String text) =>
    Directory('lib').existsSync() &&
    Directory('lib')
        .listSync(recursive: true)
        .whereType<File>()
        .any(
          (file) =>
              file.path.endsWith('.dart') &&
              plan.read(file.path).contains(text),
        );

/// Puts the two files that the database needs in a browser into `web/`. They
/// come from the fetched drift package, so their versions match.
void copyWebDatabaseFiles(ProjectPlan plan) {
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
      plan
        ..copy(from.path, to)
        ..say('Created $to.');
    }
  }
}
