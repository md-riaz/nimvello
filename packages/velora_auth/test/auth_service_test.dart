import 'package:flutter_test/flutter_test.dart';
import 'package:velora_auth/velora_auth.dart';
import 'package:velora_http/velora_http.dart';
import 'package:velora_storage/velora_storage.dart';

void main() {
  test(
    'uses an injected token store to restore and clear the session',
    () async {
      final storage = await InMemoryStorage().init();
      await storage.setJson('velora.auth.user', {
        'id': 7,
        'name': 'Admin',
        'email': 'admin@example.test',
      });
      final tokens = _MemoryTokenStore()..value = 'auth-token';
      final auth = await AuthService(
        api: VeloraHttpClient(baseUrl: 'https://example.test'),
        storage: storage,
        tokenStore: tokens,
        config: const VeloraAuthConfig(),
      ).init();
      auth.attachLogoutCoordinator(_ClearSessionHandler());

      expect(auth.check, isTrue);
      expect(auth.user?.id, 7);

      await auth.logout();

      expect(auth.currentUser.value, isNull);
      expect(storage.getJson('velora.auth.user'), isNull);
      expect(tokens.value, isNull);
    },
  );
}

class _MemoryTokenStore implements VeloraTokenStore {
  String? value;

  @override
  Future<String?> getToken() async => value;

  @override
  Future<void> setToken(String token) async => value = token;

  @override
  Future<void> clearToken() async => value = null;
}

class _ClearSessionHandler implements VeloraLogoutHandler {
  @override
  Future<void> run({
    required Future<void> Function() remoteLogout,
    required Future<void> Function() clearSession,
  }) => clearSession();
}
