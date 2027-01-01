import 'dart:async';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nimvello_auth/nimvello_auth.dart';
import 'package:nimvello_http/nimvello_http.dart';
import 'package:nimvello_storage/testing.dart';

import 'support/logout_handlers.dart';
import 'support/session_stores.dart';

void main() {
  test(
    'moves the token of an injected store to restore and clear the session',
    () async {
      final storage = FakeStorage();
      await storage.setJson('velora.auth.user', {
        'id': 7,
        'name': 'Admin',
        'email': 'admin@example.test',
      });
      final secrets = MemorySecrets()..token = 'auth-token';
      final auth = await AuthService(
        api: ApiHttpClient(baseUrl: 'https://example.test'),
        storage: storage,
        secretStore: secrets,
        config: const AuthConfig(),
      ).init();
      auth.attachLogoutCoordinator(_CountingLogout());

      expect(auth.check, isTrue);
      expect(auth.user?.id, 7);
      expect(await auth.token(), 'auth-token');
      expect(secrets.token, isNull);
      expect(secrets.values, {secretKey(storage): 'auth-token'});
      expect(storage.getJson('velora.auth.user'), isNull);

      await auth.logout();

      expect(auth.currentUser.value, isNull);
      expect(storedUser(storage), isNull);
      expect(secrets.values, isEmpty);
    },
  );

  test('a login waits for a running logout and keeps its session', () async {
    final api = _LoginApi();
    final auth = await AuthService(
      api: api,
      storage: FakeStorage(),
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

  test('requests with an expired token end the session once', () async {
    final (_, auth, logout) = await _signedIn();
    final session = auth.requestSession()!;
    final ended = await Future.wait([
      for (var i = 0; i < 3; i++) session.reject('token-1'),
    ]);
    await Future<void>.delayed(Duration.zero);
    expect(ended, everyElement(isTrue));
    expect(logout.runs, 1);
    expect(auth.currentUser.value, isNull);
    expect(await auth.token(), isNull);
    expect(auth.sessionExpired, isTrue);

    await auth.login({'email': 'second'});
    expect(auth.sessionExpired, isFalse);

    // An answer that was still on its way belongs to the old session.
    expect(await session.reject('token-1'), isTrue);
    await Future<void>.delayed(Duration.zero);
    expect(logout.runs, 1);
    expect(await auth.token(), 'token-2');
  });

  test('a rejected token does not start a second logout', () async {
    final (_, auth, _) = await _signedIn();
    final slow = _SlowLogout();
    auth.attachLogoutCoordinator(slow);
    final logout = auth.logout();
    expect(await auth.requestSession()!.reject('token-1'), isTrue);
    expect(auth.logout(), same(logout));
    expect(auth.sessionExpired, isFalse);
    slow.server.complete();
    await logout;
  });

  test('a rejected token without a session ends nothing', () async {
    final (_, auth, logout) = await _signedIn();
    final session = auth.requestSession()!;
    await auth.logout();
    expect(session.hasEnded, isTrue);
    expect(await session.credential(), isNull);
    expect(await session.reject('token-1'), isTrue);
    expect(logout.runs, 1);
    expect(auth.requestSession(), isNull);
    expect(await auth.token(), isNull);
  });

  test('a slow re-read cannot end the next session', () async {
    final secrets = MemorySecrets();
    final (_, auth, _) = await _signedIn(secretStore: secrets);
    final slow = secrets.slowRead = Completer<String?>();
    final ended = auth.requestSession()!.reject('token-1');
    await Future<void>.delayed(Duration.zero);
    secrets.slowRead = null;
    await auth.logout();
    await auth.login({'email': 'second'});

    slow.complete('token-1');
    expect(await ended, isTrue);
    await Future<void>.delayed(Duration.zero);
    expect(auth.check, isTrue);
  });

  test('a login fails when the server refuses its token at once', () async {
    final api = _LoginApi();
    late final AuthService auth;
    auth = await AuthService(
      api: api,
      storage: FakeStorage(),
      config: const AuthConfig(),
      onLoginSuccess: (_) async {
        await auth.requestSession()!.reject('token-1');
      },
    ).init();
    auth.attachLogoutCoordinator(_CountingLogout());
    await expectLater(
      auth.login({'email': 'first'}),
      throwsA(
        isA<ApiException>().having((e) => e.sessionEnded, 'ended', isTrue),
      ),
    );
    await Future<void>.delayed(Duration.zero);
    expect(auth.state.value, SessionState.guest);
    expect(await auth.token(), isNull);
  });

  test('a logout by the user is not an expired session', () async {
    final (_, auth, _) = await _signedIn();
    await auth.logout();
    expect(auth.sessionExpired, isFalse);
  });

  test('a user is identified by id, uuid, or what the app names', () async {
    final (_, auth, _) = await _signedIn();
    expect(auth.userId, '1');
    auth.currentUser.value = const AuthUser(id: 0, name: 'No id');
    expect(auth.userId, isNull);
    auth.currentUser.value = _PhoneUser();
    expect(auth.userId, 'u-1');
    await auth.logout();
    expect(auth.userId, isNull);

    final (_, byPhone, _) = await _signedIn(
      config: AuthConfig(userIdExtractor: (user) => user.toJson()['phone']),
    );
    byPhone.currentUser.value = _PhoneUser();
    expect(byPhone.userId, '+100');
  });

  test('an app can keep the session on a 401', () async {
    final (_, auth, logout) = await _signedIn(
      config: const AuthConfig(endSessionOnUnauthorized: false),
    );
    expect(await auth.requestSession()!.reject('token-1'), isFalse);
    expect(auth.check, isTrue);
    expect(logout.runs, 0);
  });

  test('a late answer of me() cannot bring a signed out user back', () async {
    final (_, auth, _) = await _signedIn();
    final api = auth.api as _LoginApi;
    final answer = api.slowUser = Completer<Map<String, dynamic>>();

    final me = auth.me();
    await auth.logout();
    answer.complete({'id': 1, 'name': 'User 1'});

    expect(await me, isNull);
    expect(auth.currentUser.value, isNull);
    expect(auth.check, isFalse);
    expect(storedUser(auth.storage), isNull);
  });

  test('a late answer of me() cannot replace the next user', () async {
    final (_, auth, _) = await _signedIn();
    final api = auth.api as _LoginApi;
    final answer = api.slowUser = Completer<Map<String, dynamic>>();

    final me = auth.me();
    await auth.logout();
    await auth.login({'email': 'second'});
    answer.complete({'id': 1, 'name': 'User 1'});

    expect(await me, isNull);
    expect(auth.user?.id, 2);
  });

  test('logout while me() saves the user does not report it', () async {
    final storage = _SlowUserStorage();
    final refreshed = <Object>[];
    final api = _LoginApi();
    final auth = await AuthService(
      api: api,
      storage: storage,
      config: const AuthConfig(),
      onUserRefreshed: refreshed.add,
    ).init();
    await auth.login({'email': 'first'});
    final answer = api.slowUser = Completer<Map<String, dynamic>>();
    final write = storage.hold = Completer<void>();

    final me = auth.me();
    answer.complete({'id': 1, 'name': 'User 1'});
    await Future<void>.delayed(Duration.zero);
    // The logout waits for the write that is under way.
    final logout = auth.logout();
    write.complete();
    await logout;

    expect(await me, isNull);
    expect(refreshed, isEmpty);
    expect(storedUser(storage), isNull);
  });

  test('a token without its user is dropped at start', () async {
    final storage = FakeStorage();
    await storage.setToken('left-over');

    final auth = await AuthService(
      api: ApiHttpClient(baseUrl: 'https://example.test'),
      storage: storage,
      config: const AuthConfig(),
    ).init();

    expect(auth.check, isFalse);
    expect(await auth.token(), isNull);
  });

  testWidgets('a server that does not answer cannot block a logout', (
    tester,
  ) async {
    final api = _LoginApi();
    final server = _SilentServer();
    api.dio.httpClientAdapter = server;
    final auth = await AuthService(
      api: api,
      storage: FakeStorage(),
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

/// Signed in as the first user.
Future<(ApiHttpClient, AuthService, _CountingLogout)> _signedIn({
  AuthConfig config = const AuthConfig(),
  SessionSecretStore? secretStore,
}) async {
  final api = _LoginApi();
  final auth = await AuthService(
    api: api,
    storage: FakeStorage(),
    secretStore: secretStore,
    config: config,
  ).init();
  final logout = _CountingLogout();
  auth.attachLogoutCoordinator(logout);
  await auth.login({'email': 'first'});
  return (api, auth, logout);
}

class _PhoneUser implements Authenticatable {
  @override
  List<String> get roles => const [];

  @override
  List<String> get permissions => const [];

  @override
  List<String> get features => const [];

  @override
  Map<String, dynamic> toJson() => {'id': 0, 'uuid': 'u-1', 'phone': '+100'};
}

/// Counts the logouts.
class _CountingLogout extends TestLogoutHandler {
  int runs = 0;

  @override
  Future<CleanupResult> run({
    required Future<void> Function() remoteLogout,
    required Future<void> Function() clearSession,
    required List<String> pending,
    required void Function(String hook) onRecovered,
  }) async {
    runs++;
    await clearSession();
    return const Clean();
  }
}

class _LoginApi extends ApiHttpClient {
  _LoginApi() : super(baseUrl: 'https://example.test');

  int logins = 0;
  Completer<Map<String, dynamic>>? slowUser;

  @override
  Future<ApiResponse<T>> get<T>(
    String path, {
    Map<String, dynamic>? queryParameters,
    T Function(Object? value)? parser,
    bool userScoped = true,
  }) async => ApiResponse(success: true, data: parser!(await slowUser!.future));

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

class _SlowLogout extends TestLogoutHandler {
  final server = Completer<void>();

  @override
  Future<CleanupResult> run({
    required Future<void> Function() remoteLogout,
    required Future<void> Function() clearSession,
    required List<String> pending,
    required void Function(String hook) onRecovered,
  }) async {
    await server.future;
    await clearSession();
    return const Clean();
  }
}

class _SlowUserStorage extends FakeStorage {
  Completer<void>? hold;

  @override
  Future<void> set(String key, Object value) async {
    final held = hold;
    hold = null;
    await super.set(key, value);
    await held?.future;
  }
}
