import 'dart:io';

import 'package:nimvello_cli/nimvello_cli.dart';
import 'package:nimvello_cli/src/linux_runner.dart';
import 'package:path/path.dart' as p;

import '../shared/failure.dart';

void runDoctor() {
  stdout.writeln('Nimvello doctor');
  stdout.writeln('Project: ${Directory.current.path}');

  // Check 1 (hard fail): must be run inside a Nimvello project.
  final pubspecFile = File(p.join(Directory.current.path, 'pubspec.yaml'));
  if (!pubspecFile.existsSync()) {
    fail('✗ No pubspec.yaml — run `nimvello doctor` from your app root.');
  }
  final pubspecContent = pubspecFile.readAsStringSync();
  if (!pubspecDeclaresDependency(pubspecContent, 'nimvello')) {
    fail('✗ Not a Nimvello project: `nimvello` is not in dependencies.');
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
    final missing = missingLinuxBuildTools();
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
  // pattern in `runInstall`.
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
List<String> missingLinuxBuildTools() {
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
