import 'package:nimvello_cli/nimvello_cli.dart';
import 'package:test/test.dart';

const _router = '''
import 'package:nimvello/nimvello.dart';

import 'app_routes.dart';

class AppRouter {
  static Route<dynamic> onGenerateRoute(RouteSettings settings) {
    return switch (settings.name) {
      _ => page(settings),
    };
  }

  static MaterialPageRoute<void> page<C>(RouteSettings settings) => todo();
}
''';

String? _wire(String router) => wireLoginIntoRouter(router, startRoute: 'home');

void main() {
  test('the login case comes before every other route', () {
    final wired = _wire(_router)!;
    expect(wired, contains(loginRouteImports));
    expect(
      wired.indexOf(loginRouteCases('home')),
      lessThan(wired.indexOf('_ => page(settings)')),
    );
    expect(routerOpensLogin(_router), isFalse);
    expect(routerOpensLogin(wired), isTrue);
    expect(routerGuardsRoutes(wired), isTrue);
    expect(_wire(wired), isNull);
  });

  test('Windows line ends stay', () {
    final windows = _router.replaceAll('\n', '\r\n');
    final wired = _wire(windows)!;
    expect(wired.replaceAll('\r\n', ''), isNot(contains('\n')));
    expect(wired.replaceAll('\r\n', '\n'), _wire(_router));
  });

  test('a router of another shape is left to the app', () {
    for (final router in [
      '',
      'final routes = [GetPage(name: "/home", page: HomePage.new)];',
      _router.replaceFirst('switch (settings.name)', 'switch (name)'),
      _router.replaceFirst('_ => page', 'AppRoutes.login => page'),
      '$_router$_router',
    ]) {
      expect(_wire(router), isNull);
    }
  });

  test('a login page without a guard is told apart', () {
    const old = '''
import '../modules/auth/auth_module.dart';
AppRoutes.login => page(LoginPage(controller: controller)),
AppRoutes.users when !Nimvello.auth.check => page(LoginPage()),
''';
    expect(routerOpensLogin(old), isTrue);
    expect(routerGuardsRoutes(old), isFalse);
  });

  test('an auth module of another shape does not fit the route', () {
    const module = 'static LoginController loginController() => ours();';
    const page = 'const LoginPage({required this.controller, super.key});';
    bool fits(String module, String page) =>
        authModuleFitsRoute(module: module, controller: '', page: page);
    expect(fits(module, page), isTrue);
    expect(fits('static AuthController controller() => x();', page), isFalse);
    expect(fits(module, 'const LoginPage({super.key});'), isFalse);
    expect(fits(module, '$page widget.controller.closeTextFields();'), isFalse);
    expect(hasRouteName("static const home = '/';", 'home'), isTrue);
    expect(hasRouteName("static const homes = '/';", 'home'), isFalse);
  });

  test('the route name is added once', () {
    const routes = "class AppRoutes {\n  static const home = '/';\n}\n";
    final named = addLoginRouteName(routes)!;
    expect(named, contains("static const login = '/login';"));
    expect(addLoginRouteName(named), named);
    expect(addLoginRouteName('abstract final class Paths {}'), isNull);
  });

  test('a changed app bar or start test is left alone', () {
    const page =
        "import 'package:material_ui/material_ui.dart';\n\n"
        "final bar = AppBar(title: const Text('Users'));\n";
    String? add(String source) =>
        addLogoutButton(source, title: 'Users', importPath: 'logout.dart');
    final wired = add(page)!;
    expect(wired, contains("material_ui.dart';\n\nimport 'logout.dart';\n\n"));
    expect(wired, contains('actions: const [LogoutButton()]'));
    expect(add(wired), isNull);
    expect(add(page.replaceFirst('Users', 'People')), isNull);
    expect(signInForStartTest('void main() {}'), isNull);
    expect(
      signInForStartTest(
        "  setUp(() async => Nimvello.testBoot(locales: ['en']));\n",
      ),
      contains("    await Nimvello.testBoot(locales: ['en']);\n"),
    );
  });

  test('the start route is read from the app widget', () {
    expect(
      startRouteName('const App({this.initialRoute = AppRoutes.users});'),
      'users',
    );
    expect(startRouteName('void main() {}'), isNull);
    expect(
      startRouteName('const App({this.initialRoute = AppRoutes.login});'),
      isNull,
    );
  });
}
