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
import 'support/session_stores.dart' show MemorySecrets;

const _ada = AuthUser(id: 1, name: 'Ada');
const _bob = AuthUser(id: 2, name: 'Bob');

/// The stores that the app and its background isolates share.
class _Device {
  final storage = FakeStorage();
  final secrets = MemorySecrets();
  final records = _Records();

  /// What the logout hook saw of `sessionExpired`, per run.
  final expired = <bool>[];
  Future<void> Function(AuthService auth)? hook;

  /// The logout handler of the latest boot.
  late HookLogoutHandler handler;

  Future<(AuthService, _Driver)> boot() async {
    final driver = _Driver();
    final lifecycle = LifecycleRegistry()..onHookError = (_, _) {};
    final auth = await AuthService(
      api: ApiHttpClient(baseUrl: ''),
      storage: storage,
      secretStore: secrets,
      recordStore: records,
      config: const AuthConfig(),
      driver: driver,
    ).init();
    lifecycle.register(
      LogoutHook(
        id: 'cache',
        onBeforeLogout: () async {
          expired.add(auth.sessionExpired);
          await hook?.call(auth);
        },
      ),
    );
    auth.attachLogoutCoordinator(handler = HookLogoutHandler(lifecycle));
    auth.start();
    await pumpEventQueue();
    return (auth, driver);
  }
}

class _Records implements SessionRecordStore {
  String? stored;
  int unreadableReads = 0;

  @override
  Future<String?> read() async {
    if (unreadableReads > 0) {
      unreadableReads--;
      throw const StorageException('record', 'unreadable');
    }
    return stored;
  }

  @override
  Future<void> write(String record) async => stored = record;
}

base class _Driver extends FakeAuthDriver {
  _Driver() : super(http: const HttpAuth());

  /// The secret of each [signOut].
  final revoked = <String?>[];

  @override
  Future<void> signOut(AuthSession session, {required bool revoke}) {
    revoked.add(session.secret);
    return super.signOut(session, revoke: revoke);
  }

  @override
  Authenticatable parsePrincipal(Map<String, dynamic> json) =>
      AuthUser.fromJson(json);
}

String? _key(_Device device) {
  final json = jsonDecode(device.records.stored!) as Map<String, dynamic>;
  return json['secretKey'] as String?;
}

Future<void> _signIn(
  (AuthService, _Driver) app,
  AuthUser user,
  String secret,
) async {
  app.$2
    ..principal = user
    ..secret = secret;
  await app.$1.login(user.name);
}

AuthSession _session(String secret, [AuthUser user = _ada]) =>
    AuthSession(principal: user, secret: secret);

