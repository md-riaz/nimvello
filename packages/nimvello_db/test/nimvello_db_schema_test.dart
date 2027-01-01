import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nimvello/nimvello.dart';
import 'package:nimvello_db/nimvello_db.dart';

void main() {
  setUp(() {
    Get.testMode = true;
  });

  tearDown(() {
    Get.reset();
  });

  group('DbSchema', () {
    test('has expected defaults', () {
      const schema = DbSchema();
      expect(schema.databaseName, 'app.db');
      expect(schema.version, 1);
      expect(schema.migrations, isEmpty);
      expect(schema.clearOnLogout, isEmpty);
    });

    test('preserves provided configuration', () {
      final migrations = [_CreateTodosMigration()];
      final schema = DbSchema(
        databaseName: 'notes.db',
        version: 3,
        migrations: migrations,
        clearOnLogout: const ['todos', 'sessions'],
      );

      expect(schema.databaseName, 'notes.db');
      expect(schema.version, 3);
      expect(schema.migrations, same(migrations));
      expect(schema.clearOnLogout, ['todos', 'sessions']);
    });

    test('derives version 1 for an empty migration list', () {
      expect(DbSchema.fromMigrations(migrations: []).version, 1);
    });

    test('rejects duplicate versions when deriving a schema', () {
      expect(
        () => DbSchema.fromMigrations(
          migrations: [_CreateTodosMigration(), _CreateTodosMigration()],
        ),
        throwsArgumentError,
      );
    });
  });

  group('AppDatabase.inMemory', () {
    test('opens, runs migrations, and supports reading and writing', () async {
      final migrations = [
        _AddDoneColumnMigration(version: 7),
        _CreateTodosMigration(),
      ];
      final schema = DbSchema.fromMigrations(
        databaseName: 'test.db',
        migrations: migrations,
      );
      migrations.clear();

      final database = await AppDatabase.inMemory(schema).open();
      addTearDown(database.close);

      final versionRows = await database.db
          .customSelect('PRAGMA user_version')
          .get();
      expect(versionRows.single.read<int>('user_version'), 7);

      await database.db.customStatement(
        'INSERT INTO todos (title, done) VALUES (?, ?)',
        ['Write schema tests', 1],
      );

      final rows = await database.db
          .customSelect('SELECT title, done FROM todos')
          .get();
      expect(rows, hasLength(1));
      expect(rows.single.read<String>('title'), 'Write schema tests');
      expect(rows.single.read<int>('done'), 1);
    });
  });

  group('NimvelloDbPlugin.fromSchema', () {
    test('registers database from schema and clears clearOnLogout tables on logout', () async {
      const config = NimvelloConfig(
        appName: 'Test',
        apiBaseUrl: 'https://example.test',
      );
      final context = NimvelloContext(config);
      final lifecycle = LifecycleRegistry();
      Get.put<LifecycleRegistry>(lifecycle);

      final schema = DbSchema.fromMigrations(
        databaseName: 'plugin_test.db',
        migrations: [_CreateTodosMigration(), _AddDoneColumnMigration()],
        clearOnLogout: const ['todos'],
      );

      var onLogoutCalled = false;
      final plugin = NimvelloDbPlugin.fromSchema(
        schema,
        executor: NativeDatabase.memory(),
        onLogout: (db) async {
          onLogoutCalled = true;
        },
      );

      expect(plugin.databaseName, 'plugin_test.db');
      expect(plugin.version, 2);
      expect(plugin.migrations, hasLength(2));
      expect(plugin.clearOnLogout, ['todos']);

      await plugin.register(context);

      final db = NimvelloDb.instance;
      addTearDown(db.close);

      await db.db.customStatement(
        'INSERT INTO todos (title, done) VALUES (?, ?)',
        ['Ephemeral item', 0],
      );
      expect(
        await db.db.customSelect('SELECT * FROM todos').get(),
        hasLength(1),
      );

      await lifecycle.cleanup().beforeLogout();

      expect(onLogoutCalled, isTrue);
      expect(await db.db.customSelect('SELECT * FROM todos').get(), isEmpty);
    });
  });
}

class _CreateTodosMigration extends DbMigration {
  @override
  int get version => 1;

  @override
  Future<void> up(DbMigrationContext db) async {
    await db.execute(
      'CREATE TABLE todos (id INTEGER PRIMARY KEY AUTOINCREMENT, title TEXT NOT NULL)',
    );
  }
}

class _AddDoneColumnMigration extends DbMigration {
  @override
  final int version;

  _AddDoneColumnMigration({this.version = 2});

  @override
  Future<void> up(DbMigrationContext db) async {
    await db.execute(
      'ALTER TABLE todos ADD COLUMN done INTEGER NOT NULL DEFAULT 0',
    );
  }
}
