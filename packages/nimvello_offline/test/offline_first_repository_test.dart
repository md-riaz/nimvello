import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:nimvello_db/nimvello_db.dart';
import 'package:nimvello_http/testing.dart';
import 'package:nimvello_offline/nimvello_offline.dart';

import 'support/server.dart';

typedef _Row = Map<String, dynamic>;

void main() {
  late AppDatabase database;
  late Outbox outbox;
  late OfflineFirstRepository<_Row, String> todos;

  setUp(() async {
    database = await AppDatabase.inMemory(schema).open();
    outbox = Outbox(
      database: () => database,
      api: FakeApiClient(),
      isOnline: () => false,
    );
    todos = OfflineFirstRepository(
      table: DbTable(
        db: database.db,
        table: 'todos',
        fromMap: (row) => row,
        toMap: (row) => row,
      ),
      endpoint: 'todos',
      outbox: outbox,
      connectivity: ConnectivityService(ToggleConnectivitySource()),
    );
  });

  tearDown(() async {
    outbox.dispose();
    await database.close();
  });

  Future<List<OutboxOp>> ops() async => [
    for (final entry in await outbox.entries()) entry.op,
  ];

  test(
    'store, update and destroy change the table and add the request',
    () async {
      await todos.store({'id': '1', 'title': 'Milk'});
      expect((await todos.show('1'))['title'], 'Milk');
      expect(
        (await todos.update('1', {'title': 'Oat milk'}))['title'],
        'Oat milk',
      );
      await todos.destroy('1');
      expect(await todos.index(), isEmpty);

      final made = await ops();
      expect(
        [for (final op in made) '${op.method} ${op.path}'],
        ['POST todos', 'PUT todos/1', 'DELETE todos/1'],
      );
      expect(made.map((op) => op.record), everyElement('todos/1'));
      expect(made.first.body, {'id': '1', 'title': 'Milk'});
      expect(made.last.body, isNull);
    },
  );

  test('the row and the request keep what the caller passed', () async {
    final data = <String, dynamic>{'id': '1', 'title': 'Milk'};
    final stored = todos.store(data);
    data['title'] = 'Changed';
    expect((await stored)['title'], 'Milk');
    expect(((await ops()).single.body as Map)['title'], 'Milk');

    final update = <String, dynamic>{'title': 'Oat milk'};
    final updated = todos.update('1', update);
    update['title'] = 'Changed';
    expect((await updated)['title'], 'Oat milk');
  });

  test('store and update keep the bytes the caller passed', () async {
    final bytes = Uint8List.fromList([1]);
    final stored = todos.store({'id': '1', 'title': bytes});
    bytes[0] = 2;
    expect((await stored)['title'], [1]);

    final updated = todos.update('1', {'title': bytes});
    bytes[0] = 3;
    expect((await updated)['title'], [2]);
  });

  test('watchAll emits the new row after store', () async {
    final seen = <List<_Row>>[];
    final watching = todos.watchAll().listen(seen.add);
    addTearDown(watching.cancel);
    await todos.store({'id': '1', 'title': 'Milk'});
    await pumpEventQueue();
    expect(seen.last.single['title'], 'Milk');
  });

  test('store makes a UUID for a record without an id', () async {
    final id = (await todos.store({'title': 'no id'}))['id'] as String;
    expect(
      id,
      matches(
        r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-'
        r'[0-9a-f]{12}$',
      ),
    );
    expect((await ops()).single.record, 'todos/$id');
    expect((await todos.store({'title': 'other'}))['id'], isNot(id));
  });

  test('an int id has to be given', () async {
    final numbered = OfflineFirstRepository<_Row, int>(
      table: DbTable(
        db: database.db,
        table: 'todos',
        fromMap: (row) => row,
        toMap: (row) => row,
      ),
      endpoint: 'todos',
      outbox: outbox,
      connectivity: todos.connectivity,
    );
    await expectLater(
      numbered.store({'title': 'No id'}),
      throwsA(isA<ArgumentError>()),
    );
  });

  test('show throws for an absent row', () async {
    await expectLater(todos.show('missing'), throwsStateError);
  });
}
