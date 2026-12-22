const _routerImport = "import 'app_routes.dart';\n";
const _routerSwitch = '    return switch (settings.name) {\n';
const _routesClass = 'class AppRoutes {\n';

/// Whether [router], the source of `app_router.dart`, already opens the login
/// page of the auth module.
bool routerOpensLogin(String router) =>
    router.contains('auth/auth_module.dart') && router.contains('LoginPage(');

/// Adds the login page to [router] and shows it to guests in place of every
/// other route. Returns `null` when the source isn't shaped like a generated
/// `app_router.dart`, so the caller can print the manual steps instead.
String? wireLoginIntoRouter(String router) => _edit(router, (source) {
  if (!_once(source, _routerImport) ||
      !_once(source, _routerSwitch) ||
      !source.contains('static MaterialPageRoute<void> page<') ||
      !source.contains("import 'package:nimvello/nimvello.dart';") ||
      source.contains('AppRoutes.login') ||
      source.contains('LoginPage')) {
    return null;
  }
  return source
      .replaceFirst(_routerImport, '$loginRouteImports$_routerImport')
      .replaceFirst(_routerSwitch, '$_routerSwitch$loginRouteCase');
});

/// The imports [wireLoginIntoRouter] adds.
const loginRouteImports = '''
import '../modules/auth/auth_module.dart';
import '../modules/auth/pages/login_page.dart';
''';

/// The route case [wireLoginIntoRouter] adds.
const loginRouteCase = '''
      // A guest sees the login page here and continues to this route after
      // signing in. Put routes that guests may open above this case.
      _ when settings.name == AppRoutes.login || !Nimvello.auth.check => page(
          settings,
          create: AuthModule.loginController,
          builder: (controller) => LoginPage(controller: controller),
        ),
''';

/// Adds `AppRoutes.login` to [routes], the source of `app_routes.dart`.
/// Returns it unchanged when the name exists, and `null` when the source has
/// no plain `AppRoutes` class.
String? addLoginRouteName(String routes) => _edit(routes, (source) {
  if (RegExp(r'\blogin\s*=').hasMatch(source)) return source;
  if (!_once(source, _routesClass)) return null;
  return source.replaceFirst(
    _routesClass,
    "$_routesClass  static const login = '/login';\n",
  );
});

/// The `AppRoutes` name that the app in [main] starts on, or `null` when
/// [main] doesn't name one the way a generated app does.
String? startRouteName(String main) => RegExp(
  r'this\.initialRoute = AppRoutes\.(\w+)',
).firstMatch(main)?.group(1);

/// Puts a `LogoutButton` in the app bar titled [title] of a generated page.
/// [importPath] is the button's file relative to that page. Returns `null`
/// when the page has no such plain app bar.
String? addLogoutButton(
  String page, {
  required String title,
  required String importPath,
}) => _edit(page, (source) {
  final appBar = "AppBar(title: const Text('$title'))";
  final imports = RegExp(
    r"^import '[^']+';\n",
    multiLine: true,
  ).allMatches(source);
  if (!_once(source, appBar) ||
      source.contains('LogoutButton') ||
      imports.isEmpty) {
    return null;
  }
  final end = imports.last.end;
  // A package import and a relative one are separate groups.
  final gap = imports.last.group(0)!.startsWith("import 'package:") ? '\n' : '';
  return source
      .replaceRange(end, end, "${gap}import '$importPath';\n")
      .replaceFirst(
        appBar,
        "AppBar(title: const Text('$title'), "
        'actions: const [LogoutButton()])',
      );
});

/// Signs a user in for the generated start-up test in [test], because a guest
/// now starts on the login page. Returns `null` when its set-up was changed.
String? signInForStartTest(String test) => _edit(test, (source) {
  const setUp = '  setUp(() async => Nimvello.testBoot());\n';
  if (!_once(source, setUp)) return null;
  return source.replaceFirst(setUp, '''
  setUp(() async {
    await Nimvello.testBoot();
    Nimvello.actingAs(const AuthUser(id: 1, name: 'Ada Lovelace'));
  });
''');
});

bool _once(String source, String text) =>
    source.contains(text) && source.indexOf(text) == source.lastIndexOf(text);

/// Runs [edit] on [source] with `\n` line ends, then restores its own.
String? _edit(String source, String? Function(String) edit) {
  final windows = source.contains('\r\n');
  final edited = edit(windows ? source.replaceAll('\r\n', '\n') : source);
  return windows ? edited?.replaceAll('\n', '\r\n') : edited;
}
