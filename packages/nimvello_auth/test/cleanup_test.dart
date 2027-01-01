import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:nimvello_auth/nimvello_auth.dart';
import 'package:nimvello_auth/testing.dart';
import 'package:nimvello_core/nimvello_core.dart';
import 'package:nimvello_http/nimvello_http.dart';
import 'package:nimvello_storage/nimvello_storage.dart';
import 'package:nimvello_storage/testing.dart';

import 'support/logout_handlers.dart';
import 'support/session_stores.dart';

const _ada = AuthUser(id: 1, name: 'Ada');
const _bob = AuthUser(id: 2, name: 'Bob');

/// The stores and the app's cache, which outlive a process.
class _Device {
  final storage = FakeStorage();
  final secrets = MemorySecrets();
  final records = _Records();
  final driver = _Driver();

  /// Whose data the hook has not cleared yet.
  final cache = <String>[];

  /// What the next calls of the hook do before they clear the cache.
  Future<void> Function()? hook;
  Duration hookTimeout = const Duration(seconds: 1);

  Future<AuthService> boot({bool withHook = true}) async {
    final lifecycle = LifecycleRegistry()
      ..hookTimeout = hookTimeout
      ..onHookError = (_, _) {};
    if (withHook) {
      lifecycle.register(
        LogoutHook(
          id: 'cache',
          onBeforeLogout: () async {
            await hook?.call();
            cache.clear();
          },
        ),
      );
    }
    final auth = await AuthService(
      api: ApiHttpClient(baseUrl: ''),
      storage: storage,
      secretStore: secrets,
      recordStore: records,
      config: const AuthConfig(),
      driver: driver,
    ).init();
    auth.attachLogoutCoordinator(HookLogoutHandler(lifecycle));
    auth.start();
    await pumpEventQueue();
    return auth;
  }

  Future<void> signIn(AuthService auth, AuthUser user) async {
    driver
      ..principal = user
      ..secret = '${user.name}-1';
    await auth.login(user.name);
    cache.add(user.name);
  }

  void breakHook() => hook = () async => throw StateError('busy');
}

class _Records implements SessionRecordStore {
  String? stored;

  /// How many writes still happen. The next one never completes, as when the
  /// process dies there.
  int? writesLeft;

  Map<String, dynamic> get record =>
      jsonDecode(stored!) as Map<String, dynamic>;

  @override
  Future<String?> read() async => stored;

  @override
  Future<void> write(String record) {
    if (writesLeft case final left?) {
      if (left == 0) return Completer<void>().future;
      writesLeft = left - 1;
    }
    stored = record;
    return Future.value();
  }
}

base class _Driver extends FakeAuthDriver {
  @override
  Authenticatable parsePrincipal(Map<String, dynamic> json) =>
      AuthUser.fromJson(json);
}

/// Ada has signed out, and the hook failed to clear her data.
Future<(_Device, AuthService)> _pending() async {
  final device = _Device();
  final auth = await device.boot();
  await device.signIn(auth, _ada);
  device.breakHook();
  await auth.logout();
  return (device, auth);
}

void main() {
  test('a logout with a failing hook signs out and records it', () async {
    final device = _Device();
    final auth = await device.boot();
    await device.signIn(auth, _ada);
    device.breakHook();

    final result = await auth.logout();

    expect((result as Pending).hooks, ['cache']);
    expect(auth.check, isFalse);
    expect(device.secrets.values, isEmpty);
    expect(device.records.record['pendingCleanup'], ['cache']);
    expect(auth.storedData?.userId, '1');
  });

  test('a logout whose hooks return is clean', () async {
    final device = _Device();
    final auth = await device.boot();
    await device.signIn(auth, _ada);

    expect(await auth.logout(), isA<Clean>());
    expect(auth.storedData, isNull);
  });

  test('the same user signs in again and it stays recorded', () async {
    final (device, auth) = await _pending();

    await device.signIn(auth, _ada);

    expect(auth.check, isTrue);
    expect(device.records.record['pendingCleanup'], ['cache']);
  });

  test('somebody else is refused until the cleanup finishes', () async {
    final (device, auth) = await _pending();
    device.driver.signOuts.clear();

    await expectLater(
      device.signIn(auth, _bob),
      throwsA(
        isA<CleanupPendingException>().having((e) => e.hooks, 'hooks', [
          'cache',
        ]),
      ),
    );

    expect(auth.session, isA<SignedOut>());
    expect(auth.attempt, isA<NoAttempt>());
    expect(device.driver.signOuts, hasLength(1));
    expect(device.secrets.values, isEmpty);
    expect(auth.storedData?.userId, '1');
    expect(device.cache, ['Ada']);

    device.hook = null;
    await device.signIn(auth, _bob);

    expect(auth.userId, '2');
    expect(device.cache, ['Bob']);
    expect(device.records.record['pendingCleanup'], isEmpty);
  });

  test('a logout while signed out retries', () async {
    final (device, auth) = await _pending();
    device.hook = null;

    expect(await auth.logout(), isA<Clean>());

    expect(auth.storedData, isNull);
    expect(device.cache, isEmpty);
  });

  test('a hook that is gone after a restart stays pending', () async {
    final (device, _) = await _pending();

    final auth = await device.boot(withHook: false);

    await expectLater(
      device.signIn(auth, _bob),
      throwsA(isA<CleanupPendingException>()),
    );
    expect(device.records.record['pendingCleanup'], ['cache']);
  });

  test('a hook that succeeds late is not pending anymore', () async {
    final device = _Device()..hookTimeout = const Duration(milliseconds: 1);
    final auth = await device.boot();
    await device.signIn(auth, _ada);
    final held = Completer<void>();
    device.hook = () => held.future;

    expect(await auth.logout(), isA<Pending>());
    expect(auth.storedData?.userId, '1');
    held.complete();
    await pumpEventQueue();

    expect(auth.storedData, isNull);
    expect(device.records.record['pendingCleanup'], isEmpty);
  });

  test('an interrupted logout records what its retry left', () async {
    final device = _Device()..hookTimeout = const Duration(hours: 1);
    final auth = await device.boot();
    await device.signIn(auth, _ada);
    device.hook = () => Completer<void>().future;
    unawaited(auth.logout());
    await pumpEventQueue();
    expect(device.records.record['phase'], 'ending');
    device.breakHook();

    final next = await device.boot();

    expect(next.check, isFalse);
    expect(device.records.record['phase'], 'none');
    expect(device.records.record['pendingCleanup'], ['cache']);
    expect(device.secrets.values, isEmpty);
  });

  test('a locked keyring does not make a finished cleanup pending', () async {
    final device = _Device();
    final auth = await device.boot();
    await device.signIn(auth, _ada);
    device.secrets.locked = true;

    await expectLater(auth.logout(), throwsA(isA<SecureStorageException>()));

    expect(auth.storedData, isNull);
  });

  test('a process that dies while it refuses somebody keeps it', () async {
    for (var stop = 0; stop < 3; stop++) {
      final (device, auth) = await _pending();
      device.records.writesLeft = stop;
      unawaited(device.signIn(auth, _bob).then((_) {}, onError: (_) {}));
      await pumpEventQueue();
      device.records.writesLeft = null;

      final next = await device.boot();

      expect(next.check, isFalse, reason: 'died at write $stop');
      expect(next.storedData?.userId, '1');
      expect(device.records.record['pendingCleanup'], ['cache']);
    }
  });
}