void main() {
  late _Device device;
  setUp(() => device = _Device());

  test('an update of a replaced session changes nothing stored', () async {
    final app = await device.boot();
    await _signIn(app, _ada, 'a-1');
    final background = await device.boot();
    await app.$1.logout();
    await _signIn(app, _bob, 'b-1');
    final stored = device.records.stored;

    await background.$2.sink!.update(_session('a-fresh'));

    expect(device.records.stored, stored);
    expect(device.secrets.values.values, ['b-1']);
    final (next, _) = await device.boot();
    expect(next.userId, '2');
  });

  test('a logout revokes the token another isolate stored', () async {
    final app = await device.boot();
    await _signIn(app, _ada, 'a-1');
    final background = await device.boot();
    await background.$2.sink!.update(_session('a-2'));

    await app.$1.logout();

    expect(app.$2.revoked, ['a-2']);
    expect(device.secrets.values, isEmpty);
  });

  test('an update after a logout does not revive the session', () async {
    final app = await device.boot();
    await _signIn(app, _ada, 'a-1');
    final background = await device.boot();
    await app.$1.logout();

    await background.$2.sink!.update(_session('bg-token'));

    expect(device.secrets.values, isEmpty);
    final (next, _) = await device.boot();
    expect(next.check, isFalse);
  });

  test('ending a replaced session leaves the new one stored', () async {
    final app = await device.boot();
    await _signIn(app, _ada, 'a-1');
    final background = await device.boot();
    await app.$1.logout();
    await _signIn(app, _bob, 'b-1');
    final stored = device.records.stored;
    device.expired.clear();

    await background.$1.logout();

    expect(background.$1.check, isFalse);
    expect(device.expired, isEmpty, reason: "the hooks clear Bob's data");
    expect(device.records.stored, stored);
    expect(device.secrets.values.values, ['b-1']);
  });

  test('a replaced session is left when its token is refused', () async {
    final app = await device.boot();
    final handler = device.handler;
    await _signIn(app, _ada, 'a-1');
    final background = await device.boot();
    await background.$1.logout();
    await _signIn(background, _bob, 'b-1');
    final stored = device.records.stored;
    device.expired.clear();

    expect(await app.$1.requestSession()!.reject('a-1'), isTrue);
    await pumpEventQueue();

    expect(handler.left, 1, reason: 'the app leaves the pages of Ada');
    expect(app.$1.session, isA<SignedOut>());
    expect(app.$1.endReason, AuthEnd.expired);
    expect(app.$1.currentUser.value, isNull);
    expect(device.expired, isEmpty, reason: "the hooks clear Bob's data");
    expect(device.records.stored, stored);
    expect(device.secrets.values.values, ['b-1']);
  });

  test('a logout of a replaced session leaves its pages', () async {
    final app = await device.boot();
    final handler = device.handler;
    await _signIn(app, _ada, 'a-1');
    final background = await device.boot();
    await background.$1.logout();
    await _signIn(background, _bob, 'b-1');

    expect(await app.$1.logout(), isA<Clean>());

    expect(handler.left, 1);
    expect(app.$1.session, isA<SignedOut>());
  });

  test('a logout records its cleanup after another instance rewrote the '
      'record', () async {
    final app = await device.boot();
    await _signIn(app, _ada, 'a-1');
    // It starts while the record is ending, and finishes that.
    device.hook = (_) async {
      device.hook = null;
      await device.boot();
    };

    expect(await app.$1.logout(), isA<Clean>());

    expect(app.$1.session, isA<SignedOut>());
    expect(app.$1.storedData, isNull);
    expect(device.secrets.values, isEmpty);
  });

  test('a logout leaves a session that another instance stored during a '
      'hook', () async {
    final app = await device.boot();
    await _signIn(app, _ada, 'a-1');
    String? stored;
    device.hook = (_) async {
      device.hook = null;
      await _signIn(await device.boot(), _bob, 'b-1');
      stored = device.records.stored;
    };

    expect(await app.$1.logout(), isA<Clean>());

    expect(app.$1.session, isA<SignedOut>());
    expect(device.records.stored, stored);
    expect(device.secrets.values.values, ['b-1']);
  });

  /// Ada has logged out, and the hook did not finish.
  Future<(AuthService, _Driver)> leftPending() async {
    final app = await device.boot();
    await _signIn(app, _ada, 'a-1');
    device.hook = (_) async => throw StateError('busy');
    await app.$1.logout();
    device.hook = null;
    return app;
  }

  test('a sign-in goes on after another instance rewrote the record during '
      'its cleanup', () async {
    final app = await leftPending();
    device.hook = (_) async {
      device.hook = null;
      await device.boot();
    };

    await _signIn(app, _bob, 'b-1');

    expect(app.$1.userId, '2');
    expect(device.secrets.values.values, ['b-1']);
  });

  test(
    'a sign-in does not write over a session stored during its cleanup',
    () async {
      final app = await leftPending();
      String? stored;
      device.hook = (_) async {
        device.hook = null;
        await _signIn(await device.boot(), _ada, 'a-2');
        stored = device.records.stored;
      };

      await expectLater(
        _signIn(app, _bob, 'b-1'),
        throwsA(isA<AlreadySignedInException>()),
      );

      expect(app.$1.session, isA<SignedOut>());
      expect(device.records.stored, stored);
      expect(device.secrets.values.values, ['a-2']);
    },
  );

  test('a sign-in sees what another writer stored since', () async {
    final background = await device.boot();
    final app = await device.boot();
    await _signIn(app, _ada, 'a-1');

    await expectLater(_signIn(background, _bob, 'b-1'), completes);

    expect(device.expired, [false], reason: "Ada's data is cleared first");
    expect(device.secrets.values.values, ['b-1']);
  });

  test('two writers that refresh one session use two keys', () async {
    final app = await device.boot();
    await _signIn(app, _ada, 'a-1');
    final background = await device.boot();
    await background.$2.sink!.update(_session('bg-token'));
    final first = _key(device);
    await app.$2.sink!.update(_session('app-token'));
    expect(_key(device), isNot(first));

    expect(await background.$1.requestSession()!.reject('bg-token'), isFalse);

    expect(background.$1.check, isTrue);
    expect(await background.$1.token(), 'app-token');
    expect(device.secrets.values.values, ['app-token']);
  });

  test('two updates at once never write one key twice', () async {
    final app = await device.boot();
    await _signIn(app, _ada, 'a-1');
    final background = await device.boot();
    final gate = device.secrets.gate = Completer<void>();
    final held = background.$2.sink!.update(_session('bg-token'));
    await pumpEventQueue();
    await app.$2.sink!.update(_session('app-token'));
    final appKey = _key(device)!;
    gate.complete();
    await held;

    expect(device.secrets.values[appKey], isNot('bg-token'));
  });

  test('a logout of a session that was refreshed elsewhere deletes the '
      'newer secret too', () async {
    final app = await device.boot();
    await _signIn(app, _ada, 'a-1');
    final background = await device.boot();
    await background.$2.sink!.update(_session('bg-token'));

    await app.$1.logout();

    expect(device.secrets.values, isEmpty);
  });

  test('a logout of a record that was unread at boot keeps it', () async {
    final app = await device.boot();
    await _signIn(app, _ada, 'a-1');
    device.hook = (_) async => throw StateError('busy');
    await app.$1.logout();
    device.records.unreadableReads = 1;
    final next = await device.boot();

    expect(await next.$1.logout(), isA<Pending>());

    expect(next.$1.storedData?.userId, '1');
    await expectLater(
      _signIn(next, _bob, 'b-1'),
      throwsA(isA<CleanupPendingException>()),
    );
  });

  test('a logout of a record that stays unread does not replace it', () async {
    final app = await device.boot();
    await _signIn(app, _ada, 'a-1');
    final stored = device.records.stored;
    device.records.unreadableReads = 100;
    final next = await device.boot();

    await expectLater(next.$1.logout(), throwsA(isA<StorageException>()));

    expect(next.$1.session, isA<SignedOut>());
    expect(device.records.stored, stored);
  });

  test('a 401 while the driver replaces the token ends nothing', () async {
    final app = await device.boot();
    await _signIn(app, _ada, 'a-1');
    final gate = device.secrets.gate = Completer<void>();
    final update = app.$2.sink!.update(_session('fresh'));
    await pumpEventQueue();

    expect(await app.$1.requestSession()!.reject('a-1'), isFalse);
    gate.complete();
    await update;
    await pumpEventQueue();

    expect(app.$1.check, isTrue);
    expect(await app.$1.token(), 'fresh');
  });

  test('the retry of an expired session knows that it expired', () async {
    final app = await device.boot();
    await _signIn(app, _ada, 'a-1');
    device.hook = (_) => Completer<void>().future;
    app.$2.sink!.end(AuthEnd.expired);
    await pumpEventQueue();
    device.hook = null;
    device.expired.clear();

    final next = await device.boot();

    expect(device.expired, [true]);
    expect(next.$1.sessionExpired, isTrue);
    expect(next.$1.endReason, AuthEnd.expired);
  });

  /// A hook that awaits a logout, which is answered before the hook returns.
  Future<void> Function(AuthService) logsOut(List<CleanupResult> answers) =>
      (auth) async => answers.add(await auth.logout());

  /// Much less than the time a hook gets.
  const soon = Duration(seconds: 2);

  test('a logout awaited by a hook of a logout does not wait for it', () async {
    final app = await device.boot();
    await _signIn(app, _ada, 'a-1');
    final answers = <CleanupResult>[];
    device.hook = logsOut(answers);

    expect(await app.$1.logout().timeout(soon), isA<Clean>());

    expect(answers.single, isA<Pending>());
  });

  test('a logout awaited by a hook of a sign-in cleanup does not wait for '
      'it', () async {
    final app = await leftPending();
    final answers = <CleanupResult>[];
    device.hook = logsOut(answers);

    await _signIn(app, _bob, 'b-1').timeout(soon);

    expect(app.$1.userId, '2');
    expect(answers.single, isA<Pending>());
  });

  test('a logout awaited by a hook of a boot retry does not wait for '
      'it', () async {
    final app = await device.boot();
    await _signIn(app, _ada, 'a-1');
    // The process dies during the hook.
    device.hook = (_) => Completer<void>().future;
    unawaited(app.$1.logout());
    await pumpEventQueue();
    final answers = <CleanupResult>[];
    device.hook = logsOut(answers);

    final (next, _) = await device.boot();

    expect(answers.single, isA<Pending>());
    expect(next.storedData, isNull, reason: 'the cleanup is recorded');
  });

  /// What an earlier version stores at a sign-in.
  Future<void> oldSignIn(AuthUser user) async {
    await device.storage.setJson('velora.auth.user', user.toJson());
    device.secrets.token = '${user.name}-old';
  }

  test('the same user of a rolled back app is restored', () async {
    final app = await device.boot();
    await _signIn(app, _ada, 'a-1');
    await oldSignIn(_ada);

    final (next, _) = await device.boot();

    expect(await next.token(), 'Ada-old');
    expect(device.secrets.values.values, ['Ada-old']);
    expect(device.secrets.token, isNull);
  });

  test('another user of a rolled back app is not opened over, and not as, '
      'the first one', () async {
    final app = await device.boot();
    await _signIn(app, _ada, 'a-1');
    await oldSignIn(_bob);

    final next = await device.boot();

    expect(next.$1.check, isFalse);
    expect(next.$1.storedData, isNotNull);
    expect(next.$1.storedData?.userId, isNull);
    expect(device.secrets.values, isEmpty);
    expect(device.secrets.token, isNull);
    expect(device.storage.getJson('velora.auth.user'), isNull);
    device.expired.clear();
    await _signIn(next, _ada, 'a-2');
    expect(device.expired, [false], reason: 'the data is cleared first');
  });

  test('a rolled back app on a signed out device is moved', () async {
    final app = await device.boot();
    await _signIn(app, _ada, 'a-1');
    await app.$1.logout();
    await oldSignIn(_bob);

    final (next, _) = await device.boot();

    expect(next.userId, '2');
  });
}
