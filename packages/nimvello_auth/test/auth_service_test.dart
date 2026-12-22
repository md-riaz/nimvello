import 'dart:async';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nimvello_auth/nimvello_auth.dart';
import 'package:nimvello_http/nimvello_http.dart';
import 'package:nimvello_storage/nimvello_storage.dart';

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
        api: ApiHttpClient(baseUrl: 'https://example.test'),
        storage: storage,
        tokenStore: tokens,
        config: const AuthConfig(),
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

  test('a login waits for a running logout and keeps its session', () async {
    final api = _LoginApi();
    final auth = await AuthService(
      api: api,
      storage: await InMemoryStorage().init(),
      config: const AuthConfig(),
    ).init();
    final slow = _SlowLogout();
    auth.attachLogoutCoordinator(slow);
    await auth.login({'email': 'first'});
    expect(api.logins, 1);

    final logout = auth.logout();
    expect(auth.logout(), same(logout));
    final login = auth.login({'email': 'second'});
    await Future<void>.delayed(Duration.zero);
    expect(api.logins, 1);

    slow.server.complete();
    await logout;
    await login;
    expect(api.logins, 2);
    expect(auth.check, isTrue);
    expect(await auth.token(), 'token-2');
  });

  testWidgets('a server that does not answer cannot block a logout', (
    tester,
  ) async {
    final api = _LoginApi();
    final server = _SilentServer();
    api.dio.httpClientAdapter = server;
    final auth = await AuthService(
      api: api,
      storage: await InMemoryStorage().init(),
      config: const AuthConfig(),
    ).init();
    await auth.login({'email': 'first'});

    var ended = false;
    unawaited(auth.logout().then((_) => ended = true));
    await tester.pump(const Duration(seconds: 9));
    expect(ended, isFalse);
    await tester.pump(const Duration(seconds: 2));
    expect(ended, isTrue);
    expect(server.cancelled, isTrue);
    expect(auth.check, isFalse);
    expect(await auth.token(), isNull);
  });
}

class _LoginApi extends ApiHttpClient {
  _LoginApi() : super(baseUrl: 'https://example.test');

  int logins = 0;

  @override
  Future<ApiResponse<T>> post<T>(
    String path, {
    Object? data,
    T Function(Object? value)? parser,
    bool userScoped = true,
  }) {
    logins++;
    return Future.value(
      ApiResponse(
        success: true,
        data: parser!({
          'token': 'token-$logins',
          'user': {'id': logins, 'name': 'User $logins'},
        }),
      ),
    );
  }
}

/// Never answers, and records whether the request was given up.
class _SilentServer implements HttpClientAdapter {
  bool cancelled = false;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) {
    unawaited(cancelFuture?.whenComplete(() => cancelled = true));
    return Completer<ResponseBody>().future;
  }

  @override
  void close({bool force = false}) {}
}

class _SlowLogout implements LogoutHandler {
  final server = Completer<void>();

  @override
  Future<void> run({
    required Future<void> Function() remoteLogout,
    required Future<void> Function() clearSession,
  }) async {
    await server.future;
    await clearSession();
  }
}

class _MemoryTokenStore implements TokenStore {
  String? value;

  @override
  Future<String?> getToken() async => value;

  @override
  Future<void> setToken(String token) async => value = token;

  @override
  Future<void> clearToken() async => value = null;
}

class _ClearSessionHandler implements LogoutHandler {
  @override
  Future<void> run({
    required Future<void> Function() remoteLogout,
    required Future<void> Function() clearSession,
  }) => clearSession();
}
