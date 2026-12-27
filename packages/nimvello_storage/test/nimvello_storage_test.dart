import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';
import 'package:shared_preferences_platform_interface/types.dart';
import 'package:nimvello_storage/nimvello_storage.dart';
import 'package:nimvello_storage/testing.dart';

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
    'FakeStorage implements token store without disk initialization',
    () async {
      final TokenStore storage = FakeStorage();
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

  test('a preference write that the platform refuses throws', () async {
    final storage = await _storageOn(_RefusingStore({'flutter.held': 'old'}));
    final refused = throwsA(
      isA<StorageException>().having((e) => e.key, 'key', 'held'),
    );

    for (final value in <Object>[
      'new',
      1,
      1.5,
      true,
      <String>['a'],
      {'a': 1},
    ]) {
      await expectLater(storage.set('held', value), refused);
    }
    await expectLater(storage.remove('held'), refused);
    await expectLater(storage.clear(), throwsA(isA<StorageException>()));
    // Nothing was there to keep.
    await storage.remove('absent');
  });

  test('what the platform throws there is the cause', () async {
    final storage = await _storageOn(
      _RefusingStore({}, error: StateError('x')),
    );

    await expectLater(
      storage.set('key', 'value'),
      throwsA(
        isA<StorageException>().having((e) => e.cause, 'cause', isStateError),
      ),
    );
  });

  test('a plaintext copy that stays fails removeSecure', () async {
    final storage = await _storageOn(
      _RefusingStore({'flutter.key': 'plaintext'}),
      secureStorage: _FixedSecureStorage(),
    );

    await expectLater(
      storage.removeSecure('key'),
      throwsA(
        isA<SecureStorageException>()
            .having(
              (e) => e.operation,
              'operation',
              SecureStorageOperation.delete,
            )
            .having((e) => e.cause, 'cause', isA<StorageException>()),
      ),
    );
  });

  test('a refused remove fails again when it is retried', () async {
    final storage = await _storageOn(_RefusingStore({'flutter.k': 'v'}));

    for (var attempt = 0; attempt < 2; attempt++) {
      await expectLater(storage.remove('k'), throwsA(isA<StorageException>()));
    }
    expect(storage.get<String>('k'), 'v');
    // Nothing is there to remove, whatever the platform answers.
    await storage.remove('absent');
  });

  test(
    'a refused remove fails when the platform cache drops the key',
    () async {
      // Linux and Windows drop the key from their cache, then fail to write.
      final storage = await _storageOn(_ForgettingStore({'flutter.k': 'v'}));

      for (var attempt = 0; attempt < 2; attempt++) {
        await expectLater(
          storage.remove('k'),
          throwsA(isA<StorageException>()),
        );
      }
      await storage.remove('absent');
    },
  );

  test('a retried removeSecure tries both copies and keeps failing', () async {
    const flag = 'flutter.__velora_secure_fallback__.pin';
    final store = _RefusingStore({'flutter.pin': '1', flag: true});
    final storage = await _storageOn(
      store,
      secureStorage: _FixedSecureStorage(),
      allowInsecureFallback: true,
    );

    for (var attempt = 0; attempt < 3; attempt++) {
      store.removed.clear();
      await expectLater(
        storage.removeSecure('pin'),
        throwsA(isA<SecureStorageException>()),
      );
      expect(store.removed, ['flutter.pin', flag]);
    }
  });

  test('clear keeps the secure values that fell back', () async {
    SharedPreferences.resetStatic();
    SharedPreferences.setMockInitialValues({'preference': 'value'});
    final storage = await StorageService.initialize(
      secureStorage: _FailingSecureStorage(),
      allowInsecureFallback: true,
    );
    await storage.setSecure('pin', '1');
    await storage.setToken('token');

    await storage.clear();

    expect(storage.get<String>('preference'), isNull);
    expect(await storage.getSecure('pin'), '1');
    expect(await storage.getToken(), 'token');
  });

  test('preferences that cannot be opened are a StorageException', () async {
    await expectLater(
      _storageOn(_DeadStore()),
      throwsA(
        isA<StorageException>().having((e) => e.cause, 'cause', isStateError),
      ),
    );
  });

  test(
    'a fallback write that is refused is a secure storage failure',
    () async {
      final storage = await _storageOn(
        _RefusingStore({}),
        secureStorage: _FailingSecureStorage(),
        allowInsecureFallback: true,
      );

      await expectLater(
        storage.setToken('token'),
        throwsA(isA<SecureStorageException>()),
      );
    },
  );

  test('getJson tells nothing apart from what is not an object', () async {
    SharedPreferences.resetStatic();
    SharedPreferences.setMockInitialValues({'broken': '{', 'number': 1});
    for (final NimvelloStorage storage in [
      await StorageService.initialize(),
      FakeStorage(),
    ]) {
      await storage.set('broken', '{');
      await storage.set('number', 1);
      await storage.setJson('null', null);
      expect(storage.getJson('absent'), isNull);
      expect(storage.getJson('null'), isNull);
      for (final key in ['broken', 'number']) {
        expect(
          () => storage.getJson(key),
          throwsA(isA<StorageException>().having((e) => e.key, 'key', key)),
        );
      }
    }
  });

  test('FakeStorage fails on demand and changes nothing', () async {
    final storage = FakeStorage();
    await storage.set('key', 'old');
    await storage.setToken('token');

    storage.failure = 'disk full';
    for (final change in [
      () => storage.set('key', 'new'),
      () => storage.setJson('key', {'a': 1}),
      () => storage.remove('key'),
      storage.clear,
      storage.reload,
    ]) {
      await expectLater(change(), throwsA(isA<StorageException>()));
    }
    expect(storage.get<String>('key'), 'old');

    storage.secureFailure = 'locked';
    await expectLater(
      storage.getToken(),
      throwsA(isA<SecureStorageException>()),
    );
    await expectLater(
      storage.setSecure('pin', '1'),
      throwsA(isA<SecureStorageException>()),
    );
    await expectLater(
      storage.clearToken(),
      throwsA(isA<SecureStorageException>()),
    );

    storage.secureFailure = null;
    expect(await storage.getToken(), 'token');
  });

  test('FakeStorage handles secure values', () async {
    final storage = FakeStorage();
    await storage.set('preference', 'value');
    await storage.setSecure('key', 'value');
    await storage.reload();
    expect(storage.get<String>('preference'), 'value');
    expect(await storage.getSecure('key'), 'value');
    await storage.removeSecure('key');
    expect(await storage.getSecure('key'), isNull);
  });
}

