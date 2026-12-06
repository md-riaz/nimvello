import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:nimvello_storage/nimvello_storage.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('initialize supports repeated and concurrent calls', () async {
    SharedPreferences.setMockInitialValues({'existing': 'value'});
    final services = await Future.wait([
      NimvelloStorageService.initialize(),
      NimvelloStorageService.initialize(),
    ]);

    expect(services[0], isNot(same(services[1])));
    expect(services[0].get<String>('existing'), 'value');
    expect(services[1].get<String>('existing'), 'value');

    final repeated = await NimvelloStorageService.initialize();
    expect(repeated, isNot(same(services[0])));
    expect(repeated.get<String>('existing'), 'value');
  });

  test('initialize forwards token key and fallback configuration', () async {
    SharedPreferences.setMockInitialValues({'custom.token': 'token'});
    final storage = await NimvelloStorageService.initialize(
      secureStorage: _FailingSecureStorage(),
      tokenKey: 'custom.token',
      allowInsecureFallback: true,
    );

    expect(await storage.getToken(), 'token');
  });

  test(
    'InMemoryStorage implements token store without disk initialization',
    () async {
      final NimvelloTokenStore storage = await InMemoryStorage().init();
      expect(await storage.getToken(), isNull);
      await storage.setToken('token');
      expect(await storage.getToken(), 'token');
      await storage.clearToken();
      expect(await storage.getToken(), isNull);
    },
  );

  test('InMemoryStorage handles secure values', () async {
    final storage = await InMemoryStorage().init();
    await storage.set('preference', 'value');
    await storage.setSecure('key', 'value');
    await storage.reload();
    expect(storage.get<String>('preference'), 'value');
    expect(await storage.getSecure('key'), 'value');
    await storage.removeSecure('key');
    expect(await storage.getSecure('key'), isNull);
  });
}

class _FailingSecureStorage extends FlutterSecureStorage {
  @override
  Future<String?> read({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async => throw StateError('secure storage unavailable');
}
