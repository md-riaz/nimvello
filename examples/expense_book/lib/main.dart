import 'package:material_ui/material_ui.dart';
import 'package:nimvello/nimvello.dart';
import 'package:nimvello_db/nimvello_db.dart';
import 'package:nimvello_offline/nimvello_offline.dart';

import 'app/routes/app_router.dart';
import 'app/routes/app_routes.dart';
import 'database/schema.dart';
import 'resources/theme/app_theme.dart';

final messengerKey = GlobalKey<ScaffoldMessengerState>();

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Nimvello.boot(
    feedback: const MaterialFeedback(),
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
        onRejected: (request, error) => Nimvello.feedback.error(error.message),
      ),
      NimvelloDbPlugin.fromSchema(appSchema),
    ],
  );
  runApp(const ExpenseBookApp());
}

class MaterialFeedback implements FeedbackPresenter {
  const MaterialFeedback();

  void _show(String message) {
    messengerKey.currentState?.showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  void success(String message) => _show(message);

  @override
  void error(String message) => _show(message);

  @override
  Future<bool> confirm(ConfirmationRequest request) async {
    final context = Get.key.currentContext;
    if (context == null) return false;
    return await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: Text(request.title),
            content: Text(request.message),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: Text(request.cancelLabel),
              ),
              TextButton(
                style: request.destructive
                    ? TextButton.styleFrom(
                        foregroundColor: Theme.of(context).colorScheme.error,
                      )
                    : null,
                onPressed: () => Navigator.pop(context, true),
                child: Text(request.confirmLabel),
              ),
            ],
          ),
        ) ??
        false;
  }
}

class ExpenseBookApp extends StatelessWidget {
  const ExpenseBookApp({this.initialRoute = AppRoutes.dashboard, super.key});

  final String initialRoute;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      scaffoldMessengerKey: messengerKey,
      navigatorKey: Get.key,
      navigatorObservers: [GetObserver()],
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
