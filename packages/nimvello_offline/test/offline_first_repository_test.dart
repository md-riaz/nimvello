import 'package:drift/native.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:nimvello/nimvello.dart';
import 'package:nimvello_db/nimvello_db.dart';
import 'package:nimvello_offline/nimvello_offline.dart';

typedef _Row = Map<String, dynamic>;

void main() {
  setUp(() {
    Get.testMode = true;
    FlutterSecureStorage.setMockInitialValues({});
    SharedPreferences.setMockInitialValues({});
  });

  tearDown(() {
    Get.reset();
  });

  group('OfflineFirstRepository', () {
    late SqlDatabase db;
    late DbTable<Map<String, dynamic>, String> table;
    late _RecordingQueue queue;

    Future<OfflineFirstRepository<Map<String, dynamic>, String>> buildRepo({
      bool online = true,
    }) async {
      db = SqlDatabase(
        NativeDatabase.memory(),
        schemaVersion: 1,
        runner: DbMigrationRunner(const []),
      );
      await db.customStatement(
        'CREATE TABLE todos (id TEXT PRIMARY KEY, title TEXT)',
      );
      table = DbTable<Map<String, dynamic>, String>(
        db: db,
        table: 'todos',
        fromMap: (row) => row,
        toMap: (model) => model,
      );

      final storage = await StorageService().init();
      final api = NimvelloApiService(
        config: const NimvelloConfig(
          appName: 'Test',
          apiBaseUrl: 'https://example.test',
        ),
        storage: storage,
      );
      queue = _RecordingQueue(storage: storage, api: api);
      await queue.load();

      final connectivity = await ConnectivityService(
        ToggleConnectivitySource(online: online),
      ).init();

      return OfflineFirstRepository<Map<String, dynamic>, String>(
        table: table,
        queue: queue,
        connectivity: connectivity,
        endpoint: 'todos',
      );
    }

    tearDown(() async {
      await db.close();
    });

    test(
      'store writes the row locally and enqueues exactly one POST',
      () async {
        final repo = await buildRepo();

        final created = await repo.store({'id': '1', 'title': 'Buy milk'});
        expect(created['title'], 'Buy milk');

        final found = await table.find('1');
        expect(found, isNotNull);
        expect(found!['title'], 'Buy milk');

        expect(queue.enqueued, hasLength(1));
        expect(queue.enqueued.single.method, 'POST');
        expect(queue.enqueued.single.path, 'todos');
        expect(queue.enqueued.single.data, {'id': '1', 'title': 'Buy milk'});
      },
    );

    test('watchAll emits the new row after store (reactive read through the '
        'real drift table)', () async {
      final repo = await buildRepo();

      final emissions = <List<Map<String, dynamic>>>[];
      final subscription = repo.watchAll().listen(emissions.add);
      addTearDown(subscription.cancel);

      await repo.store({'id': '1', 'title': 'Buy milk'});
      // Let the watch stream's async emit() complete.
      await pumpEventQueue();

      expect(emissions.last.map((row) => row['title']), contains('Buy milk'));
    });

    test('update mutates the local row and enqueues a matching PUT', () async {
      final repo = await buildRepo();
      await repo.store({'id': '1', 'title': 'original'});
      queue.enqueued.clear();

      final updated = await repo.update('1', {'title': 'renamed'});
      expect(updated['title'], 'renamed');

      final found = await table.find('1');
      expect(found!['title'], 'renamed');

      expect(queue.enqueued, hasLength(1));
      expect(queue.enqueued.single.method, 'PUT');
      expect(queue.enqueued.single.path, 'todos/1');
      expect(queue.enqueued.single.data, {'title': 'renamed'});
    });

    test(
      'destroy deletes the local row and enqueues a DELETE with null data',
      () async {
        final repo = await buildRepo();
        await repo.store({'id': '1', 'title': 'temp'});
        queue.enqueued.clear();

        await repo.destroy('1');

        expect(await table.find('1'), isNull);
        expect(queue.enqueued, hasLength(1));
        expect(queue.enqueued.single.method, 'DELETE');
        expect(queue.enqueued.single.path, 'todos/1');
        expect(queue.enqueued.single.data, isNull);
      },
    );

    test('a write triggers a flush when already online', () async {
      final repo = await buildRepo(online: true);
      await repo.store({'id': '1', 'title': 'x'});
      await pumpEventQueue();
      expect(queue.flushCalls, greaterThan(0));
    });

    test(
      'a write does NOT trigger a flush when offline, but is still enqueued',
      () async {
        final repo = await buildRepo(online: false);
        await repo.store({'id': '1', 'title': 'x'});
        await pumpEventQueue();
        expect(queue.flushCalls, 0);
        expect(queue.enqueued, hasLength(1));
      },
    );

    test('show throws StateError when the row is absent', () async {
      final repo = await buildRepo();
      await expectLater(repo.show('missing'), throwsA(isA<StateError>()));
    });

    test('show returns the row when present', () async {
      final repo = await buildRepo();
      await repo.store({'id': '1', 'title': 'here'});
      final shown = await repo.show('1');
      expect(shown['title'], 'here');
    });

    test('store makes a UUID for a record without an id', () async {
      final repo = await buildRepo();
      final created = await repo.store({'title': 'no id'});

      final id = created['id'] as String;
      expect(
        id,
        matches(
          r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-'
          r'[0-9a-f]{12}$',
        ),
      );
      expect((queue.enqueued.single.data as Map)['id'], id);
      expect((await repo.store({'title': 'other'}))['id'], isNot(id));
    });

    test('a failed enqueue rolls back the optimistic local store', () async {
      final repo = await buildRepo();
      queue.failEnqueue = true;
      await expectLater(
        repo.store({'id': '1', 'title': 'rollback me'}),
        throwsA(isA<Exception>()),
      );
      // The optimistic local row must have been undone.
      expect(await table.find('1'), isNull);
    });

    test('a failed enqueue restores what the write changed', () async {
      final repo = await buildRepo();
      await db.customStatement('ALTER TABLE todos ADD COLUMN note TEXT');
      await db.customStatement(
        'CREATE TABLE lines (parent TEXT REFERENCES todos(id) '
        'ON DELETE CASCADE)',
      );
      // toMap drops "note", a column that only this device has.
      final repository = OfflineFirstRepository<_Row, String>(
        table: DbTable(
          db: db,
          table: 'todos',
          fromMap: (row) => {'id': row['id'], 'title': row['title']},
          toMap: (model) => model,
        ),
        queue: queue,
        connectivity: repo.connectivity,
        endpoint: 'todos',
      );
      await db.customStatement(
        "INSERT INTO todos VALUES ('1', 'Before', 'local')",
      );
      await db.customStatement("INSERT INTO lines VALUES ('1')");
      queue.failEnqueue = true;

      Future<void> expectRestored({bool children = true}) async {
        final row = (await table.find('1'))!;
        expect(row, {'id': '1', 'title': 'Before', 'note': 'local'});
        if (children) {
          expect(
            await db.customSelect('SELECT * FROM lines').get(),
            hasLength(1),
          );
        }
      }

      await expectLater(
        repository.store({'id': '1', 'title': 'Again'}),
        throwsException,
      );
      await expectRestored();
      await expectLater(
        repository.update('1', {'title': 'Changed'}),
        throwsException,
      );
      await expectRestored();
      await expectLater(repository.destroy('1'), throwsException);
      await expectRestored(children: false);
    });
  });
}

/// Records every [enqueue]d [OfflineRequest] and counts [flush] calls
/// without ever touching a real API — [flush] never delegates to
/// `super.flush()`, so these tests never attempt a real network call.
class _RecordingQueue extends OfflineRequestQueue {
  final List<OfflineRequest> enqueued = [];
  int flushCalls = 0;
  bool failEnqueue = false;

  _RecordingQueue({required super.storage, required super.api});

  @override
  Future<void> enqueue(OfflineRequest request) async {
    if (failEnqueue) {
      throw Exception('enqueue failed');
    }
    enqueued.add(request);
    await super.enqueue(request);
  }

  @override
  Future<void> flush() async {
    flushCalls += 1;
  }
}
