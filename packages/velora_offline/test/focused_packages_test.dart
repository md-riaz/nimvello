import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:velora_auth/velora_auth.dart';
import 'package:velora_core/velora_core.dart';
import 'package:velora_http/velora_http.dart';
import 'package:velora_offline/velora_offline.dart';
import 'package:velora_storage/velora_storage.dart';

class _Config {
  final auth = const VeloraAuthConfig();
}

void main() {
  test(
    'registers against focused packages and excludes auth endpoints',
    () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      Get.testMode = true;
      FlutterSecureStorage.setMockInitialValues({});
      SharedPreferences.setMockInitialValues({});
      final storage = await VeloraStorageService().init();
      final api = VeloraHttpClient(baseUrl: 'https://example.test');
      Get.put<VeloraStorageService>(storage);
      Get.put<VeloraHttpClient>(api);
      Get.put<VeloraLifecycleRegistry>(VeloraLifecycleRegistry());
      final config = _Config();

      await VeloraOfflinePlugin(source: ToggleConnectivitySource(online: false))
          .register(VeloraContext(config));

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
      expect(VeloraOffline.queue.api, same(api));
      Get.reset();
    },
  );
}
