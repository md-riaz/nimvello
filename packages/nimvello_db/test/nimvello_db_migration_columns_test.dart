import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nimvello_db/nimvello_db.dart';
import 'package:path/path.dart' as p;

/// Runs the helpers inside upgrades of a file database opened with the default
/// executor, which runs SQLite in a background isolate.
void main() {
  late Directory dir;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('nimvello_db_columns');
  });

  tearDown(() => dir.delete(recursive: true));

  /// Creates a `notes` table with one row, then runs [upgrade] as version 2.
  Future<AppDatabase> upgraded(
    Future<void> Function(DbMigrationContext context) upgrade,
  ) async {
    AppDatabase database(int version) => AppDatabase(
      databaseName: p.join(dir.path, 'app.db'),
      version: version,
      migrations: [
        _Step(1, (context) async {
          await context.execute(
            'CREATE TABLE notes (Id INTEGER, size AS (id * 2))',
          );
          await context.execute('INSERT INTO notes (id) VALUES (7)');
        }),
        _Step(2, upgrade),
      ],
    );

    await (await database(1).open()).close();
    final db = await database(2).open();
    addTearDown(db.close);
    return db;
  }

  test('hasColumn finds columns and ignores case', () async {
    final found = <String, bool>{};
    await upgraded((context) async {
      for (final (table, column) in [
        ('notes', 'Id'),
        ('NOTES', 'iD'),
        ('notes', 'size'),
        ('notes', 'body'),
        ('missing', 'id'),
      ]) {
        found['$table.$column'] = await context.hasColumn(table, column);
      }
    });

    expect(found, {
      'notes.Id': true,
      'NOTES.iD': true,
      'notes.size': true,
      'notes.body': false,
      'missing.id': false,
    });
  });

  test('addColumnIfMissing can run twice and keeps the data', () async {
    final db = await upgraded((context) async {
      for (var run = 0; run < 2; run++) {
        await context.addColumnIfMissing(
          'notes',
          'body',
          "TEXT NOT NULL DEFAULT 'empty'",
        );
      }
      await context.addColumnIfMissing('notes', 'ID', 'INTEGER');
      await context.addColumnIfMissing('notes', 'SIZE', 'INTEGER');
      await context.addColumnIfMissing('notes', 'order', 'INTEGER');
    });

    final row = await db.db.customSelect('SELECT * FROM notes').getSingle();
    expect(row.data, {'Id': 7, 'size': 14, 'body': 'empty', 'order': null});
  });

  test('an invalid identifier throws ArgumentError', () async {
    await upgraded((context) async {
      for (final (table, column) in [
        ('notes; DROP TABLE notes', 'body'),
        ('notes', 'body TEXT'),
      ]) {
        await expectLater(
          context.hasColumn(table, column),
          throwsArgumentError,
        );
        await expectLater(
          context.addColumnIfMissing(table, column, 'TEXT'),
          throwsArgumentError,
        );
      }
    });
  });
}

class _Step extends DbMigration {
  _Step(this.version, this._up);

  @override
  final int version;

  final Future<void> Function(DbMigrationContext context) _up;

  @override
  Future<void> up(DbMigrationContext context) => _up(context);
}
