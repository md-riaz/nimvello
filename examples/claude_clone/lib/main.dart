import 'app/modules/auth/demo_auth_driver.dart';
import 'app/shared/app_theme_mode.dart';

import 'package:material_ui/material_ui.dart';
import 'package:nimvello/material.dart';
import 'package:nimvello/nimvello.dart';
import 'package:nimvello_media/nimvello_media.dart';
import 'package:nimvello_notifications/nimvello_notifications.dart';

import 'app/modules/settings/settings_controller.dart';
import 'app/routes/app_pages.dart';
import 'app/routes/app_routes.dart';
import 'resources/theme/claude_theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await Nimvello.boot(
    feedback: const MaterialFeedbackPresenter(),
    plugins: [
      NimvelloMediaPlugin(),
      // Disabled: the demo fills the inbox itself and has no server.
      NimvelloNotificationsPlugin(
        config: const NotificationConfig(
          enabled: false,
          provider: PushProvider.none,
        ),
      ),
    ],
    authDriver: DemoAuthDriver(),
    config: const NimvelloConfig(
      appName: 'Claude Demo',
      // No real API needed — all data is mocked in controllers.
      apiBaseUrl: 'https://api.anthropic.com',
    ),
  );

  AppThemeMode.init();

  // Register feature flags once at startup so FeatureService state persists
  // across SettingsController lifecycles.
  _registerAppFeatures();

  runApp(const ClaudeApp());
}

void _registerAppFeatures() {
  for (final f in SettingsController.demoFeatures) {
    Nimvello.feature.register(NimvelloFeature(id: f.id, name: f.label));
  }
}

class ClaudeApp extends StatelessWidget {
  const ClaudeApp({super.key});

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      final mode = AppThemeMode.mode.value;
      return GetMaterialApp(
        title: 'Claude',
        initialRoute: Nimvello.auth.check ? AppRoutes.home : AppRoutes.login,
        getPages: AppPages.routes,
        builder: (context, child) => MaterialApp(
          theme: ClaudeTheme.light(),
          darkTheme: ClaudeTheme.dark(),
          themeMode: mode,
          builder: (context, _) => child!,
        ),
      );
    });
  }
}
