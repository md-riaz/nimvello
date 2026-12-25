import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';
import 'package:nimvello_storage/nimvello_storage.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('initialize supports repeated and concurrent calls', () async {
    SharedPreferences.setMockInitialValues({'existing': 'value'});
    final services = await Future.wait([
      StorageService.initialize(),
      StorageService.initialize(),
    ]);

    expect(services[0], isNot(same(services[1])));
    expect(services[0].get<String>('existing'), 'value');
    expect(services[1].get<String>('existing'), 'value');

    final repeated = await StorageService.initialize();
    expect(repeated, isNot(same(services[0])));
    expect(repeated.get<String>('existing'), 'value');
  });

  test('initialize forwards token key and fallback configuration', () async {
    SharedPreferences.setMockInitialValues({'custom.token': 'token'});
    final storage = await StorageService.initialize(
      secureStorage: _FailingSecureStorage(),
      tokenKey: 'custom.token',
      allowInsecureFallback: true,
    );

    expect(await storage.getToken(), 'token');
  });

  test(
    'InMemoryStorage implements token store without disk initialization',
    () async {
      final TokenStore storage = await InMemoryStorage().init();
      expect(await storage.getToken(), isNull);
      await storage.setToken('token');
      expect(await storage.getToken(), 'token');
      await storage.clearToken();
      expect(await storage.getToken(), isNull);
    },
  );

  test('a secure read removes plaintext only when there is some', () async {
    final store = _CountingStore({'flutter.key': 'stale'});
    SharedPreferences.resetStatic();
    SharedPreferencesStorePlatform.instance = store;
    final storage = await StorageService.initialize(
      secureStorage: _FixedSecureStorage(),
    );

    expect(await storage.getSecure('key'), 'secret');
    expect(store.removed, ['flutter.key']);
    expect(await storage.getSecure('key'), 'secret');
    expect(store.removed, ['flutter.key']);
  });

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

class _CountingStore extends InMemorySharedPreferencesStore {
  _CountingStore(super.data) : super.withData();
  final removed = <String>[];

  @override
  Future<bool> remove(String key) {
    removed.add(key);
    return super.remove(key);
  }
}

class _FixedSecureStorage extends FlutterSecureStorage {
  @override
  Future<String?> read({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async => 'secret';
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
