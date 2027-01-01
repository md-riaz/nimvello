import 'package:dio/dio.dart' as dio;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nimvello/nimvello.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Upgrading an app must keep the user signed in, so what earlier versions
/// stored under these keys must still be read.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  tearDown(Nimvello.reset);

  test('a session stored by an earlier version is restored', () async {
    SharedPreferences.setMockInitialValues({
      'velora.auth.user': '{"id":7,"name":"Ada","permissions":["a.view"]}',
    });
    FlutterSecureStorage.setMockInitialValues({
      'velora.auth.token': 'stored-token',
    });

    await Nimvello.boot(
      config: const NimvelloConfig(
        appName: 'Upgrade',
        apiBaseUrl: 'https://api.test',
        notifications: NotificationConfig(enabled: false),
      ),
    );

    expect(Nimvello.auth.check, isTrue);
    expect(Nimvello.auth.user?.id, 7);
    expect(Nimvello.permission.can('a.view'), isTrue);
    expect(await Nimvello.auth.token(), 'stored-token');
    String? sent;
    (Nimvello.api as NimvelloApiService).dio.interceptors.add(
      dio.InterceptorsWrapper(
        onRequest: (options, handler) {
          sent = options.headers['Authorization'] as String?;
          handler.resolve(
            dio.Response(requestOptions: options, data: const {}),
          );
        },
      ),
    );
    await Nimvello.api.get<Object?>('/things');
    expect(sent, 'Bearer stored-token');
  });
}
