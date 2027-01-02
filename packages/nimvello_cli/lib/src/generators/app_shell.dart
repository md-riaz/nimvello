import 'routes.dart';
import 'templates.g.dart';
import 'users_starter.dart';

String generateAppRoutes(bool withUsers) => appAppRoutesDart.render({
  'usersRoute': withUsers ? "  static const users = '/users';\n" : '',
});

String generateAppRouter(bool withUsers) => appAppRouterDart.render({
  'usersImport': withUsers
      ? "import '../modules/users/users_module.dart';\n"
      : '',
  'usersRoute': withUsers ? usersRoute : '',
  'destinationsGetter': destinationsGetter,
  'usersDestination': withUsers ? usersDestination : '',
});

String generateDashboardModule() => appDashboardModuleDart.render();

String generateDashboardController() => appDashboardControllerDart.render();

final englishTexts = appEnJson.render();

String generateDashboardPage(String title) =>
    appDashboardPageDart.render({'title': title});

String generateAppTheme() => appThemeDart.render();

String generatePresetTheme(String preset, String fontArgument) =>
    appPresetThemeDart.render({'preset': preset, 'fontArgument': fontArgument});
