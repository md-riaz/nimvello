import 'package:nimvello_cli/nimvello_cli.dart';
import 'package:path/path.dart' as p;

import '../shared/naming.dart';
import 'templates.g.dart';

/// The pubspec of a new app. Nimvello comes from [git], else from the checkout at
/// [nimvelloPath], else from pub.dev.
String generatePubspec(
  String name,
  NimvelloGitSource? git,
  String? nimvelloPath,
) {
  final packagesPath = nimvelloPath == null
      ? null
      : p.posix.dirname(nimvelloPath);
  String dependency(String package) => git != null
      ? git.dependency(package)
      : packagesPath == null
      ? '  $package: $nimvelloPackageConstraint'
      : '  $package:\n    path: ${p.posix.join(packagesPath, package)}';
  return appPubspecYaml.render({
    'name': name,
    'dartVersion': nimvelloMinDartVersion,
    'flutterVersion': nimvelloMinFlutterVersion,
    'nimvello': dependency('nimvello'),
    'nimvelloFlutterUi': dependency('nimvello_flutter_ui'),
    'nimvelloCli': dependency('nimvello_cli'),
  });
}

String generateReadme(String title) => appReadmeMd.render({'title': title});

String generateAnalysisOptions() => appAnalysisOptionsYaml.render();

String generateMain(String packageName, String title, String initialRoute) =>
    appMainDart.render({
      'title': title,
      'initialRoute': initialRoute,
      'appClass': '${pascalCase(packageName)}App',
    });

String generateStartTest(
  String packageName,
  bool withUsers,
) => appStartTestDart.render({
  'package': packageName,
  'appClass': '${pascalCase(packageName)}App',
  'dashboardImport': withUsers
      ? ''
      : "import 'package:$packageName/app/modules/dashboard/pages/dashboard_page.dart';\n",
  'firstPage': withUsers
      ? "find.text('Ada Lovelace')"
      : 'find.byType(DashboardPage)',
});
