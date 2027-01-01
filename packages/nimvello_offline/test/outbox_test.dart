import 'package:flutter_test/flutter_test.dart';
import 'package:nimvello_db/nimvello_db.dart';
import 'package:nimvello_http/nimvello_http.dart';
import 'package:nimvello_http/testing.dart';
import 'package:nimvello_offline/nimvello_offline.dart';

import 'support/server.dart';

void main() {
  late AppDatabase database;
  late FakeApiClient api;
  late DbTable<Map<String, dynamic>, String> todos;
  late bool online;
  final outboxes = <Outbox>[];

  Outbox outboxOver({Duration retryDelay = const Duration(hours: 1)}) {
    final outbox = Outbox(
      database: () => database,
      api: api,
      isOnline: () => online,
      retryDelay: retryDelay,
    );
    outboxes.add(outbox);
    return outbox;
  }

  setUp(() async {
    database = await AppDatabase.inMemory(schema).open();
    api = FakeApiClient();
    online = false;
    todos = DbTable(
      db: database.db,
      table: 'todos',
      fromMap: (row) => row,
      toMap: (row) => row,
    );
  });

  tearDown(() async {
    for (final outbox in outboxes) {
      outbox.dispose();
    }
    outboxes.clear();
    await database.close();
  });

  Future<void> add(Outbox outbox, String path, {String? record}) =>
      outbox.commit(
        local: () async {},
        op: OutboxOp.post(path, record: record),
      );

  List<String> sentPaths() => [for (final r in api.requests) r.path];

  Future<List<String>> waiting(Outbox outbox) async => [
    for (final entry in await outbox.entries()) entry.op.path,
  ];

  test('a local change that fails leaves no row', () async {
    final outbox = outboxOver();
    await expectLater(
      outbox.commit(
        local: () async {
          await todos.insert({'id': 'a'});
          throw StateError('no');
        },
        op: const OutboxOp.post('/todos'),
      ),
      throwsStateError,
    );
    expect(await outbox.entries(), isEmpty);
    expect(await todos.all(), isEmpty);
  });

  test('a row that cannot be stored leaves no local change', () async {
    final outbox = outboxOver();
    await outbox.open();
    await database.db.customStatement(
      'CREATE TRIGGER full BEFORE INSERT ON nimvello_outbox '
      "BEGIN SELECT RAISE(ABORT, 'disk full'); END",
    );
    await expectLater(
      outbox.commit(
        local: () => todos.upsert({'id': 'a'}),
        op: const OutboxOp.post('/todos'),
      ),
      throwsA(anything),
    );
    expect(await todos.all(), isEmpty);
  });

  test('a body that is not JSON changes nothing', () async {
    final outbox = outboxOver();
    await expectLater(
      outbox.commit(
        local: () => todos.upsert({'id': 'a'}),
        op: OutboxOp.post('/todos', body: {'at': DateTime(2026)}),
      ),
      throwsA(anything),
    );
    expect(await todos.all(), isEmpty);
  });

  test('a new outbox over the same database sends what waits', () async {
    await outboxOver().commit(
      local: () async {},
      op: const OutboxOp.put('/todos/a', body: {'title': 'Milk'}),
    );
    final id = (await outboxes.single.entries()).single.id;

    api.reply('PUT', '/todos/a', {});
    final next = outboxOver();
    expect((await next.entries()).single.id, id);
    await next.flush();

    expect(api.requests.single.data, {'title': 'Milk'});
    expect(await next.entries(), isEmpty);
  });

  test('sends in order, one at a time', () async {
    final outbox = outboxOver();
    for (final path in ['/1', '/2', '/3']) {
      api.reply('POST', path, {});
      await add(outbox, path);
    }
    await outbox.flush();
    expect(sentPaths(), ['/1', '/2', '/3']);
  });

  test('a write made while the last one is sent is sent too', () async {
    final outbox = outboxOver();
    api.reply('POST', '/1', {});
    api.reply('POST', '/2', {});
    await add(outbox, '/1');
    final flush = outbox.flush();
    await add(outbox, '/2');
    await Future.wait([flush, outbox.flush()]);
    expect(await outbox.entries(), isEmpty);
    expect(sentPaths(), ['/1', '/2']);
  });

  test('a refused write is kept and holds back its record only', () async {
    final outbox = outboxOver();
    api
      ..reply('POST', '/1', {
        'message': 'Taken',
        'errors': {
          'title': ['used'],
        },
      }, statusCode: 422)
      ..reply('POST', '/2', {})
      ..reply('POST', '/3', {});
    await add(outbox, '/1', record: 'todos/a');
    await add(outbox, '/2', record: 'todos/a');
    await add(outbox, '/3', record: 'todos/b');
    await outbox.flush();

    expect(sentPaths(), ['/1', '/3']);
    final failed = (await outbox.entries(state: OutboxState.failed)).single;
    expect(failed.op.path, '/1');
    expect(failed.failure!.status, 422);
    expect(failed.failure!.message, 'Taken');
    expect(failed.failure!.errors, {
      'title': ['used'],
    });
    expect(await waiting(outbox), ['/1', '/2']);

    api.reply('POST', '/1', {});
    await outbox.retry(failed.id);
    await outbox.flush();
    expect(await outbox.entries(), isEmpty);
    expect(sentPaths(), ['/1', '/3', '/1', '/2']);
  });

  test('discard gives up on a write and lets the next one go', () async {
    final outbox = outboxOver();
    api
      ..reply('POST', '/1', {}, statusCode: 422)
      ..reply('POST', '/2', {});
    await add(outbox, '/1', record: 'todos/a');
    await add(outbox, '/2', record: 'todos/a');
    await outbox.flush();

    await outbox.discard((await outbox.entries()).first.id);
    await outbox.flush();

    expect(await outbox.entries(), isEmpty);
    expect(sentPaths(), ['/1', '/2']);
  });

  test('discardWhere sends the write that the refused one held back', () async {
    final outbox = outboxOver();
    api
      ..reply('POST', '/1', {}, statusCode: 422)
      ..reply('POST', '/2', {});
    await add(outbox, '/1', record: 'todos/a');
    await add(outbox, '/2', record: 'todos/a');
    await outbox.flush();

    online = true;
    await outbox.discardWhere((op) => op.path == '/1');
    await pumpEventQueue();

    expect(sentPaths(), ['/1', '/2']);
  });

  test('success: false is a refusal', () async {
    final outbox = outboxOver();
    api.reply('POST', '/1', {'success': false, 'message': 'No.'});
    await add(outbox, '/1');
    await outbox.flush();
    final entry = (await outbox.entries()).single;
    expect(entry.state, OutboxState.failed);
    expect(entry.failure!.message, 'No.');
  });

  for (final status in [408, 429, 500, 503]) {
    test('a $status keeps the write pending and stops', () async {
      final outbox = outboxOver();
      api.reply('POST', '/1', {}, statusCode: status);
      await add(outbox, '/1');
      await add(outbox, '/2');
      await outbox.flush();

      expect(sentPaths(), ['/1']);
      expect((await outbox.entries()).map((e) => e.state), [
        OutboxState.pending,
        OutboxState.pending,
      ]);
    });
  }

  test('tries again by itself while online', () async {
    final outbox = outboxOver(retryDelay: const Duration(milliseconds: 5));
    api.fail(
      'POST',
      '/1',
      const ApiException(message: 'Offline', isConnectionError: true),
    );
    await add(outbox, '/1');
    online = true;
    await outbox.flush();
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(api.requests.length, greaterThan(1));

    api.reply('POST', '/1', {});
    await Future<void>.delayed(const Duration(milliseconds: 500));
    expect(await outbox.entries(), isEmpty);
  });

  test('a commit sends at once only while online', () async {
    final outbox = outboxOver();
    api.reply('POST', '/1', {});
    await add(outbox, '/1');
    await pumpEventQueue();
    expect(api.requests, isEmpty);

    online = true;
    await add(outbox, '/1');
    await pumpEventQueue();
    expect(api.requests, hasLength(2));
  });

  test('watch shows every change', () async {
    final outbox = outboxOver();
    final seen = <int>[];
    final watching = outbox.watch().listen((rows) => seen.add(rows.length));
    await pumpEventQueue();
    await add(outbox, '/1');
    await pumpEventQueue();
    await outbox.discard((await outbox.entries()).single.id);
    await pumpEventQueue();
    expect(seen, [0, 1, 0]);
    await watching.cancel();
  });

  group('the Idempotency-Key', () {
    for (final header in ['Idempotency-Key', 'X-Request-Id', null]) {
      test('can be $header and stays for every attempt', () async {
        final server = Server()..answer = (_) => 500;
        final client = ApiHttpClient(baseUrl: 'https://example.test');
        client.dio.httpClientAdapter = server;
        client.addInterceptor(RetryInterceptor(delay: Duration.zero));
        final outbox = Outbox(
          database: () => database,
          api: client,
          idempotencyHeader: header,
          isOnline: () => false,
        );
        outboxes.add(outbox);
        await add(outbox, '/1');
        final id = (await outbox.entries()).single.id;

        await outbox.flush();
        await outbox.flush();

        expect(server.sent, hasLength(2));
        for (final options in server.sent) {
          expect(
            options.headers['Idempotency-Key'],
            header == 'Idempotency-Key' ? id : isNull,
          );
          expect(
            options.headers['X-Request-Id'],
            header == 'X-Request-Id' ? id : isNull,
          );
        }
      });
    }

    test('does not make RetryInterceptor repeat a write', () async {
      final server = Server()..reachable = true;
      server.answer = (_) => null;
      final client = ApiHttpClient(baseUrl: 'https://example.test');
      client.dio.httpClientAdapter = server;
      client.addInterceptor(RetryInterceptor(delay: Duration.zero));
      final outbox = Outbox(
        database: () => database,
        api: client,
        isOnline: () => false,
      );
      outboxes.add(outbox);
      await add(outbox, '/1');
      await outbox.flush();
      expect(server.sent, hasLength(1));
    });
  });
}
