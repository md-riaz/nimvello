import 'dart:io';

import 'package:nimvello_cli/nimvello_cli.dart';
import 'package:path/path.dart' as p;

import '../generators/auth_starter.dart';
import '../shared/args.dart';
import '../shared/files.dart';
import '../shared/module_map.dart';
import '../shared/pubspec_yaml.dart';
import '../shared/translator.dart';

void runMakeAuth(List<String> arguments) {
  CliArgs(arguments).parse(flags: {'sanctum'}, maxPositional: 0);
  final routesFile = File(p.join('lib', 'app', 'routes', 'app_routes.dart'));
  final routerFile = File(p.join('lib', 'app', 'routes', 'app_router.dart'));
  final mainFile = File(p.join('lib', 'main.dart'));
  final routes = readIfExists(routesFile);
  final router = readIfExists(routerFile);
  final main = readIfExists(mainFile);
  final startRoute = startRouteName(main) ?? 'dashboard';

  final base = p.join('lib', 'app', 'modules', 'auth');
  var kept = false;
  final translator = Translator(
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
    if (!writeModuleFile(p.join(base, entry.key), entry.value)) kept = true;
  }
  addToModuleMap('auth', '/login');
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
        module: readIfExists(File(p.join(base, 'auth_module.dart'))),
        controller: readIfExists(
          File(p.join(base, 'controllers', 'login_controller.dart')),
        ),
        page: readIfExists(File(p.join(base, 'pages', 'login_page.dart'))),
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
  final fitsAppBar = readIfExists(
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
            readIfExists(file),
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
  final package = parseModulePubspec(
    readIfExists(File('pubspec.yaml')),
  )?['name'];
  final app = RegExp(r'runApp\(const (\w+)\(\)\)').firstMatch(main)?.group(1);
  if (package is String && app != null) {
    writeModuleFile(
      p.join('test', 'modules', 'auth', 'auth_flow_test.dart'),
      authFlowTest(package, app),
    );
  }
}
