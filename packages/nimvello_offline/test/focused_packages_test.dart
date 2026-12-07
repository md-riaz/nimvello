import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:nimvello_auth/nimvello_auth.dart';
import 'package:nimvello_core/nimvello_core.dart';
import 'package:nimvello_http/nimvello_http.dart';
import 'package:nimvello_offline/nimvello_offline.dart';
import 'package:nimvello_storage/nimvello_storage.dart';

class _Config {
  final auth = const NimvelloAuthConfig();
}

void main() {
  test(
    'registers against focused packages and excludes auth endpoints',
    () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      Get.testMode = true;
      FlutterSecureStorage.setMockInitialValues({});
      SharedPreferences.setMockInitialValues({});
      final storage = await NimvelloStorageService().init();
      final api = NimvelloHttpClient(baseUrl: 'https://example.test');
      Get.put<NimvelloStorageService>(storage);
      Get.put<NimvelloHttpClient>(api);
      Get.put<NimvelloLifecycleRegistry>(NimvelloLifecycleRegistry());
      final config = _Config();

      await NimvelloOfflinePlugin(
        source: ToggleConnectivitySource(online: false),
      ).register(NimvelloContext(config));

      final interceptor = api.dio.interceptors
          .whereType<OfflineQueueInterceptor>()
          .single;
      expect(
        interceptor.excludedPaths,
        containsAll([
          config.auth.loginEndpoint,
          config.auth.logoutEndpoint,
          config.auth.meEndpoint,
        ]),
      );
      expect(NimvelloOffline.queue.api, same(api));
      Get.reset();
    },
  );
}
