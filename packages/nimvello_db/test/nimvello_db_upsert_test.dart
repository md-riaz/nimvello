import 'package:flutter_test/flutter_test.dart';
import 'package:nimvello_core/nimvello_core.dart';
import 'package:nimvello_db/nimvello_db.dart';

class _Schema extends DbMigration {
  @override
  int get version => 1;

  @override
  Future<void> up(DbMigrationContext context) async {
    await context.execute(
      'CREATE TABLE "order" (id TEXT PRIMARY KEY, title TEXT, '
      'note TEXT, slug TEXT UNIQUE)',
    );
    await context.execute(
      'CREATE TABLE lines (id TEXT PRIMARY KEY, parent TEXT REFERENCES '
      '"order"(id) ON DELETE CASCADE)',
    );
  }
}

class _Remote implements RemoteDataSource<Map<String, dynamic>, String> {
  @override
  Future<List<Map<String, dynamic>>> index() async => [
    {'id': 'a', 'title': 'From server'},
  ];

  @override
  Future<Map<String, dynamic>> show(String id) async => {
    'id': id,
    'title': 'Shown',
  };

  @override
  Future<Map<String, dynamic>> store(Map<String, dynamic> data) async => data;

  @override
  Future<Map<String, dynamic>> update(
    String id,
    Map<String, dynamic> data,
  ) async => data;

  @override
  Future<void> destroy(String id) async {}
}

void main() {
  late AppDatabase database;
  late DbTable<Map<String, dynamic>, String> table;

  DbTable<Map<String, dynamic>, String> tableNamed(
    String name, {
    String primaryKey = 'id',
  }) => DbTable(
    db: database.db,
    table: name,
    primaryKey: primaryKey,
    fromMap: (row) => row,
    toMap: (row) => row,
  );

  setUp(() async {
    database = AppDatabase.inMemory(
      DbSchema.fromMigrations(migrations: [_Schema()]),
    );
    await database.open();
    // "order" is a reserved word, so it only works when it is quoted.
    table = tableNamed('order');
    await table.db.customStatement(
      'INSERT INTO "order" VALUES (\'a\', \'Old\', \'local\', \'one\')',
    );
    await table.db.customStatement("INSERT INTO lines VALUES ('1', 'a')");
  });

  tearDown(() => database.close());

  test('only a column that is present with null is cleared', () async {
    await table.upsert({'id': 'a', 'title': 'New'});
    expect((await table.find('a'))!['note'], 'local');
    await table.upsert({'id': 'a', 'note': null});
    expect((await table.find('a'))!['note'], isNull);
    await table.replaceAll([
      {'id': 'a', 'title': null},
    ]);
    expect((await table.find('a'))!['title'], isNull);
  });

  /// The row kept its local-only column and its children.
  Future<void> expectUpdatedInPlace(String title) async {
    final row = (await table.find('a'))!;
    expect(row['title'], title);
    expect(row['note'], 'local');
    expect(await tableNamed('lines').count(), 1);
  }

  test('upsert updates a row in place', () async {
    await table.upsert({'id': 'a', 'title': 'New'});
    await expectUpdatedInPlace('New');
    await table.upsert({'id': 'b', 'title': 'Added'});
    await table.upsert({'id': 'b'});
    expect((await table.find('b'))!['title'], 'Added');
  });

  test('upsert still replaces a row that holds another unique value', () async {
    await table.upsert({'id': 'b', 'slug': 'one'});
    expect([for (final row in await table.all()) row['id']], ['b']);
  });

  test('upsert of an existing row takes over another row\'s value', () async {
    await table.upsert({'id': 'b', 'slug': 'two'});
    await table.upsert({'id': 'a', 'slug': 'two'});
    expect([for (final row in await table.all()) row['id']], ['a']);
    await expectUpdatedInPlace('Old');
  });

  test('replaceAll updates the rows that stay in place', () async {
    await table.replaceAll([
      {'id': 'a', 'title': 'Pulled'},
    ]);
    await expectUpdatedInPlace('Pulled');
  });

  test('a cache refresh updates rows in place', () async {
    final repository = CachedRepository(remote: _Remote(), cache: table);
    await repository.index();
    await expectUpdatedInPlace('From server');
    await repository.show('a');
    await expectUpdatedInPlace('Shown');
  });

  test('table and primary key names are validated', () {
    expect(() => tableNamed('a; DROP TABLE x'), throwsArgumentError);
    expect(
      () => tableNamed('lines', primaryKey: 'id = id OR 1'),
      throwsArgumentError,
    );
    expect(() => QueryBuilder('a b'), throwsArgumentError);
  });
}
