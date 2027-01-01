import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nimvello_auth/nimvello_auth.dart';
import 'package:nimvello_auth/testing.dart';
import 'package:nimvello_auth/src/file_session_record_store.dart';
import 'package:nimvello_auth/src/platform_record_store_io.dart';
import 'package:nimvello_http/nimvello_http.dart';
import 'package:nimvello_storage/nimvello_storage.dart';
import 'package:nimvello_storage/testing.dart';

import 'support/logout_handlers.dart';
import 'support/session_stores.dart';

const _ada = AuthUser(id: 1, name: 'Ada');
const _bob = AuthUser(id: 2, name: 'Bob');

/// What survives the process: the stores, and what is in them.
class _Device {
  final storage = FakeStorage();
  final secrets = _Secrets();
  final records = _Records();
  final driver = _Driver();
  final cleanups = <Object?>[];
  Future<void> Function()? cleanup;

  Future<AuthService> boot() async {
    final auth = await AuthService(
      api: ApiHttpClient(baseUrl: ''),
      storage: storage,
      secretStore: secrets,
      recordStore: records,
      config: const AuthConfig(),
      driver: driver,
    ).init();
    auth.attachLogoutCoordinator(_Recording(this));
    auth.start();
    await _settle();
    return auth;
  }

  Future<AuthService> signedIn([AuthUser user = _ada, String? secret]) async {
    final auth = await boot();
    driver
      ..principal = user
      ..secret = secret ?? '${user.name}-1';
    await auth.login(user.name);
    return auth;
  }
}