Future<StorageService> _storageOn(
  SharedPreferencesStorePlatform store, {
  FlutterSecureStorage? secureStorage,
  bool allowInsecureFallback = false,
}) {
  SharedPreferences.resetStatic();
  SharedPreferencesStorePlatform.instance = store;
  return StorageService.initialize(
    secureStorage: secureStorage,
    allowInsecureFallback: allowInsecureFallback,
  );
}

/// Reads, and answers every change with `false`, or throws [error].
class _RefusingStore extends InMemorySharedPreferencesStore {
  _RefusingStore(super.data, {this.error}) : super.withData();
  final Object? error;
  final removed = <String>[];

  Future<bool> _refuse() async {
    if (error case final error?) throw error;
    return false;
  }

  @override
  Future<bool> setValue(String valueType, String key, Object value) =>
      _refuse();

  @override
  Future<bool> remove(String key) {
    removed.add(key);
    return _refuse();
  }

  @override
  Future<bool> clear() => _refuse();

  @override
  Future<bool> clearWithParameters(ClearParameters parameters) => _refuse();
}

class _ForgettingStore extends InMemorySharedPreferencesStore {
  _ForgettingStore(super.data) : super.withData();

  @override
  Future<bool> remove(String key) async {
    await super.remove(key);
    return false;
  }
}

class _DeadStore extends InMemorySharedPreferencesStore {
  _DeadStore() : super.empty();

  @override
  Future<Map<String, Object>> getAllWithParameters(
    GetAllParameters parameters,
  ) async => throw StateError('dead');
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

  @override
  Future<void> delete({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {}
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
