import 'package:material_ui/material_ui.dart';
import 'package:nimvello/material.dart';
import 'package:nimvello/nimvello.dart';
import 'package:nimvello_db/nimvello_db.dart';
import 'package:nimvello_offline/nimvello_offline.dart';

import 'app/routes/app_router.dart';
import 'app/routes/app_routes.dart';
import 'database/schema.dart';
import 'resources/theme/app_theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Nimvello.boot(
    feedback: const MaterialFeedbackPresenter(),
    config: const NimvelloConfig(
      appName: 'Expense Book',
      apiBaseUrl: String.fromEnvironment(
        'API_BASE_URL',
        defaultValue: 'https://api.example.com/api',
      ),
      locales: ['en', 'bn'],
      // `nimvello make:notifications` and the push packages turn this on.
      notifications: NotificationConfig(enabled: false),
    ),
    plugins: [
      NimvelloOfflinePlugin(
        onRejected: (request, error) =>
            Nimvello.feedback.error(error.toFailure().message),
      ),
      NimvelloDbPlugin.fromSchema(appSchema),
    ],
  );
  runApp(const ExpenseBookApp());
}

class ExpenseBookApp extends StatelessWidget {
  const ExpenseBookApp({this.initialRoute = AppRoutes.dashboard, super.key});

  final String initialRoute;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      navigatorKey: Get.key,
      // Feeds Get.currentRoute and Get.arguments, so that Nimvello.nav
      // doesn't push the route that is already open.
      navigatorObservers: [GetObserver(null, Get.routing)],
      title: 'Expense Book',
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
