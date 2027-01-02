import 'package:nimvello_cli/nimvello_cli.dart';
import 'package:path/path.dart' as p;

import '../shared/naming.dart';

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

String generateReadme(String title) => '''# $title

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

String generateAnalysisOptions() =>
    '''include: package:flutter_lints/flutter.yaml

linter:
  rules:
    prefer_const_constructors: true
''';

String generateMain(String packageName, String title, String initialRoute) =>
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
        .replaceAll('{{appClass}}', '${pascalCase(packageName)}App');

String generateStartTest(String packageName, bool withUsers) =>
    '''import 'package:flutter_test/flutter_test.dart';
import 'package:nimvello/nimvello.dart';
${withUsers ? '' : "import 'package:$packageName/app/modules/dashboard/pages/dashboard_page.dart';\n"}import 'package:$packageName/main.dart';

void main() {
  setUp(() async => Nimvello.testBoot(locales: ['en']));
  tearDown(() async => Nimvello.reset());
  testWidgets('app starts', (tester) async {
    await tester.pumpWidget(const ${pascalCase(packageName)}App());
    await tester.pumpAndSettle();
    expect(${withUsers ? "find.text('Ada Lovelace')" : 'find.byType(DashboardPage)'}, findsOneWidget);
  });
}
''';
