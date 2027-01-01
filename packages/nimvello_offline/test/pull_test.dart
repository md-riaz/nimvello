import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:nimvello/nimvello.dart';
import 'package:nimvello_db/nimvello_db.dart';
import 'package:nimvello_offline/nimvello_offline.dart';

import 'support/server.dart';

/// Answers the first look only when [first] is completed.
class _SlowSource extends ToggleConnectivitySource {
  final first = Completer<bool>();

  @override
  Future<bool> isConnected() => first.future;
}

typedef _Row = Map<String, dynamic>;

void main() {
  late Server server;
  late ToggleConnectivitySource connection;
  late OfflineFirstRepository<_Row, String> todos;

  Future<List<Object?>> titles() async => [
    for (final row in await todos.index()) row['title'],
  ];

  setUp(() async {
    server = Server();
    connection = ToggleConnectivitySource();
    await Nimvello.testBoot(
      plugins: [
        NimvelloDbPlugin.inMemory(schema),
        NimvelloOfflinePlugin(source: connection),
      ],
    );
    (Nimvello.api as NimvelloApiService).dio.httpClientAdapter = server;
    todos = OfflineFirstRepository(
      table: NimvelloDb.table(
        table: 'todos',
        fromMap: (row) => row,
        toMap: (row) => row,
      ),
      endpoint: '/todos',
    );
  });

  tearDown(() async {
    await NimvelloDb.instance.close();
    await Nimvello.reset();
  });

  Future<void> setOnline(bool online) async {
    connection.setOnline(online);
    await pumpEventQueue();
  }

  test('makes the table match the server in one change', () async {
    await todos.table.insert({'id': 'old', 'title': 'Gone'});
    await todos.table.insert({'id': 'a', 'title': 'Before'});
    server.answer = (_) => {
      'data': [
        {'id': 'a', 'title': 'After'},
        {'id': 'b', 'title': 'New'},
      ],
    };
    final seen = <int>[];
    final watching = todos.watchAll().listen((rows) => seen.add(rows.length));
    await pumpEventQueue();

    await todos.pull();
    await pumpEventQueue();

    expect(await titles(), unorderedEquals(['After', 'New']));
    expect(seen, [2, 2]);
    await watching.cancel();
  });

  test('keeps a record whose id a write without a record names', () async {
    await setOnline(false);
    await todos.table.insert({'id': '5', 'title': 'local'});
    await todos.outbox.commit(
      local: () async {},
      op: const OutboxOp.post('/todos/5/complete'),
    );
    server.answer = (options) => options.method == 'POST'
        ? 500
        : [
            {'id': '5', 'title': 'server'},
          ];
    await setOnline(true);

    await todos.pull();

    expect(await titles(), ['local']);
  });

  test('does nothing while offline', () async {
    await setOnline(false);
    await todos.pull();
    expect(server.sent, isEmpty);
  });

  test('sends what waits first, and keeps records with writes', () async {
    await setOnline(false);
    await todos.table.insert({'id': 'a', 'title': 'Server'});
    await todos.table.insert({'id': 'b', 'title': 'Server'});
    await todos.store({'id': 'new', 'title': 'Mine'});
    await todos.update('a', {'id': 'a', 'title': 'Mine too'});
    await todos.destroy('b');
    server.answer = (request) => request.method == 'GET'
        ? [
            {'id': 'a', 'title': 'Server'},
            {'id': 'b', 'title': 'Server'},
          ]
        : 500;
    await setOnline(true);

    await todos.pull();
    expect(await titles(), unorderedEquals(['Mine', 'Mine too']));

    server.sent.clear();
    server.answer = (request) => request.method == 'GET'
        ? [
            {'id': 'a', 'title': 'Mine too'},
            {'id': 'new', 'title': 'Mine'},
          ]
        : <String, Object?>{};
    await todos.pull();
    expect(server.lines, [
      'POST /todos',
      'PUT /todos/a',
      'DELETE /todos/b',
      'GET /todos',
    ]);
    expect(await titles(), unorderedEquals(['Mine', 'Mine too']));
  });

  test('keeps a refused record until it is discarded', () async {
    await setOnline(false);
    await todos.store({'id': 'a', 'title': 'Refused'});
    server.answer = (request) => request.method == 'GET' ? <Object?>[] : 422;
    await setOnline(true);
    await todos.pull();
    expect(await titles(), ['Refused']);

    final failed = await NimvelloOffline.outbox.entries(
      state: OutboxState.failed,
    );
    await NimvelloOffline.outbox.discard(failed.single.id);
    await todos.pull();
    expect(await titles(), isEmpty);
  });

  test('asks again when a record is made while the server answers', () async {
    final stored = <Object?>[];
    final slow = Completer<void>();
    server.answer = (request) async {
      if (request.method != 'GET') {
        stored.add(request.data);
        return <String, Object?>{};
      }
      final answer = [...stored];
      if (!slow.isCompleted) await slow.future;
      return answer;
    };

    final pull = todos.pull();
    await pumpEventQueue();
    await todos.store({'id': 'a', 'title': 'Meanwhile'});
    await pumpEventQueue();
    slow.complete();
    await pull;

    expect(await titles(), ['Meanwhile']);
  });

  test('an answer that comes after the logout is not stored', () async {
    Nimvello.actingAs(const AuthUser(id: 1, name: 'Ada'));
    final slow = Completer<void>();
    server.answer = (request) async {
      await slow.future;
      return [
        {'id': 'a', 'title': 'Ada'},
      ];
    };

    // The logout cancels the request.
    final pull = expectLater(todos.pull(), throwsA(isA<ApiException>()));
    await pumpEventQueue();
    await Nimvello.logout();
    slow.complete();
    await pull;
    expect(await titles(), isEmpty);
  });

  test('a pull before the first look waits for it', () async {
    final slow = _SlowSource();
    final repository = OfflineFirstRepository<_Row, String>(
      table: todos.table,
      endpoint: '/todos',
      connectivity: ConnectivityService(slow),
    );

    var done = false;
    final pull = repository.pull().then((_) => done = true);
    await Future<void>.delayed(Duration.zero);
    expect(done, isFalse);
    slow.first.complete(false);
    await pull;
    expect(server.sent, isEmpty);
  });

  group('a refused write', () {
    Object? refuse(Object? options) => 422;

    Future<Map<String, OutboxEntry>> refused() => todos.watchRefused().first;

    test(
      'of a create stays until it is discarded, with the later ones',
      () async {
        server.answer = refuse;
        await todos.store({'id': 'a', 'title': 'Typed'});
        await todos.update('a', {'title': 'Typed more'});
        await pumpEventQueue();

        final entry = (await refused())['a']!;
        expect(entry.failure!.status, 422);
        expect(await titles(), ['Typed more']);
        expect(await todos.outbox.entries(), hasLength(2));
        expect(todos.outbox.markReported(entry.id), isTrue);
        expect(todos.outbox.markReported(entry.id), isFalse);

        server.sent.clear();
        server.answer = (_) => <Object?>[];
        await todos.discard('a');

        expect(await todos.outbox.entries(), isEmpty);
        expect(await titles(), isEmpty);
        // The held update was never sent.
        expect(server.lines, ['GET /todos']);
      },
    );

    test('of a create is removed without a connection too', () async {
      server.answer = refuse;
      await todos.store({'id': 'a', 'title': 'Typed'});
      await pumpEventQueue();
      await setOnline(false);

      await todos.discard('a');

      expect(await titles(), isEmpty);
      expect(await todos.outbox.entries(), isEmpty);
    });

    test('of a delete brings the record back when discarded', () async {
      await todos.table.insert({'id': 'a', 'title': 'Server'});
      server.answer = refuse;
      await todos.destroy('a');
      await pumpEventQueue();
      expect(await refused(), contains('a'));

      server.answer = (_) => [
        {'id': 'a', 'title': 'Server'},
      ];
      await todos.discard('a');

      expect(await titles(), ['Server']);
    });

    test(
      'without a record, as of an earlier version, is listed and discarded',
      () async {
        server.answer = refuse;
        await todos.outbox.commit(
          local: () => todos.table.upsert({'id': 'a', 'title': 'Typed'}),
          op: const OutboxOp.post(
            '/todos',
            body: {'id': 'a', 'title': 'Typed'},
          ),
        );
        await pumpEventQueue();
        expect(await refused(), contains('a'));

        await setOnline(false);
        await todos.discard('a');

        expect(await todos.outbox.entries(), isEmpty);
        expect(await titles(), isEmpty);
      },
    );

    test('is to be told again after a retry', () async {
      server.answer = refuse;
      await todos.store({'id': 'a', 'title': 'Typed'});
      await pumpEventQueue();
      final id = (await refused())['a']!.id;
      expect(todos.outbox.markReported(id), isTrue);

      await todos.outbox.retry(id);
      await pumpEventQueue();

      expect((await refused())['a']!.id, id);
      expect(todos.outbox.markReported(id), isTrue);
    });
  });
}
