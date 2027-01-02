import 'templates.g.dart';

final authModule = authAuthModuleDart.render();

/// The login controller of an app that starts on `AppRoutes.[startRoute]`.
String loginController(String startRoute) =>
    authLoginControllerDart.render({'startRoute': startRoute});

final loginPage = authLoginPageDart.render();

final logoutButton = authLogoutButtonDart.render();

/// A test of the guest and logout flow for the app widget [app] of [package].
String authFlowTest(String package, String app) =>
    authAuthFlowTestDart.render({'package': package, 'app': app});
