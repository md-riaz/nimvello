import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:nimvello_auth/nimvello_auth.dart';
import 'package:nimvello_auth/testing.dart';
import 'package:nimvello_http/nimvello_http.dart';
import 'package:nimvello_storage/nimvello_storage.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';

import 'support/session_stores.dart' show MemorySecrets;

/// A platform that answers reads before it has applied a write that is held.
class _SlowPlatform extends SharedPreferencesStorePlatform {
  final values = <String, Object>{};
  Completer<void>? gate;

  @override
  Future<Map<String, Object>> getAll() async => Map.of(values);

  @override
  Future<bool> setValue(String valueType, String key, Object value) async {
    final held = key == 'flutter.theme' ? gate : null;
    await held?.future;
    values[key] = value;
    return true;
  }

  @override
  Future<bool> remove(String key) async {
    values.remove(key);
    return true;
  }

  @override
  Future<bool> clear() async {
    values.clear();
    return true;
  }
}

void main() {
  test(
    'a sign-in does not revert a preference that is being written',
    () async {
      final platform = SharedPreferencesStorePlatform.instance =
          _SlowPlatform();
      final storage = await StorageService.initialize();
      await storage.set('theme', 'light');
      final auth = await AuthService(
        api: ApiHttpClient(baseUrl: ''),
        storage: storage,
        secretStore: MemorySecrets(),
        config: const AuthConfig(),
        driver: FakeAuthDriver(),
      ).init();

      final gate = platform.gate = Completer<void>();
      final written = storage.set('theme', 'dark');
      await auth.login('credentials');
      expect(storage.get<String>('theme'), 'dark');
      gate.complete();
      await written;
      expect(storage.get<String>('theme'), 'dark');
    },
  );
}
