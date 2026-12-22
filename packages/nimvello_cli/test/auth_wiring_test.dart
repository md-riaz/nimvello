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

void main() {
  test('the login case comes before every other route', () {
    final wired = wireLoginIntoRouter(_router)!;
    expect(wired, contains(loginRouteImports));
    expect(
      wired.indexOf(loginRouteCase),
      lessThan(wired.indexOf('_ => page(settings)')),
    );
    expect(routerOpensLogin(_router), isFalse);
    expect(routerOpensLogin(wired), isTrue);
    expect(wireLoginIntoRouter(wired), isNull);
  });

  test('Windows line ends stay', () {
    final windows = _router.replaceAll('\n', '\r\n');
    final wired = wireLoginIntoRouter(windows)!;
    expect(wired.replaceAll('\r\n', ''), isNot(contains('\n')));
    expect(wired.replaceAll('\r\n', '\n'), wireLoginIntoRouter(_router));
  });

  test('a router of another shape is left to the app', () {
    for (final router in [
      '',
      'final routes = [GetPage(name: "/home", page: HomePage.new)];',
      _router.replaceFirst('switch (settings.name)', 'switch (name)'),
      _router.replaceFirst('_ => page', 'AppRoutes.login => page'),
      '$_router$_router',
    ]) {
      expect(wireLoginIntoRouter(router), isNull);
    }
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
  });

  test('the start route is read from the app widget', () {
    expect(
      startRouteName('const App({this.initialRoute = AppRoutes.users});'),
      'users',
    );
    expect(startRouteName('void main() {}'), isNull);
  });
}
