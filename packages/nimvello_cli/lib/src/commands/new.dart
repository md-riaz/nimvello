import 'dart:io';

import 'package:nimvello_cli/nimvello_cli.dart';
import 'package:nimvello_cli/src/linux_runner.dart';
import 'package:path/path.dart' as p;

import '../generators/ai_context.dart';
import '../generators/app_project.dart';
import '../generators/app_shell.dart';
import '../generators/users_starter.dart';
import '../shared/args.dart';
import '../shared/failure.dart';
import '../shared/files.dart';
import '../shared/flutter_tool.dart';
import '../shared/launch_screen_writer.dart';
import '../shared/naming.dart';
import '../shared/nimvello_source.dart';

Future<void> runNew(List<String> args) async {
  final parsed = CliArgs(args)
    ..parse(
      flags: {'with-users', 'no-platforms', 'no-pub-get', 'force'},
      options: {'platforms'},
    );
  if (parsed.positional.isEmpty) fail('Missing app name.');
  final rootName = parsed.positional.first;
  final noPlatforms = parsed.flag('no-platforms');
  final pubGet = !parsed.flag('no-pub-get');
  if (noPlatforms && parsed.option('platforms') != null) {
    fail('Use --platforms or --no-platforms, not both.');
  }
  final platforms = noPlatforms
      ? null
      : parsed.option('platforms') ?? 'android,ios,web';
  final withUsers = parsed.flag('with-users');
  final initialRoute = withUsers ? 'users' : 'dashboard';
  if (platforms != null && !RegExp(r'^[a-z]+(,[a-z]+)*$').hasMatch(platforms)) {
    fail('Invalid platforms list.');
  }
  final appName = p.basename(p.normalize(rootName));
  final packageName = snakeCase(appName);
  final title = titleCase(packageName);
  if (isReservedAppName(packageName)) {
    fail(
      "'$packageName' cannot be the name of an app: it is a Dart word, a "
      'package that the app depends on, or a Flutter class. Choose another '
      'name.',
    );
  }
  if (File(p.join(rootName, 'lib', 'app', 'routes', 'app_router.dart'))
      .existsSync()) {
    fail('$rootName already holds a Nimvello app. Choose another name.');
  }
  if (!parsed.flag('force') &&
      (File(p.join(rootName, 'pubspec.yaml')).existsSync() ||
          File(p.join(rootName, 'lib', 'main.dart')).existsSync())) {
    fail(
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
    final result = await runFlutter([
      'create',
      '--no-pub',
      '--project-name=$packageName',
      '--platforms=$platforms',
      '.',
    ], root.path);
    if (result == null) {
      fail(
        'Flutter was not found on PATH. Install it from '
        'https://docs.flutter.dev/get-started, or pass --no-platforms '
        '--no-pub-get to write the app files only.',
      );
    }
    if (result.exitCode != 0) {
      fail('flutter create failed: ${processError(result)}');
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
    colorLaunchScreens(root.path);
    final runner = File(p.join(root.path, linuxRunnerCMake));
    if (runner.existsSync()) {
      final linked = linkSystemUnwinder(runner.readAsStringSync());
      if (linked != null) runner.writeAsStringSync(linked);
    }
  }

  final git = gitSource();
  writeFile(
    p.join(root.path, 'pubspec.yaml'),
    generatePubspec(
      packageName,
      git,
      git == null ? nimvelloPackagePath(root.path) : null,
    ),
  );
  writeFile(
    p.join(root.path, 'analysis_options.yaml'),
    generateAnalysisOptions(),
  );
  writeFile(
    p.join(root.path, 'lib', 'main.dart'),
    generateMain(packageName, title, initialRoute),
  );
  writeFile(
    p.join(root.path, 'lib', 'app', 'routes', 'app_routes.dart'),
    generateAppRoutes(withUsers),
  );
  writeFile(
    p.join(root.path, 'lib', 'app', 'routes', 'app_router.dart'),
    generateAppRouter(withUsers),
  );
  writeFile(
    p.join(
      root.path,
      'lib',
      'app',
      'modules',
      'dashboard',
      'dashboard_module.dart',
    ),
    generateDashboardModule(),
  );
  writeFile(
    p.join(
      root.path,
      'lib',
      'app',
      'modules',
      'dashboard',
      'controllers',
      'dashboard_controller.dart',
    ),
    generateDashboardController(),
  );
  writeFile(
    p.join(
      root.path,
      'lib',
      'app',
      'modules',
      'dashboard',
      'pages',
      'dashboard_page.dart',
    ),
    generateDashboardPage(title),
  );
  writeFile(
    p.join(root.path, 'lib', 'resources', 'theme', 'app_theme.dart'),
    generateAppTheme(),
  );
  if (withUsers) {
    writeFile(
      p.join(root.path, 'lib', 'app', 'modules', 'users', 'users_module.dart'),
      usersStarter,
    );
  }
  writeFile(p.join(root.path, 'lang', 'en.json'), englishTexts);
  if (!keepReadme) writeFile(readme.path, generateReadme(title));
  writeAiContext(root.path, title, withUsers);
  writeFile(
    p.join(root.path, 'test', 'widget_test.dart'),
    generateStartTest(packageName, withUsers),
  );
  final agents = File(p.join(root.path, 'AGENTS.md'));
  writeFile(agents.path, upsertNimvelloAgentsSection(readIfExists(agents)));
  stdout.writeln('Created Nimvello app: $rootName');
  var fetched = false;
  if (pubGet) {
    stdout.writeln('Fetching packages...');
    final result = await runFlutter(['pub', 'get'], root.path);
    fetched = result?.exitCode == 0;
    if (!fetched) {
      exitCode = 1;
      stderr.writeln(
        'The app is written, but `flutter pub get` failed: '
        '${result == null ? 'Flutter was not found on PATH.' : processError(result)}',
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

void writeAiContext(String root, String title, bool withUsers) {
  for (final MapEntry(:key, :value) in aiContextFiles(
    title,
    withUsers,
  ).entries) {
    writeFile(p.join(root, '.ai', key), value);
  }
}
