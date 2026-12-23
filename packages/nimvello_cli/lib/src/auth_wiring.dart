const _routerImport = "import 'app_routes.dart';\n";
const _routerSwitch = '    return switch (settings.name) {\n';
const _routesClass = 'class AppRoutes {\n';

/// Whether [router], the source of `app_router.dart`, already opens the login
/// page of the auth module.
bool routerOpensLogin(String router) =>
    router.contains('auth/auth_module.dart') && router.contains('LoginPage(');

/// Whether [router] also sends guests to it from every other route.
bool routerGuardsRoutes(String router) =>
    router.contains('_ when !Nimvello.auth.check => page(');

/// Adds the login page to [router], shows it to guests in place of every other
/// route, and sends a signed-in user from it to `AppRoutes.[startRoute]`.
/// Returns `null` when the source isn't shaped like a generated
/// `app_router.dart`, so the caller can print the manual steps instead.
String? wireLoginIntoRouter(String router, {required String startRoute}) =>
    _edit(router, (source) {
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
          .replaceFirst(
            _routerSwitch,
            '$_routerSwitch${loginRouteCases(startRoute)}',
          );
    });

/// The imports [wireLoginIntoRouter] adds.
const loginRouteImports = '''
import '../modules/auth/auth_module.dart';
import '../modules/auth/pages/login_page.dart';
''';

/// The route cases [wireLoginIntoRouter] adds.
String loginRouteCases(String startRoute) =>
    '''
      // A guest sees the login page here and continues to this route after
      // signing in. Put routes that guests may open above this case.
      _ when !Nimvello.auth.check => page(
          settings,
          create: AuthModule.loginController,
          builder: (controller) => LoginPage(controller: controller),
        ),
      AppRoutes.login => onGenerateRoute(
          const RouteSettings(name: AppRoutes.$startRoute),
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
/// [main] doesn't name one the way a generated app does. The login page is no
/// start route: a signed-in user has to end up somewhere else.
String? startRouteName(String main) =>
    RegExp(r'this\.initialRoute = AppRoutes\.(?!login\b)(\w+)')
        .firstMatch(main)
        ?.group(1);

/// Whether an existing auth module with these sources fits the route that
/// [wireLoginIntoRouter] adds. A file that an app replaced may not.
bool authModuleFitsRoute({
  required String module,
  required String controller,
  required String page,
}) =>
    module.contains('static LoginController loginController()') &&
    RegExp(r'LoginPage\(\{[^}]*required this\.controller').hasMatch(page) &&
    (!page.contains('closeTextFields') ||
        controller.contains('closeTextFields'));

/// Whether [routes] names a route [name].
bool hasRouteName(String routes, String name) =>
    RegExp('\\bconst $name\\s*=').hasMatch(routes);

/// Puts a `LogoutButton` in the app bar titled [title] of a generated page.
/// [importPath] is the button's file relative to that page. Returns `null`
/// when the page has no such plain app bar.
String? addLogoutButton(
  String page, {
  required String title,
  required String importPath,
}) => _edit(page, (source) {
  final text = [
    "const Text('$title')",
    "Text('${title.toLowerCase()}.title'.trans())",
  ].where((text) => _once(source, 'AppBar(title: $text)')).firstOrNull;
  final appBar = 'AppBar(title: $text)';
  final imports = RegExp(
    r"^import '[^']+';\n",
    multiLine: true,
  ).allMatches(source);
  if (text == null ||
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
        'AppBar(title: $text, '
        'actions: const [LogoutButton()])',
      );
});

/// Signs a user in for the generated start-up test in [test], because a guest
/// now starts on the login page. Returns `null` when its set-up was changed.
String? signInForStartTest(String test) => _edit(test, (source) {
  final setUp = RegExp(r'  setUp\(\(\) async => (Nimvello\.testBoot\(.*\))\);');
  final match = setUp.firstMatch(source);
  if (match == null) return null;
  return source.replaceRange(match.start, match.end, '''
  setUp(() async {
    await ${match.group(1)};
    Nimvello.actingAs(const AuthUser(id: 1, name: 'Ada Lovelace'));
  });''');
});

bool _once(String source, String text) =>
    source.contains(text) && source.indexOf(text) == source.lastIndexOf(text);

/// Runs [edit] on [source] with `\n` line ends, then restores its own.
String? _edit(String source, String? Function(String) edit) {
  final windows = source.contains('\r\n');
  final edited = edit(windows ? source.replaceAll('\r\n', '\n') : source);
  return windows ? edited?.replaceAll('\n', '\r\n') : edited;
}
