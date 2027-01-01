import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:nimvello_auth/nimvello_auth.dart';
import 'package:nimvello_auth/testing.dart';
import 'package:nimvello_http/nimvello_http.dart';
import 'package:nimvello_storage/testing.dart';

import 'support/logout_handlers.dart';

Future<AuthService> _service([
  AuthDriver? driver,
  FakeStorage? storage,
]) async => AuthService(
  api: ApiHttpClient(baseUrl: ''),
  storage: storage ?? FakeStorage(),
  config: const AuthConfig(),
  driver: driver ?? FakeAuthDriver(),
).init();

Future<void> _settle() async {
  for (var i = 0; i < 5; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

SessionHandle _handle(AuthService auth) => (auth.session as SignedIn).handle;

void main() {
  test('a sign-in over a live session is refused', () async {
    final driver = FakeAuthDriver();
    final auth = await _service(driver);
    await auth.login('ada');
    final handle = _handle(auth);
    driver.principal = const AuthUser(id: 2, name: 'Bob');

    await expectLater(
      auth.login('bob'),
      throwsA(isA<AlreadySignedInException>()),
    );

    expect(driver.credentials, ['ada']);
    expect(driver.signOuts, isEmpty);
    expect(handle.isOpen, isTrue);
    expect(auth.userId, '1');
    expect(auth.state.value, SessionState.authenticated);
  });

  test('a session goes from signed out to signed in and ends', () async {
    final driver = FakeAuthDriver();
    final auth = await _service(driver);
    expect(auth.session, isA<SignedOut>());
    await auth.login('ada');
    final first = _handle(auth);
    final seen = <Session>[];
    auth.attachLogoutCoordinator(_Handler(() async => seen.add(auth.session)));

    driver.sink!.end(AuthEnd.rejected);
    await _settle();

    expect(seen.single, isA<Ending>());
    expect((auth.session as SignedOut).reason, AuthEnd.rejected);
    expect(first.isOpen, isFalse);
    await auth.login('ada');
    expect(_handle(auth).id, isNot(first.id));
    expect(_handle(auth).userId, '1');
  });

  test('the attempt says whether a challenge waits', () async {
    final driver = FakeAuthDriver(challenge: 'otp');
    final auth = await _service(driver);
    expect(auth.attempt, isA<NoAttempt>());

    final signIn = auth.signIn('ada');
    await signIn;
    expect((auth.attempt as Challenged).challenge, 'otp');

    final answer = auth.answer('otp', '1');
    expect(auth.attempt, isA<Attempting>());
    await expectLater(auth.answer('otp', '1'), throwsStateError);
    await answer;
    expect(auth.attempt, isA<NoAttempt>());
  });

  test(
    'a logout from a logout hook is answered while the run goes on',
    () async {
      final auth = await _service();
      Future<CleanupResult>? inner;
      auth.attachLogoutCoordinator(
        _Handler(() async {
          inner = auth.logout();
        }),
      );
      await auth.login('ada');

      final outer = auth.logout();
      await outer;

      expect(inner, isNot(same(outer)));
      expect(await inner, isA<Pending>());
      expect(auth.session, isA<SignedOut>());
    },
  );

  test('a logout waits for a commit and closes the session', () async {
    final auth = await _service();
    await auth.login('ada');
    final handle = _handle(auth);
    final write = Completer<void>();
    final log = <String>[];
    auth.attachLogoutCoordinator(_Handler(() async => log.add('logout')));
    final committed = handle.commit(() async {
      await write.future;
      log.add('written');
    });

    final logout = auth.logout();
    expect(handle.isOpen, isFalse);
    expect(await handle.commit(() async => log.add('late')), isFalse);
    write.complete();
    await logout;

    expect(await committed, isTrue);
    expect(log, ['written', 'logout']);
    expect(await handle.commit(() async => log.add('later')), isFalse);
  });

  test('a commit of an ended session does not run in the next one', () async {
    final auth = await _service();
    await auth.login('ada');
    final old = _handle(auth);
    await auth.logout();
    await auth.login('ada');
    var ran = false;

    expect(await old.commit(() async => ran = true), isFalse);
    expect(ran, isFalse);
  });

  test('a sign-in while a session is stored is refused after it', () async {
    final storage = _SlowStorage();
    final driver = FakeAuthDriver();
    final auth = await _service(driver, storage);
    final gate = storage.hold = Completer<void>();
    final first = auth.login('ada');
    await _settle();

    final second = expectLater(
      auth.login('bob'),
      throwsA(isA<AlreadySignedInException>()),
    );
    expect(auth.isSigningIn, isTrue);
    gate.complete();
    await first;
    await second;

    expect(driver.credentials, ['ada']);
    expect(driver.cancelled, isEmpty);
    expect(auth.check, isTrue);
  });
}

/// Ends the session, after [before].
class _Handler extends TestLogoutHandler {
  _Handler(this.before);

  final Future<void> Function() before;

  @override
  Future<CleanupResult> run({
    required Future<void> Function() remoteLogout,
    required Future<void> Function() clearSession,
    required List<String> pending,
    required void Function(String hook) onRecovered,
  }) async {
    await before();
    return super.run(
      remoteLogout: remoteLogout,
      clearSession: clearSession,
      pending: pending,
      onRecovered: onRecovered,
    );
  }
}

class _SlowStorage extends FakeStorage {
  Completer<void>? hold;

  @override
  Future<void> set(String key, Object value) async {
    final held = hold;
    hold = null;
    await held?.future;
    await super.set(key, value);
  }
}
