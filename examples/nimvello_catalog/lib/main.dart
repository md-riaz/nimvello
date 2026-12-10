import 'material_feedback_presenter.dart';

import 'package:nimvello_flutter_ui/nimvello_flutter_ui.dart';
import 'package:nimvello/nimvello.dart';
import 'package:nimvello_db/nimvello_db.dart';
import 'package:nimvello_offline/nimvello_offline.dart';

import 'app/data/catalog_schema.dart';
import 'app/routes/app_pages.dart';
import 'app/routes/app_routes.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final toggleSource = ToggleConnectivitySource();

  await Nimvello.boot(
    feedback: const MaterialFeedbackPresenter(),
    config: const NimvelloConfig(
      appName: 'Nimvello Catalog',
      // No real backend -- MockArticlesRemoteDataSource (constructed by
      // each module, see articles_repository.dart) stands in for one, so
      // this URL is never actually dialed.
      apiBaseUrl: 'https://example.invalid',
      notifications: NotificationConfig(
        enabled: false,
        provider: PushProvider.none,
      ),
    ),
    plugins: [
      NimvelloDbPlugin(
        databaseName: 'nimvello_catalog.db',
        version: 1,
        migrations: [CreateCatalogSchema()],
      ),
      NimvelloOfflinePlugin(source: toggleSource),
    ],
  );

  // Registered so the catalog page can reach this exact instance to flip
  // simulated connectivity from its online/offline `Switch`, and so each
  // module factory can resolve it once and pass it explicitly into
  // `articlesRepository(toggleSource)` -- the data layer itself never calls
  // `Get.find` for it.
  Get.put<ToggleConnectivitySource>(toggleSource, permanent: true);

  runApp(const NimvelloCatalogApp());
}

class NimvelloCatalogApp extends StatelessWidget {
  const NimvelloCatalogApp({super.key});

  @override
  Widget build(BuildContext context) {
    return GetMaterialApp(
      title: 'Nimvello Catalog',
      initialRoute: AppRoutes.catalog,
      getPages: AppPages.routes,
      localizationsDelegates: const [DefaultMaterialLocalizations.delegate],
      builder: (context, child) {
        final brightness = MediaQuery.platformBrightnessOf(context);
        return Theme(
          data: ThemeData(
            useMaterial3: true,
            colorSchemeSeed: const Color(0xFF6750A4),
            brightness: brightness,
            extensions: [
              brightness == Brightness.dark
                  ? DesignTokens.dark
                  : DesignTokens.light,
            ],
          ),
          child: ScaffoldMessenger(child: child!),
        );
      },
    );
  }
}
