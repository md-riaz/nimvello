import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:nimvello_auth/nimvello_auth.dart';
import 'package:nimvello_http/nimvello_http.dart';
import 'package:nimvello_storage/nimvello_storage.dart';

void main() {
  test('a stalled token refresh does not write after a logout', () async {
    final storage = InMemoryStorage();
    await storage.init();
    final tokens = _Tokens();
    final driver = _Driver();
    final auth = await AuthService(
      api: ApiHttpClient(baseUrl: ''),
      storage: storage,
      tokenStore: tokens,
      config: const AuthConfig(),
      driver: driver,
    ).init();
    await auth.login('ada');

    // A store that answers one read late, as a busy keyring does.
    final stall = tokens.stall = Completer<void>();
    driver.refresh('second');
    tokens.stall = null; // Only a read that the refresh made is late.
    await auth.logout();
    stall.complete();
    await Future<void>.delayed(Duration.zero);

    expect(tokens.value, isNull);
  });

  test('refreshes that cannot be saved keep the session', () async {
    final storage = InMemoryStorage();
    await storage.init();
    final tokens = _Tokens();
    final driver = _Driver();
    final auth = await AuthService(
      api: ApiHttpClient(baseUrl: ''),
      storage: storage,
      tokenStore: tokens,
      config: const AuthConfig(),
      driver: driver,
    ).init();
    await auth.login('ada');

    tokens.refusesWrites = true;
    for (final secret in ['second', 'third']) {
      driver.refresh(secret);
      await Future<void>.delayed(Duration.zero);
    }

    expect(auth.check, isTrue);
    expect(tokens.value, 'first');
  });
}

class _Tokens implements TokenStore {
  bool refusesWrites = false;
  String? value;
  Completer<void>? stall;

  @override
  Future<String?> getToken() async {
    final found = value;
    final wait = stall;
    await wait?.future;
    return found;
  }

  @override
  Future<void> setToken(String token) async {
    if (refusesWrites) {
      throw const SecureStorageException(SecureStorageOperation.write, 'full');
    }
    value = token;
  }

  @override
  Future<void> clearToken() async => value = null;
}

base class _Driver extends AuthDriver {
  late AuthSink _sink;

  void refresh(String secret) => _sink.update(_session(secret));

  AuthSession _session(String secret) => AuthSession(
    principal: AuthUser.fromJson(const {'id': 7}),
    secret: secret,
  );

  @override
  Future<AuthResult> signIn(Object credentials, AuthSink sink) async {
    _sink = sink;
    return AuthSuccess(_session('first'));
  }

  @override
  Authenticatable parsePrincipal(Map<String, dynamic> json) =>
      AuthUser.fromJson(json);
}
