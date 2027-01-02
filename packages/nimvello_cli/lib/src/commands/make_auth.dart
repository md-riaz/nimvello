import 'dart:io';

import 'package:nimvello_cli/nimvello_cli.dart';
import 'package:path/path.dart' as p;

import '../generators/auth_starter.dart';
import '../shared/args.dart';
import '../shared/files.dart';
import '../shared/module_map.dart';
import '../shared/project_plan.dart';
import '../shared/pubspec_yaml.dart';
import '../shared/translator.dart';

void runMakeAuth(List<String> arguments) {
  CliArgs(arguments).parse(flags: {'sanctum'}, maxPositional: 0);
  final plan = ProjectPlan();
  _planAuth(plan);
  plan.apply();
}

void _planAuth(ProjectPlan plan) {
  final routesPath = p.join('lib', 'app', 'routes', 'app_routes.dart');
  final routerPath = p.join('lib', 'app', 'routes', 'app_router.dart');
  final routes = plan.readIfExists(routesPath);
  final router = plan.readIfExists(routerPath);
  final main = plan.readIfExists(p.join('lib', 'main.dart'));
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
  translator.addTextsOf(plan, sources);
  for (final entry in translator.translate(sources).entries) {
    final path = p.join(base, entry.key);
    if (!writeModuleFile(plan, path, entry.value)) kept = true;
  }
  addToModuleMap(plan, 'auth', '/login');
  plan.say('Created auth module.');

  if (routerOpensLogin(router)) {
    plan.say('$routerPath already opens the login page.');
    if (!routerGuardsRoutes(router)) {
      plan.say(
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
        module: plan.readIfExists(p.join(base, 'auth_module.dart')),
        controller: plan.readIfExists(
          p.join(base, 'controllers', 'login_controller.dart'),
        ),
        page: plan.readIfExists(p.join(base, 'pages', 'login_page.dart')),
      )) {
    plan.say(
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
  plan
    ..write(routesPath, newRoutes)
    ..write(routerPath, newRouter);
  plan.say(
    kept
        ? 'Registered /login. Guests see it first. The kept files decide what '
              'happens after signing in.'
        : 'Registered /login. Guests see it first, then the route they opened.',
  );

  // A kept button can need arguments that only the app knows.
  final fitsAppBar = plan
      .readIfExists(p.join(base, 'widgets', 'logout_button.dart'))
      .contains('const LogoutButton({super.key});');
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
    final file = p.join('lib', 'app', 'modules', path);
    final page = fitsAppBar
        ? addLogoutButton(
            plan.readIfExists(file),
            title: title,
            importPath: importPath,
          )
        : null;
    if (page == null) continue;
    plan.write(file, page);
    hasLogout = true;
    plan.say('Added a logout button to $title.');
  }
  if (!hasLogout) plan.say('Put LogoutButton() in an app bar.');

  final startTest = p.join('test', 'widget_test.dart');
  if (plan.exists(startTest)) {
    final signedIn = signInForStartTest(plan.read(startTest));
    if (signedIn == null) {
      plan.say(
        'Guests now start on the login page. Call Nimvello.actingAs(user) in '
        'tests that need a signed-in user.',
      );
    } else {
      plan.write(startTest, signedIn);
    }
  }
  final package = parseModulePubspec(
    plan.readIfExists('pubspec.yaml'),
  )?['name'];
  final app = RegExp(r'runApp\(const (\w+)\(\)\)').firstMatch(main)?.group(1);
  if (package is String && app != null) {
    writeModuleFile(
      plan,
      p.join('test', 'modules', 'auth', 'auth_flow_test.dart'),
      authFlowTest(package, app),
    );
  }
}
