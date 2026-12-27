import 'dart:async';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nimvello_auth/nimvello_auth.dart';
import 'package:nimvello_auth/testing.dart';
import 'package:nimvello_http/nimvello_http.dart';
import 'package:nimvello_storage/nimvello_storage.dart';
import 'package:nimvello_storage/testing.dart';

const _ada = AuthUser(id: 1, name: 'Ada');
const _bob = AuthUser(id: 2, name: 'Bob');

Future<AuthService> _service(
  AuthDriver driver, {
  FakeStorage? storage,
  TokenStore? tokens,
}) async => AuthService(
  api: ApiHttpClient(baseUrl: ''),
  storage: storage ?? FakeStorage(),
  tokenStore: tokens,
  config: const AuthConfig(),
  driver: driver,
).init();

Future<void> _settle() async {
  for (var i = 0; i < 5; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  test('a logout cancels a sign-in that still runs', () async {
    final driver = _Held();
    final auth = await _service(driver);
    final login = auth.login('me');
    final refused = expectLater(login, throwsA(isA<AuthCancelledException>()));
    await _settle();

    await auth.logout();
    expect(driver.cancelled, [driver.sink]);
    expect(auth.isSigningIn, isFalse);

    // The driver signs in although it was told to give up.
    driver.succeed();
    await refused;

    expect(auth.check, isFalse);
    expect(await auth.token(), isNull);
    expect(driver.signedOut.map((s) => s.secret), ['fake-secret']);
    expect(driver.signOuts, [true]);
  });

  test('a later sign-in takes the place of one that still runs', () async {
    final driver = _Held();
    final auth = await _service(driver);
    final first = expectLater(
      auth.login('first'),
      throwsA(isA<AuthCancelledException>()),
    );
    await _settle();
    final firstDone = driver.held;
    final second = auth.login('second');
    await _settle();
    driver.principal = _bob;
    driver.succeed();
    await second;

    firstDone.complete();
    await first;

    expect(auth.check, isTrue);
    expect(auth.userId, '2');
    expect(driver.signOuts, [true]);
  });

  test('a challenge does not survive a logout', () async {
    final driver = FakeAuthDriver(challenge: 'otp');
    final auth = await _service(driver);
    await auth.signIn('me');

    await auth.logout();

    expect(driver.cancelled, hasLength(1));
    await expectLater(auth.answer('otp', '1'), throwsStateError);
    expect(auth.check, isFalse);
  });

  test('only the pending challenge can be answered', () async {
    final driver = FakeAuthDriver(challenge: Object());
    final auth = await _service(driver);
    final first = driver.challenge!;
    await auth.signIn('ada');
    final second = driver.challenge = Object();
    await auth.signIn('bob');

    await expectLater(auth.answer(first, '1'), throwsStateError);
    await auth.answer(second, '1');

    expect(auth.check, isTrue);
  });

  test('a cancelled challenge cannot be answered', () async {
    final driver = FakeAuthDriver(challenge: 'otp');
    final auth = await _service(driver);
    await auth.signIn('me');

    auth.cancelChallenge();

    expect(driver.cancelled, [driver.sink]);
    await expectLater(auth.answer('otp', '1'), throwsStateError);
  });

  test('an update while the session is stored is kept', () async {
    final storage = FakeStorage();
    final tokens = _Tokens();
    final driver = FakeAuthDriver();
    final auth = await _service(driver, storage: storage, tokens: tokens);
    final gate = tokens.gate = Completer<void>();
    final login = auth.login('me');
    await _settle();

    await driver.sink!.update(
      const AuthSession(principal: _bob, secret: 'rotated'),
    );
    gate.complete();
    await login;

    expect(auth.userId, '2');
    expect(tokens.value, 'rotated');
    expect(storage.getJson('velora.auth.user')?['id'], 2);
  });

  test('a session ends while another sign-in runs', () async {
    final driver = _Held();
    final auth = await _service(driver);
    final first = auth.login('ada');
    await _settle();
    driver.succeed();
    await first;
    final adaSink = driver.sink!;
    final second = expectLater(auth.login('bob'), throwsStateError);
    await _settle();

    adaSink.end(AuthEnd.rejected);
    await _settle();

    expect(auth.currentUser.value, isNull);
    expect(await auth.token(), isNull);
    expect(auth.endReason, AuthEnd.rejected);
    driver.held.completeError(StateError('wrong password'));
    await second;
    expect(auth.state.value, SessionState.guest);
  });

  test('a rejected token ends the session while a sign-in runs', () async {
    final driver = _Held(http: const HttpAuth());
    final auth = await _service(driver);
    final first = auth.login('ada');
    await _settle();
    driver.succeed();
    await first;
    final second = auth.login('bob');
    await _settle();

    expect(await auth.api.onUnauthorized!('fake-secret'), isTrue);
    await _settle();
    expect(auth.currentUser.value, isNull);

    driver.principal = _bob;
    driver.succeed();
    await second;
    expect(auth.userId, '2');
    expect(auth.sessionExpired, isFalse);
  });

  test('a sign-in that cannot be stored is undone', () async {
    final storage = _Storage()..broken = true;
    final tokens = _Tokens();
    final driver = _Held();
    final auth = await _service(driver, storage: storage, tokens: tokens);
    final login = expectLater(auth.login('me'), throwsStateError);
    await _settle();
    driver.succeed();
    await login;

    expect(auth.check, isFalse);
    expect(tokens.value, isNull);
    expect(driver.signOuts, [true]);
  });

  test('a failed switch of users keeps the last session', () async {
    final storage = _Storage();
    final tokens = _Tokens();
    final driver = FakeAuthDriver();
    final auth = await _service(driver, storage: storage, tokens: tokens);
    await auth.login('ada');
    driver
      ..principal = _bob
      ..secret = 'bob-secret';
    storage.broken = true;
    storage.failures = 1;

    await expectLater(auth.login('bob'), throwsStateError);

    expect(auth.userId, '1');
    expect(tokens.value, 'fake-secret');
    expect(storage.getJson('velora.auth.user')?['id'], 1);
    expect(driver.signOuts, [true]);
    expect(driver.resumes, 1);
  });

  test('a logout while the session is stored ends that session', () async {
    final tokens = _Tokens();
    final driver = FakeAuthDriver();
    final auth = await _service(driver, tokens: tokens);
    final gate = tokens.gate = Completer<void>();
    final login = expectLater(
      auth.login('me'),
      throwsA(isA<AuthCancelledException>()),
    );
    await _settle();

    final logout = auth.logout();
    gate.complete();
    await logout;
    await login;

    expect(auth.check, isFalse);
    expect(tokens.value, isNull);
    expect(driver.signOuts, [true]);
  });

  test('a driver without HTTP gets an auth exception for an end', () async {
    final auth = await _service(_EndsAtOnce());

    await expectLater(
      auth.login('me'),
      throwsA(
        isA<AuthSessionEndedException>().having(
          (e) => e.reason,
          'reason',
          AuthEnd.rejected,
        ),
      ),
    );
  });

  test('an abandoned service ignores its driver', () async {
    final storage = FakeStorage();
    final driver = _Held(http: const HttpAuth());
    final auth = await _service(driver, storage: storage);
    final first = auth.login('me');
    await _settle();
    driver.succeed();
    await first;
    final sink = driver.sink!;
    final second = expectLater(
      auth.login('again'),
      throwsA(isA<AuthCancelledException>()),
    );
    await _settle();

    auth.abandon();
    sink.end(AuthEnd.rejected);
    sink.link(AuthLink.degraded);
    driver.succeed();
    await second;
    await _settle();

    expect(auth.api.onUnauthorized, isNull);
    expect(auth.link.value, isNull);
    expect(storage.getJson('velora.auth.user'), isNotNull);
    expect(await auth.token(), 'fake-secret');
  });

  test('the token API revokes an unused token with that token', () async {
    final sent = <(String, Object?)>[];
    final api = ApiHttpClient(
      baseUrl: 'https://example.test',
      readToken: () async => 'current',
    )..dio.httpClientAdapter = _Server(sent);

    await TokenApiAuthDriver(api: api).signOut(
      const AuthSession(principal: _ada, secret: 'unused'),
      revoke: true,
    );

    expect(sent, [('/auth/logout', 'Bearer unused')]);
  });
}

/// Signs in when the test says so.
base class _Held extends FakeAuthDriver {
  _Held({super.http});

  late Completer<void> held;
  final signedOut = <AuthSession>[];

  void succeed() => held.complete();

  @override
  Future<AuthResult> signIn(Object credentials, AuthSink sink) async {
    this.sink = sink;
    await (held = Completer<void>()).future;
    return AuthSuccess(AuthSession(principal: principal, secret: secret));
  }

  @override
  Future<void> signOut(AuthSession session, {required bool revoke}) {
    signedOut.add(session);
    return super.signOut(session, revoke: revoke);
  }
}

base class _EndsAtOnce extends FakeAuthDriver {
  @override
  Future<AuthResult> signIn(Object credentials, AuthSink sink) {
    sink.end(AuthEnd.rejected);
    return super.signIn(credentials, sink);
  }
}

class _Tokens implements TokenStore {
  String? value;
  Completer<void>? gate;

  @override
  Future<String?> getToken() async => value;

  @override
  Future<void> setToken(String token) async {
    final wait = gate;
    gate = null;
    if (wait != null) await wait.future;
    value = token;
  }

  @override
  Future<void> clearToken() async => value = null;
}

class _Storage extends FakeStorage {
  bool broken = false;

  /// How many writes fail while [broken]; all of them when `null`.
  int? failures;

  @override
  Future<void> setJson(String key, Object? value) async {
    if (broken && failures != 0) {
      if (failures != null) failures = failures! - 1;
      throw StateError('disk full');
    }
    await super.setJson(key, value);
  }
}

class _Server implements HttpClientAdapter {
  _Server(this.sent);

  final List<(String, Object?)> sent;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    sent.add((options.path, options.headers['Authorization']));
    return ResponseBody.fromString('{}', 200);
  }

  @override
  void close({bool force = false}) {}
}
