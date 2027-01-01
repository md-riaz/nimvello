import 'package:flutter_test/flutter_test.dart';
import 'package:nimvello_auth/nimvello_auth.dart';
import 'package:nimvello_auth/testing.dart';
import 'package:nimvello_http/nimvello_http.dart';
import 'package:nimvello_storage/nimvello_storage.dart';
import 'package:nimvello_storage/testing.dart';

import 'support/session_stores.dart';
import 'support/sip_auth_driver.dart';

const _credentials = SipCredentials('sip:ada@pbx.test', 'secret');

Future<AuthService> _service(AuthDriver driver, [FakeStorage? storage]) async =>
    AuthService(
      api: ApiHttpClient(baseUrl: ''),
      storage: storage ?? FakeStorage(),
      config: const AuthConfig(),
      driver: driver,
    ).init();

/// Lets the fake stack and the logout finish.
Future<void> _settle() async {
  for (var i = 0; i < 5; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  test('a driver without HTTP signs in and leaves requests alone', () async {
    final stack = FakeSipStack();
    final auth = await _service(SipAuthDriver(stack));
    final states = <AuthStatus>[];
    final subscription = auth.statusStream.listen(states.add);

    final user = await auth.login(_credentials);

    expect((user as SipAccount).address, 'sip:ada@pbx.test');
    expect(auth.userId, 'sip:ada@pbx.test');
    expect(auth.api.onUnauthorized, isNull);
    expect(
      auth.status.value,
      const AuthStatus(SessionState.authenticated, AuthLink.connected),
    );
    expect(
      states,
      contains(
        const AuthStatus(SessionState.authenticating, AuthLink.connecting),
      ),
    );
    await subscription.cancel();
  });

  test('a refused sign-in leaves a guest and stores nothing', () async {
    final storage = FakeStorage();
    final auth = await _service(SipAuthDriver(FakeSipStack()), storage);

    await expectLater(
      auth.login(const SipCredentials('sip:ada@pbx.test', 'wrong')),
      throwsStateError,
    );

    expect(auth.status.value, const AuthStatus(SessionState.guest));
    expect(await auth.token(), isNull);
    expect(storedRecord(storage), isNull);
  });

  test('a restored session reconnects only when started', () async {
    final storage = FakeStorage();
    final stack = FakeSipStack();
    await (await _service(SipAuthDriver(stack), storage)).login(_credentials);
    stack.log.clear();
    stack.reachable = false;

    final auth = await _service(SipAuthDriver(stack), storage);
    expect(auth.check, isTrue);
    expect(auth.link.value, isNull);
    expect(stack.log, isEmpty);

    auth.start();
    auth.start();
    await _settle();

    expect(stack.log, ['REGISTER sip:ada@pbx.test']);
    expect(auth.link.value, AuthLink.degraded);
    expect(auth.check, isTrue);

    stack.report(SipState.registered);
    expect(auth.link.value, AuthLink.connected);
  });

  test('a rejected registration signs out without revoking', () async {
    final stack = FakeSipStack();
    final auth = await _service(SipAuthDriver(stack));
    await auth.login(_credentials);

    stack.report(SipState.forbidden);
    await _settle();

    expect(auth.status.value, const AuthStatus(SessionState.guest));
    expect(auth.endReason, AuthEnd.rejected);
    expect(auth.sessionExpired, isTrue);
    expect(await auth.token(), isNull);
    expect(stack.log, isNot(contains('UNREGISTER')));
  });

  test('a logout revokes the registration', () async {
    final stack = FakeSipStack();
    final auth = await _service(SipAuthDriver(stack));
    await auth.login(_credentials);

    await auth.logout();

    expect(stack.log.last, 'UNREGISTER');
    expect(auth.sessionExpired, isFalse);
    expect(auth.link.value, isNull);
  });

  test('a driver that fails to resume only degrades the link', () async {
    final storage = FakeStorage();
    await (await _service(FakeAuthDriver(), storage)).login('me');

    final auth = await _service(_FailingResume(), storage);
    auth.start();
    await _settle();

    expect(auth.check, isTrue);
    expect(auth.link.value, AuthLink.degraded);
  });

  test('the sink of an earlier session is ignored', () async {
    final driver = FakeAuthDriver();
    final auth = await _service(driver);
    await auth.login('first');
    final stale = driver.sink!;
    await auth.logout();
    driver.principal = const AuthUser(id: 2, name: 'Second');
    await auth.login('second');

    stale.link(AuthLink.degraded);
    await stale.update(
      const AuthSession(
        principal: AuthUser(id: 1, name: 'First'),
        secret: 'old',
      ),
    );
    stale.end(AuthEnd.expired);
    await _settle();

    expect(auth.check, isTrue);
    expect(auth.link.value, isNull);
    expect(auth.userId, '2');
    expect(await auth.token(), 'fake-secret');
  });

  test('an updated session is saved and restored', () async {
    final storage = FakeStorage();
    final driver = FakeAuthDriver();
    final auth = await _service(driver, storage);
    await auth.login('me');
    final expiresAt = DateTime.utc(2030);

    await driver.sink!.update(
      AuthSession(
        principal: const AuthUser(id: 1, name: 'Renamed'),
        secret: 'rotated',
        expiresAt: expiresAt,
      ),
    );

    expect(auth.user?.name, 'Renamed');
    final restored = _Recording();
    await _service(restored, storage);
    expect(restored.saved?.secret, 'rotated');
    expect(restored.saved?.expiresAt, expiresAt);
  });

  test('an updated user that cannot be stored is still reported', () async {
    final storage = _UnwritableUser();
    final driver = FakeAuthDriver();
    final refreshed = <Object>[];
    final auth = await AuthService(
      api: ApiHttpClient(baseUrl: ''),
      storage: storage,
      config: const AuthConfig(),
      driver: driver,
      onUserRefreshed: refreshed.add,
    ).init();
    await auth.login('me');
    storage.refuse = true;
    const renamed = AuthUser(id: 1, name: 'Renamed');
    final expiresAt = DateTime.utc(2030);

    await driver.sink!.update(
      AuthSession(principal: renamed, secret: 'new', expiresAt: expiresAt),
    );

    expect(refreshed, [renamed]);
    // The secret of the update is the one that stays.
    expect(await auth.token(), 'new');
  });

  test('a session without a secret is restored', () async {
    final storage = FakeStorage();
    await (await _service(FakeAuthDriver(secret: null), storage)).login('me');

    final auth = await _service(FakeAuthDriver(), storage);

    expect(auth.check, isTrue);
    expect(await auth.token(), isNull);
  });

  test('a challenge is answered to sign in', () async {
    final driver = FakeAuthDriver(challenge: 'otp');
    final auth = await _service(driver);

    await expectLater(auth.login('me'), throwsA(isA<AuthChallengeException>()));
    final result = await auth.signIn('me');
    expect(result, isA<AuthChallenged>());
    expect(auth.state.value, SessionState.guest);
    final sink = driver.sink;

    driver.error = StateError('wrong code');
    await expectLater(auth.answer('otp', '1'), throwsStateError);
    driver.error = null;
    await auth.answer('otp', '2');

    expect(auth.check, isTrue);
    expect(driver.sink, same(sink));
  });

  test('a session that ends during the sign-in fails it', () async {
    final auth = await _service(_EndsAtOnce());

    await expectLater(
      auth.login('me'),
      throwsA(isA<AuthSessionEndedException>()),
    );
    await _settle();

    expect(auth.check, isFalse);
    expect(await auth.token(), isNull);
  });
}

base class _FailingResume extends FakeAuthDriver {
  @override
  Future<void> resume(AuthSession session, AuthSink sink) =>
      throw StateError('no stack');
}

base class _Recording extends FakeAuthDriver {
  AuthSession? saved;

  @override
  Future<AuthSession?> restore(AuthSession saved) async => this.saved = saved;
}

base class _EndsAtOnce extends FakeAuthDriver {
  @override
  Future<AuthResult> signIn(Object credentials, AuthSink sink) {
    sink.end(AuthEnd.rejected);
    return super.signIn(credentials, sink);
  }
}

/// While [refuse] is set, the session record can't be written.
class _UnwritableUser extends FakeStorage {
  bool refuse = false;

  @override
  Future<void> set(String key, Object value) async {
    if (refuse) throw StorageException(key, 'refused');
    await super.set(key, value);
  }
}
