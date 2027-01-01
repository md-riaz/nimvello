import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:nimvello_auth/nimvello_auth.dart';
import 'package:nimvello_auth/testing.dart';
import 'package:nimvello_http/nimvello_http.dart';
import 'package:nimvello_storage/testing.dart';

import 'support/logout_handlers.dart';
import 'support/session_stores.dart';

void main() {
  late FakeStorage storage;
  late MemorySecrets secrets;

  setUp(() {
    storage = FakeStorage();
    secrets = MemorySecrets();
  });

  /// An app, or a background isolate of it, over the same stores.
  Future<(AuthService, FakeAuthDriver)> boot({
    bool Function()? canEndSession,
  }) async {
    final driver = FakeAuthDriver(http: const HttpAuth());
    final auth = await AuthService(
      api: ApiHttpClient(baseUrl: ''),
      storage: storage,
      secretStore: secrets,
      config: const AuthConfig(),
      driver: driver,
      canEndSession: canEndSession ?? () => true,
    ).init();
    auth.start();
    return (auth, driver);
  }

  AuthSession refreshed(String secret) => AuthSession(
    principal: const AuthUser(id: 1, name: 'Ada'),
    secret: secret,
  );

  Future<void> settle() => Future<void>.delayed(Duration.zero);

  test('the token is read from memory, not for each request', () async {
    final (auth, _) = await boot();
    await auth.login('me');
    secrets.locked = true;

    expect(await auth.requestSession()!.credential(), 'fake-secret');
    expect(await auth.token(), 'fake-secret');
  });

  test('a refreshed token is the one of the session from then on', () async {
    final (auth, driver) = await boot();
    await auth.login('me');
    final session = auth.requestSession()!;

    await driver.sink!.update(refreshed('fresh'));

    expect(await session.credential(), 'fresh');
    // The answer to a request that was sent before.
    expect(await session.reject('fake-secret'), isFalse);
    expect(auth.check, isTrue);
  });

  test('another user is taken over together with their token', () async {
    final (auth, driver) = await boot();
    await auth.login('me');
    final held = secrets.gate = Completer<void>();

    final update = driver.sink!.update(
      const AuthSession(
        principal: AuthUser(id: 2, name: 'Grace'),
        secret: 'theirs',
      ),
    );
    await settle();

    // Their token isn't stored yet, so the session is still the first user's.
    expect(auth.userId, '1');
    expect(await auth.requestSession()!.credential(), 'fake-secret');

    held.complete();
    await update;
    expect(auth.userId, '2');
    expect(await auth.requestSession()!.credential(), 'theirs');
  });

  test(
    'a token that another isolate stored is taken over after one 401',
    () async {
      final (app, _) = await boot();
      await app.login('me');
      final (_, background) = await boot();
      await background.sink!.update(refreshed('fresh'));
      final session = app.requestSession()!;
      expect(await session.credential(), 'fake-secret');

      expect(await session.reject('fake-secret'), isFalse);

      expect(app.check, isTrue);
      expect(await session.credential(), 'fresh');
      // The server refuses the new one too.
      expect(await session.reject('fresh'), isTrue);
      await settle();
      expect(app.check, isFalse);
      expect(app.sessionExpired, isTrue);
      expect(secrets.values, isEmpty);
    },
  );

  test('a 401 after another isolate logged out ends the session', () async {
    final (app, _) = await boot();
    await app.login('me');
    final (background, _) = await boot();
    await background.logout();

    expect(await app.requestSession()!.reject('fake-secret'), isTrue);
    await settle();
    expect(app.check, isFalse);
  });

  test('a 401 keeps the session while the store cannot be read', () async {
    final (auth, _) = await boot();
    await auth.login('me');
    final session = auth.requestSession()!;
    secrets.locked = true;

    expect(await session.reject('fake-secret'), isFalse);
    expect(auth.check, isTrue);
    expect(auth.secureStorageError.value, isNotNull);

    secrets.locked = false;
    expect(await session.reject('fake-secret'), isTrue);
  });

  test('a 401 inside a commit does not wait for the commit', () async {
    final (app, _) = await boot();
    await app.login('me');
    final (_, background) = await boot();
    await background.sink!.update(refreshed('fresh'));
    final session = app.requestSession()!;
    final handle = (app.session as SignedIn).handle;

    bool? ended;
    await handle.commit(
      () async => ended = await session.reject('fake-secret'),
    );

    expect(ended, isFalse);
    // Taken over once nothing else changes the session.
    expect(await session.reject('fake-secret'), isFalse);
    expect(await session.credential(), 'fresh');
  });

  test('a rejected token ends nothing before the app is ready', () async {
    var ready = false;
    final (auth, _) = await boot(canEndSession: () => ready);
    await auth.login('me');
    final session = auth.requestSession()!;

    expect(await session.reject('fake-secret'), isFalse);
    expect(auth.check, isTrue);

    ready = true;
    expect(await session.reject('fake-secret'), isTrue);
  });

  test('a logout can still send with the token until it is cleared', () async {
    final (auth, _) = await boot();
    await auth.login('me');
    final session = auth.requestSession()!;
    String? during;
    auth.attachLogoutCoordinator(
      _Hooked(() async => during = await session.credential()),
    );

    await auth.logout();

    expect(during, 'fake-secret');
    expect(session.hasEnded, isTrue);
    expect(await session.credential(), isNull);
  });

  test('a session keeps its requests from the next one', () async {
    final (auth, _) = await boot();
    await auth.login('me');
    final first = auth.requestSession()!;
    await auth.logout();
    await auth.login('me');

    expect(first.hasEnded, isTrue);
    expect(await first.credential(), isNull);
    expect(auth.requestSession(), isNot(same(first)));
  });
}

class _Hooked extends TestLogoutHandler {
  _Hooked(this.beforeClear);

  final Future<void> Function() beforeClear;

  @override
  Future<CleanupResult> run({
    required Future<void> Function() remoteLogout,
    required Future<void> Function() clearSession,
    required List<String> pending,
    required void Function(String hook) onRecovered,
  }) async {
    await beforeClear();
    await clearSession();
    return const Clean();
  }
}