Future<void> _settle() async {
  for (var i = 0; i < 10; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

/// Every write of the record or a secret, in order. The write at [stopAt] never
/// completes, and none after it happens, as when the process dies there.
class _Crash {
  int writes = 0;
  int? stopAt;

  Future<void> write(void Function() apply) {
    if (stopAt case final stop? when writes++ >= stop) {
      return Completer<void>().future;
    }
    apply();
    return Future.value();
  }
}

class _Records implements SessionRecordStore {
  _Crash crash = _Crash();
  String? stored;
  bool failing = false;
  bool unreadable = false;

  Map<String, dynamic>? get record =>
      stored == null ? null : jsonDecode(stored!) as Map<String, dynamic>;

  @override
  Future<String?> read() async {
    if (unreadable) throw const StorageException('record', 'unreadable');
    return stored;
  }

  @override
  Future<void> write(String record) async {
    if (failing) throw const StorageException('record', 'disk full');
    await crash.write(() => stored = record);
  }
}

class _Secrets extends MemorySecrets {
  _Crash crash = _Crash();
  bool failingWrite = false;

  @override
  Future<void> write(String key, String value) async {
    if (failingWrite) {
      throw const SecureStorageException(SecureStorageOperation.write, 'no');
    }
    await crash.write(() => values[key] = value);
  }

  @override
  Future<void> delete(String key) async {
    if (locked) {
      throw const SecureStorageException(SecureStorageOperation.delete, 'no');
    }
    await crash.write(() => values.remove(key));
  }
}

base class _Driver extends FakeAuthDriver {
  bool refuseRestore = false;

  @override
  Authenticatable parsePrincipal(Map<String, dynamic> json) =>
      AuthUser.fromJson(json);

  @override
  Future<AuthSession?> restore(AuthSession saved) async =>
      refuseRestore ? null : saved;
}

/// Runs [action] once for every write it makes, dying before that write, and
/// hands the device that is left to [check].
Future<void> _dieAtEveryWrite({
  required Future<AuthService> Function(_Device device) prepare,
  required Future<void> Function(_Device device, AuthService auth) action,
  required Future<void> Function(_Device device, AuthService next) check,
}) async {
  for (var stop = 0; ; stop++) {
    final device = _Device();
    final auth = await prepare(device);
    final crash = _Crash()..stopAt = stop;
    device.records.crash = crash;
    device.secrets.crash = crash;
    var done = false;
    unawaited(action(device, auth).then((_) => done = true));
    await _settle();
    // The process is gone; the next one finds working stores.
    device.records.crash = _Crash();
    device.secrets.crash = _Crash();
    await check(device, await device.boot());
    if (done) return;
    expect(stop, lessThan(20), reason: 'the action never finished');
  }
}

/// No session of one user with the secret of another, and none without its own.
Future<void> _expectWholeSession(AuthService auth) async {
  final name = auth.user?.name;
  if (name == null) {
    expect(await auth.token(), isNull);
  } else {
    expect(await auth.token(), startsWith('$name-'));
  }
}

void main() {
  test(
    'a process that dies while it signs in leaves no half session',
    () async {
      await _dieAtEveryWrite(
        prepare: (device) => device.boot(),
        action: (device, auth) async {
          device.driver
            ..principal = _ada
            ..secret = 'Ada-1';
          await auth.login('ada');
        },
        check: (device, next) => _expectWholeSession(next),
      );
    },
  );

  test('a process that dies while it switches users is safe', () async {
    await _dieAtEveryWrite(
      // Ada's session is not restored, but her data is still there.
      prepare: (device) async {
        await device.signedIn();
        device.driver.refuseRestore = true;
        final auth = await device.boot();
        device.driver.refuseRestore = false;
        return auth;
      },
      action: (device, auth) async {
        device.driver
          ..principal = _bob
          ..secret = 'Bob-1';
        await auth.login('bob');
      },
      check: (device, next) async {
        await _expectWholeSession(next);
        // Bob is only there after Ada's data was cleaned up.
        if (next.userId == '2') expect(device.cleanups, contains('1'));
        // Otherwise it is still recorded as Ada's, unless her cleanup ran.
        if (next.userId == null && !device.cleanups.contains('1')) {
          expect(next.storedData?.userId, '1');
        }
      },
    );
  });

  test('a process that dies while it saves a new secret keeps one', () async {
    await _dieAtEveryWrite(
      prepare: (device) => device.signedIn(),
      action: (device, auth) => device.driver.sink!.update(
        const AuthSession(principal: _ada, secret: 'Ada-2'),
      ),
      check: (device, next) async {
        expect(next.userId, '1');
        expect(await next.token(), anyOf('Ada-1', 'Ada-2'));
      },
    );
  });

  test(
    'a process that dies while it logs out is signed out or whole',
    () async {
      await _dieAtEveryWrite(
        prepare: (device) => device.signedIn(),
        action: (device, auth) => auth.logout(),
        check: (device, next) async {
          await _expectWholeSession(next);
          if (next.check) return;
          expect(device.secrets.values, isEmpty);
          expect(device.records.record?['phase'], 'none');
        },
      );
    },
  );

  test(
    'an interrupted logout finishes its cleanup at the next start',
    () async {
      final device = _Device();
      final auth = await device.signedIn();
      final hang = Completer<void>();
      auth.attachLogoutCoordinator(_Handler(() => hang.future));
      unawaited(auth.logout());
      await _settle();
      expect(device.records.record?['phase'], 'ending');

      final next = await device.boot();

      expect(next.check, isFalse);
      expect(device.cleanups, ['1']);
      expect(device.records.record?['phase'], 'none');
      expect(device.secrets.values, isEmpty);
    },
  );

  test('a cleanup that fails at boot runs again', () async {
    final device = _Device();
    final auth = await device.signedIn();
    auth.attachLogoutCoordinator(_Handler(() => Completer<void>().future));
    unawaited(auth.logout());
    await _settle();
    device.cleanup = () => throw StateError('busy');

    await device.boot();
    expect(device.records.record?['phase'], 'ending');
    device.cleanup = null;
    await device.boot();

    expect(device.cleanups, ['1', '1']);
    expect(device.records.record?['phase'], 'none');
  });

  test('a failed secret write keeps the stored secret', () async {
    final device = _Device();
    final auth = await device.signedIn();
    device.secrets.failingWrite = true;

    await device.driver.sink!.update(
      const AuthSession(principal: _ada, secret: 'Ada-2'),
    );

    expect(await auth.token(), 'Ada-1');
    expect(
      auth.secureStorageError.value?.operation,
      SecureStorageOperation.write,
    );
    expect((await device.boot()).check, isTrue);
  });

  test('a failed record write keeps the stored secret for a restart', () async {
    final device = _Device();
    final auth = await device.signedIn();
    device.records.failing = true;

    await device.driver.sink!.update(
      const AuthSession(principal: _ada, secret: 'Ada-2'),
    );
    expect(await auth.token(), 'Ada-2');
    device.records.failing = false;

    expect(await (await device.boot()).token(), 'Ada-1');
  });

  test('a late secret write cannot replace a newer one', () async {
    final device = _Device();
    final secrets = _SlowSecrets();
    final auth = await AuthService(
      api: ApiHttpClient(baseUrl: ''),
      storage: device.storage,
      secretStore: secrets,
      config: const AuthConfig(),
      driver: device.driver,
    ).init();
    device.driver.secret = 'first';
    await auth.login('ada');
    final first = secretKey(device.storage);

    await device.driver.sink!.update(
      const AuthSession(principal: _ada, secret: 'second'),
    );

    expect(secretKey(device.storage), isNot(first));
    expect(secrets.written, hasLength(2));
    expect(secrets.values, {secretKey(device.storage): 'second'});
  });

  test('a refused session is dropped and its owner kept', () async {
    final device = _Device();
    await device.signedIn();
    device.driver.refuseRestore = true;

    final auth = await device.boot();

    expect(auth.check, isFalse);
    expect(auth.storedData?.userId, '1');
    expect(device.records.record?['user'], isNull);
    expect(device.secrets.values, isEmpty);
    await auth.login('ada');
    expect(device.cleanups, isEmpty);
  });

  test('somebody else after a refused session cleans up first', () async {
    final device = _Device();
    await device.signedIn();
    device.driver.refuseRestore = true;
    final auth = await device.boot();
    device.driver.principal = _bob;

    await auth.login('bob');

    expect(device.cleanups, ['1']);
    expect(auth.storedData?.userId, '2');
  });

  test('a completed logout leaves no owner', () async {
    final device = _Device();
    final auth = await device.signedIn();
    await auth.logout();

    expect(auth.storedData, isNull);
    device.driver.principal = _bob;
    await auth.login('bob');
    expect(device.cleanups, isEmpty);
  });

  test('a logout whose handler fails keeps the owner', () async {
    final device = _Device();
    final auth = await device.signedIn();
    auth.attachLogoutCoordinator(_Handler(() => throw StateError('hook')));

    await expectLater(auth.logout(), throwsStateError);

    expect(auth.check, isFalse);
    expect(auth.storedData?.userId, '1');
    expect(device.secrets.values, isEmpty);
    expect(device.records.record?['phase'], 'none');
  });

  test('a record that cannot be read is not written over', () async {
    final device = _Device();
    await device.signedIn();
    final stored = device.records.stored;
    device.records.unreadable = true;

    final auth = await device.boot();
    device.driver.principal = _bob;
    await expectLater(auth.login('bob'), throwsA(isA<StorageException>()));

    expect(auth.check, isFalse);
    expect(device.records.stored, stored);
  });

  group('data of an earlier version', () {
    Future<_Device> device({String? token = 'Ada-1'}) async {
      final device = _Device();
      await device.storage.setJson('velora.auth.user', _ada.toJson());
      await device.storage.set('velora.auth.expires_at', '2030-01-01T00:00Z');
      device.secrets.token = token;
      return device;
    }

    test('moves into the record and a secret of its own', () async {
      final old = await device();

      final auth = await old.boot();

      expect(auth.userId, '1');
      expect(await auth.token(), 'Ada-1');
      expect(old.records.record?['dataOwner'], '1');
      expect(old.records.record?['expiresAt'], '2030-01-01T00:00:00.000Z');
      expect(old.secrets.token, isNull);
      expect(old.storage.getJson('velora.auth.user'), isNull);
      expect(old.storage.get<String>('velora.auth.expires_at'), isNull);
    });

    test('survives a process that dies while it is moved', () async {
      for (var stop = 0; stop < 4; stop++) {
        final old = await device();
        final crash = _Crash()..stopAt = stop;
        old.records.crash = crash;
        old.secrets.crash = crash;
        unawaited(old.boot());
        await _settle();
        old.records.crash = _Crash();
        old.secrets.crash = _Crash();

        final next = await old.boot();

        expect(await next.token(), 'Ada-1', reason: 'died at write $stop');
        expect(old.secrets.token, isNull);
        expect(old.storage.getJson('velora.auth.user'), isNull);
      }
    });

    test('is kept when the record cannot be written', () async {
      final old = await device();
      old.records.failing = true;

      final auth = await old.boot();

      expect(auth.check, isFalse);
      expect(auth.storedData?.userId, '1');
      expect(old.secrets.values, isEmpty);
      old.records.failing = false;
      expect((await old.boot()).userId, '1');
    });
  });

  test('a background reader gets the current secret', () async {
    final device = _Device();
    final auth = await device.signedIn();
    Future<String?> read() => AuthService.storedSecret(
      device.storage,
      secretStore: device.secrets,
      recordStore: device.records,
    );

    expect(await read(), 'Ada-1');
    await device.driver.sink!.update(
      const AuthSession(principal: _ada, secret: 'Ada-2'),
    );
    expect(await read(), 'Ada-2');
    await auth.logout();
    expect(await read(), isNull);
  });

  group('the record file', () {
    late Directory directory;
    late FileSessionRecordStore store;

    setUp(() async {
      directory = await Directory.systemTemp.createTemp('nimvello_record');
      store = FileSessionRecordStore(() async => directory);
    });
    tearDown(() => directory.delete(recursive: true));

    File file() => File('${directory.path}/${FileSessionRecordStore.fileName}');

    test('is replaced as a whole', () async {
      expect(await store.read(), isNull);
      await store.write('one');
      await store.write('two');

      expect(await store.read(), 'two');
      expect(directory.listSync().map((entry) => entry.path), [file().path]);
    });

    test('that cannot be written is a storage failure', () async {
      await Directory(file().path).create();

      await expectLater(store.write('one'), throwsA(isA<StorageException>()));
    });

    test('is used by StorageService on Linux and Windows only', () {
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final types = <TargetPlatform, Type>{};
      for (final platform in TargetPlatform.values) {
        debugDefaultTargetPlatformOverride = platform;
        types[platform] = platformRecordStore(StorageService()).runtimeType;
        expect(
          platformRecordStore(FakeStorage()),
          isNot(isA<FileSessionRecordStore>()),
        );
      }
      expect(
        types.keys.where((p) => types[p] == FileSessionRecordStore),
        unorderedEquals([TargetPlatform.linux, TargetPlatform.windows]),
      );
    });
  });
}

/// Records which keys were written.
class _SlowSecrets extends MemorySecrets {
  final written = <String>[];

  @override
  Future<void> write(String key, String value) {
    written.add(key);
    return super.write(key, value);
  }
}

/// Ends the session after [cleanup].
class _Handler extends TestLogoutHandler {
  _Handler(this.cleanup);

  final Future<void> Function() cleanup;

  @override
  Future<CleanupResult> run({
    required Future<void> Function() remoteLogout,
    required Future<void> Function() clearSession,
    required List<String> pending,
    required void Function(String hook) onRecovered,
  }) async {
    await cleanup();
    return super.run(
      remoteLogout: remoteLogout,
      clearSession: clearSession,
      pending: pending,
      onRecovered: onRecovered,
    );
  }
}

/// Notes whose data each cleanup without a logout was about.
class _Recording extends TestLogoutHandler {
  _Recording(this.device);

  final _Device device;

  @override
  Future<CleanupResult> clean({
    required List<String> pending,
    required void Function(String hook) onRecovered,
  }) async {
    device.cleanups.add(device.records.record?['dataOwner']);
    await device.cleanup?.call();
    return const Clean();
  }
}
