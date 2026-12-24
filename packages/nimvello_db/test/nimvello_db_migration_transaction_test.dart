import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nimvello_db/nimvello_db.dart';
import 'package:path/path.dart' as p;

/// Every test uses a file database opened with the default executor, which runs
/// SQLite in a background isolate, and closes it between launches.
void main() {
  late Directory dir;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('nimvello_db_migration_tx');
  });

  tearDown(() => dir.delete(recursive: true));

  AppDatabase database(int version, List<DbMigration> migrations) =>
      AppDatabase(
        databaseName: p.join(dir.path, 'app.db'),
        version: version,
        migrations: migrations,
      );

  /// Reads the file as it is now, without running any migration.
  Future<({int version, List<String> schema})> inspect() async {
    final stored = await _storedVersion(p.join(dir.path, 'app.db'));
    final db = await database(stored == 0 ? 1 : stored, const []).open();
    final rows = await db.db
        .customSelect(
          'SELECT m.name || \'.\' || c.name AS col FROM sqlite_master m, '
          'pragma_table_info(m.name) c WHERE m.type = \'table\' ORDER BY col',
        )
        .get();
    await db.close();
    return (
      version: stored,
      schema: [for (final row in rows) row.data['col'] as String],
    );
  }

  test('a failed upgrade step leaves no column and no new version', () async {
    final v1 = _Sql(1, ['CREATE TABLE notes (id INTEGER)']);
    await (await database(1, [v1]).open()).close();

    const addColumn = 'ALTER TABLE notes ADD COLUMN body TEXT';
    final broken = _Sql(2, [addColumn, 'THIS IS NOT SQL']);
    await expectLater(database(2, [v1, broken]).open(), throwsA(anything));

    final after = await inspect();
    expect(after.version, 1);
    expect(after.schema, ['notes.id']);

    await (await database(2, [
      v1,
      _Sql(2, [addColumn]),
    ]).open()).close();
    final fixed = await inspect();
    expect(fixed.version, 2);
    expect(fixed.schema, ['notes.body', 'notes.id']);
  });

  test('an upgrade resumes after the last completed step', () async {
    final v1 = _Sql(1, ['CREATE TABLE notes (id INTEGER)']);
    await (await database(1, [v1]).open()).close();

    final v2 = _Sql(2, ['ALTER TABLE notes ADD COLUMN a TEXT']);
    final broken = _Sql(3, [
      'ALTER TABLE notes ADD COLUMN b TEXT',
      'THIS IS NOT SQL',
    ]);
    await expectLater(database(3, [v1, v2, broken]).open(), throwsA(anything));

    final after = await inspect();
    expect(after.version, 2);
    expect(after.schema, ['notes.a', 'notes.id']);
    expect(v2.upRuns, 1);

    final v3 = _Sql(3, ['ALTER TABLE notes ADD COLUMN b TEXT']);
    await (await database(3, [v1, v2, v3]).open()).close();
    expect(v2.upRuns, 1);
    expect(v3.upRuns, 1);
    expect((await inspect()).version, 3);
  });

  test('a failed first launch leaves an empty database', () async {
    final v1 = _Sql(1, ['CREATE TABLE notes (id INTEGER)']);
    await expectLater(
      database(2, [
        v1,
        _Sql(2, ['THIS IS NOT SQL']),
      ]).open(),
      throwsA(anything),
    );

    final after = await inspect();
    expect(after.version, 0);
    expect(after.schema, isEmpty);

    await (await database(2, [v1]).open()).close();
    expect((await inspect()).version, 2);
  });

  test('a downgrade resumes after the last completed step', () async {
    final v1 = _Sql(1, ['CREATE TABLE notes (id INTEGER)']);
    final v2 = _Sql(
      2,
      ['ALTER TABLE notes ADD COLUMN a TEXT'],
      downSql: ['ALTER TABLE notes DROP COLUMN a', 'THIS IS NOT SQL'],
    );
    final v3 = _Sql(
      3,
      ['ALTER TABLE notes ADD COLUMN b TEXT'],
      downSql: ['ALTER TABLE notes DROP COLUMN b'],
    );
    await (await database(3, [v1, v2, v3]).open()).close();

    await expectLater(database(1, [v1, v2, v3]).open(), throwsA(anything));

    final after = await inspect();
    expect(after.version, 2);
    expect(after.schema, ['notes.a', 'notes.id']);
    expect(v3.downRuns, 1);

    final fixed = _Sql(
      2,
      const [],
      downSql: ['ALTER TABLE notes DROP COLUMN a'],
    );
    await (await database(1, [v1, fixed, v3]).open()).close();
    expect(v3.downRuns, 1);
    final done = await inspect();
    expect(done.version, 1);
    expect(done.schema, ['notes.id']);
  });

  test('a non-transactional migration can run VACUUM', () async {
    final v1 = _Sql(1, ['CREATE TABLE notes (id INTEGER)']);
    await (await database(1, [v1]).open()).close();

    final vacuum = _Sql(2, ['VACUUM'], transactional: false);
    await (await database(2, [v1, vacuum]).open()).close();

    expect(vacuum.upRuns, 1);
    expect((await inspect()).version, 2);
  });

  test('VACUUM fails in a transactional migration', () async {
    await (await database(1, const []).open()).close();

    await expectLater(
      database(2, [
        _Sql(2, ['VACUUM']),
      ]).open(),
      throwsA(anything),
    );
  });

  test('a first launch with a non-transactional step resumes after what was '
      'committed', () async {
    final v1 = _Sql(1, ['CREATE TABLE notes (id INTEGER)']);
    final vacuum = _Sql(2, ['VACUUM'], transactional: false);
    final broken = _Sql(3, ['THIS IS NOT SQL']);
    await expectLater(
      database(3, [v1, vacuum, broken]).open(),
      throwsA(anything),
    );
    expect((await inspect()).version, 2);

    final v3 = _Sql(3, ['ALTER TABLE notes ADD COLUMN a TEXT']);
    await (await database(3, [v1, vacuum, v3]).open()).close();

    expect(v1.upRuns, 1);
    expect(vacuum.upRuns, 1);
    final done = await inspect();
    expect(done.version, 3);
    expect(done.schema, ['notes.a', 'notes.id']);
  });
}

/// `PRAGMA user_version` as stored in the database file header (bytes 60-63),
/// read directly so that reading it cannot change it.
Future<int> _storedVersion(String path) async {
  final bytes = await File(path).readAsBytes();
  if (bytes.length < 64) return 0;
  return bytes.buffer.asByteData().getUint32(60);
}

class _Sql extends DbMigration {
  _Sql(
    this.version,
    this.upSql, {
    this.downSql = const [],
    this.transactional = true,
  });

  @override
  final int version;

  @override
  final bool transactional;

  final List<String> upSql;
  final List<String> downSql;
  int upRuns = 0;
  int downRuns = 0;

  @override
  Future<void> up(DbMigrationContext context) async {
    upRuns++;
    for (final sql in upSql) {
      await context.execute(sql);
    }
  }

  @override
  Future<void> down(DbMigrationContext context) async {
    downRuns++;
    for (final sql in downSql) {
      await context.execute(sql);
    }
  }
}
