import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nimvello/nimvello.dart';
import 'package:nimvello/testing.dart';
import 'package:nimvello_db/nimvello_db.dart';
import 'package:nimvello_offline/nimvello_offline.dart';

import 'support/server.dart';

/// The session of [auth], which gets another user between the outbox's choice of
/// a write and the reading of the token.
class _Switching implements RequestSession {
  _Switching(this.session, this.change);

  final RequestSession session;
  final Future<void> Function() change;

  @override
  bool get hasEnded => session.hasEnded;

  @override
  Future<String?> credential() async {
    await change();
    return session.credential();
  }

  @override
  Future<bool> reject(String credential) => session.reject(credential);
}

void main() {
  late Server server;
  late ToggleConnectivitySource connection;
  late FakeStorage storage;
  late NimvelloDbPlugin database;

  Outbox outbox() => NimvelloOffline.outbox;

  Future<void> start() async {
    await Nimvello.testBoot(
      storage: storage,
      plugins: [
        database,
        NimvelloOfflinePlugin(source: connection),
      ],
    );
    (Nimvello.api as NimvelloApiService).dio.httpClientAdapter = server;
    await pumpEventQueue();
  }

  setUp(() async {
    server = Server();
    connection = ToggleConnectivitySource();
    storage = FakeStorage();
    database = NimvelloDbPlugin.inMemory(schema);
    await start();
  });

  tearDown(() async {
    await NimvelloDb.instance.close();
    await Nimvello.reset();
  });

  Future<void> setOnline(bool online) async {
    connection.setOnline(online);
    await pumpEventQueue();
  }

  Future<void> signIn(int? id) async {
    await Nimvello.login({'id': id});
    await pumpEventQueue();
  }

  Future<void> write([String path = '/notes']) async {
    await outbox().commit(
      local: () async {},
      op: OutboxOp.post(path, body: {'title': 'Milk'}),
    );
    await pumpEventQueue();
  }

  /// Signs user 1 in, who writes while the server is out of reach.
  Future<void> writeOffline() async {
    await signIn(1);
    await setOnline(false);
    await write();
  }

  Future<int> rows() async =>
      (await NimvelloDb.db.customSelect('SELECT * FROM nimvello_outbox').get())
          .length;

  Future<void> expire() async {
    server.expired.add('token-1');
    await setOnline(true);
    expect(Nimvello.auth.sessionExpired, isTrue);
    expect(Nimvello.auth.check, isFalse);
  }

  List<Object?> senders() => [
    for (final options in server.writes) options.headers['Authorization'],
  ];

  test('no write starts once the outbox is stopped', () async {
    await writeOffline();
    server.sent.clear();

    // Holds the database, so that the stop comes while the row is read.
    final gate = Completer<void>();
    final held = NimvelloDb.db.transaction(() => gate.future);
    connection.setOnline(true);
    await pumpEventQueue();
    final stopped = outbox().stop();
    await pumpEventQueue();
    gate.complete();
    await held;
    await stopped;

    expect(server.writes, isEmpty);
  });

  test('a write carries the token of its owner', () async {
    await writeOffline();
    await setOnline(true);
    expect(senders(), ['Bearer token-1']);
    expect(await rows(), 0);
  });

  test('a logout deletes the writes of the user, not of guests', () async {
    await setOnline(false);
    await write('/guest');
    await signIn(1);
    await write('/mine');
    await Nimvello.logout();
    expect([for (final e in await outbox().entries()) e.op.path], ['/guest']);
    expect(await rows(), 1);
  });

  test('a logout while signed out deletes what an expiry kept', () async {
    await writeOffline();
    await expire();
    await Nimvello.logout();
    expect(await rows(), 0);
  });

  test('an expired session keeps the writes for the next login', () async {
    await writeOffline();
    await expire();
    server
      ..sent.clear()
      ..expired.clear();

    // A guest neither sees nor sends them.
    expect(await outbox().entries(), isEmpty);
    await outbox().flush();
    expect(server.writes, isEmpty);

    await signIn(1);
    expect(senders(), ['Bearer token-1']);
    expect(await rows(), 0);
  });

  test('another user never sends or sees them, and they are dropped', () async {
    await writeOffline();
    await expire();
    server
      ..sent.clear()
      ..expired.clear();

    await signIn(2);

    expect(await rows(), 0);
    expect(server.writes, isEmpty);
  });

  test('they survive a restart and go only to their owner', () async {
    await writeOffline();
    await expire();
    await start();
    expect(Nimvello.auth.check, isFalse);
    expect(await rows(), 1);

    server.expired.clear();
    await signIn(1);
    expect(await rows(), 0);
  });

  test(
    'a restart during the cleanup of an expiry makes no guest write',
    () async {
      // The process dies while a logout hook still runs.
      Get.find<LifecycleRegistry>().register(
        LogoutHook(id: 'hangs', onBeforeLogout: () => Completer<void>().future),
      );
      await writeOffline();
      await expire();
      await setOnline(false);
      await start();
      expect(Nimvello.auth.sessionExpired, isTrue);
      server
        ..sent.clear()
        ..expired.clear();

      await expectLater(write('/late'), throwsA(isA<OutboxClosedException>()));
      await outbox().commit(
        local: () async {},
        op: const OutboxOp.post('/feedback', userScoped: false),
      );
      await setOnline(true);
      await signIn(2);

      expect(server.lines, ['POST /feedback']);
      expect(await rows(), 0);
    },
  );

  // In both orders: the plugins register in any order.
  for (final outboxFirst in [false, true]) {
    test('reset stores the answer of the write that is being sent '
        '(outbox first: $outboxFirst)', () async {
      final folder = Directory.systemTemp.createTempSync('outbox');
      addTearDown(() => folder.deleteSync(recursive: true));
      NimvelloDbPlugin file() => NimvelloDbPlugin.fromSchema(
        schema,
        directoryResolver: (_) async => folder.path,
      );
      Future<void> boot() async {
        final plugins = <NimvelloPlugin>[
          file(),
          NimvelloOfflinePlugin(source: connection),
        ];
        await Nimvello.testBoot(
          storage: storage,
          plugins: outboxFirst ? plugins.reversed.toList() : plugins,
        );
        (Nimvello.api as NimvelloApiService).dio.httpClientAdapter = server;
        await pumpEventQueue();
      }

      await NimvelloDb.instance.close();
      await boot();
      final response = Completer<Object?>();
      server.answer = (_) => response.future;
      await write('/first');
      await write('/second');

      final reset = Nimvello.reset();
      await pumpEventQueue();
      response.complete(<String, Object?>{});
      await reset;

      expect(server.lines, ['POST /first']);
      server.answer = (_) => <String, Object?>{};
      server.reachable = false;
      await boot();
      expect(
        [for (final e in await outbox().entries()) e.op.path],
        ['/second'],
      );
    });
  }

  test('a write refused with 401 right after a sign-in fails', () async {
    await writeOffline();
    await expire();

    // The server refuses the new token for this write too.
    await signIn(1);

    expect(Nimvello.auth.check, isFalse);
    final states = await NimvelloDb.db
        .customSelect('SELECT state FROM nimvello_outbox')
        .get();
    expect(states.single.data['state'], 'failed');

    server.expired.clear();
    await signIn(1);
    expect(Nimvello.auth.check, isTrue);
    expect((await outbox().entries()).single.state, OutboxState.failed);
  });

  test('a write made after an expiry is the expired user\'s', () async {
    await writeOffline();
    await expire();
    await setOnline(false);
    await write('/late');
    server
      ..sent.clear()
      ..expired.clear();
    await setOnline(true);
    expect(server.writes, isEmpty);

    await signIn(2);

    expect(server.writes, isEmpty);
    expect(await rows(), 0);
  });

  test('a write made after an expiry is sent at their next login', () async {
    await writeOffline();
    await expire();
    await setOnline(false);
    await write('/late');
    server
      ..sent.clear()
      ..expired.clear();

    await setOnline(true);
    await signIn(1);

    expect(server.lines, ['POST /notes', 'POST /late']);
    expect(senders(), ['Bearer token-1', 'Bearer token-1']);
  });

  test('a public write made after an expiry is a guest\'s', () async {
    await writeOffline();
    await expire();
    await setOnline(false);
    await outbox().commit(
      local: () async {},
      op: const OutboxOp.post('/feedback', userScoped: false),
    );
    await pumpEventQueue();
    expect(
      [for (final e in await outbox().entries()) e.op.path],
      ['/feedback'],
    );
  });

  test('a sign-in while a guest write is sent sends what waits', () async {
    final answer = Completer<Object?>();
    var held = false;
    server.answer = (options) {
      if (options.path != '/guest' || held) return <String, Object?>{};
      held = true;
      return answer.future;
    };
    await write('/guest');
    await signIn(1);
    await write('/mine');

    answer.complete(401);
    await pumpEventQueue();

    expect(server.lines, ['POST /guest', 'POST /guest', 'POST /mine']);
    expect(await rows(), 0);
  });

  test('commit in a session that ends writes nothing', () async {
    await signIn(1);
    final ending = Completer<void>();
    Get.find<LifecycleRegistry>().register(
      LogoutHook(id: 'slow', onBeforeLogout: () => ending.future),
    );
    final logout = Nimvello.logout();
    await pumpEventQueue();

    var ran = false;
    await expectLater(
      outbox().commit(
        local: () async => ran = true,
        op: const OutboxOp.post('/late'),
      ),
      throwsA(isA<OutboxClosedException>()),
    );

    ending.complete();
    await logout;
    expect(ran, isFalse);
    expect(await rows(), 0);
  });

  test('commit needs the id of a signed-in user', () async {
    await signIn(null);
    await expectLater(write(), throwsStateError);
    expect(await rows(), 0);
  });

  test('watch follows the signed-in user', () async {
    final seen = <int>[];
    final watching = outbox().watch().listen((e) => seen.add(e.length));
    await writeOffline();
    await expire();
    await pumpEventQueue();
    expect(seen.last, 0);
    server.expired.clear();
    await setOnline(false);
    await signIn(1);
    await pumpEventQueue();
    expect(seen.last, 1);
    await watching.cancel();
  });

  group('a driver that gives the session to another user', () {
    late FakeAuthDriver driver;

    Future<void> change() => driver.sink!.update(
      const AuthSession(
        principal: AuthUser(id: 2, name: 'Other'),
        secret: 'token-2',
      ),
    );

    setUp(() async {
      driver = FakeAuthDriver(secret: 'token-1', http: const HttpAuth());
      await Nimvello.testBoot(
        authDriver: driver,
        storage: FakeStorage(),
        plugins: [
          database = NimvelloDbPlugin.inMemory(schema),
          NimvelloOfflinePlugin(
            source: ToggleConnectivitySource(online: false),
          ),
        ],
      );
      await Nimvello.login('me');
      await pumpEventQueue();
    });

    test('does not get a write of the user before sent as theirs', () async {
      var changed = false;
      final client = ApiHttpClient(
        baseUrl: 'http://localhost',
        session: () => _Switching(Nimvello.auth.requestSession()!, () async {
          if (changed) return;
          changed = true;
          await change();
        }),
      )..dio.httpClientAdapter = server;
      final sending = Outbox(
        database: () => NimvelloDb.instance,
        api: client,
        auth: Nimvello.auth,
      );
      addTearDown(sending.dispose);

      await write();
      await sending.flush();

      expect(changed, isTrue);
      expect(server.writes, isEmpty);
    });

    test('a write that is being committed is not made theirs', () async {
      final sending = Outbox(
        database: () => NimvelloDb.instance,
        api: Nimvello.api,
        auth: Nimvello.auth,
      );
      addTearDown(sending.dispose);

      // The first use opens the table, so the change comes in between.
      final committed = sending.commit(
        local: () async {},
        op: const OutboxOp.post('/notes'),
      );
      final changed = change();

      await expectLater(committed, throwsA(isA<OutboxClosedException>()));
      await changed;
      expect(await rows(), 0);
    });
  });
}
