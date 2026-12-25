import 'package:drift/native.dart';
import 'package:get/get.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nimvello_core/nimvello_core.dart';
import 'package:nimvello_db/nimvello_db.dart';

void main() {
  tearDown(Get.reset);

  NimvelloContext context() => const NimvelloContext(null);

  test('register leaves the database closed until the first query', () async {
    final migration = _Migration();
    await NimvelloDbPlugin(
      executor: NativeDatabase.memory(),
      migrations: [migration],
    ).register(context());

    expect(migration.runs, 0);
    final rows = await Get.find<AppDatabase>().db
        .customSelect('SELECT * FROM notes')
        .get();
    expect(rows, isEmpty);
    expect(migration.runs, 1);
    await Get.find<AppDatabase>().close();
  });

  test('eagerOpen migrates during register', () async {
    final migration = _Migration();
    await NimvelloDbPlugin(
      eagerOpen: true,
      executor: NativeDatabase.memory(),
      migrations: [migration],
    ).register(context());

    expect(migration.runs, 1);
    await Get.find<AppDatabase>().close();
  });

  test('a failed migration fails every query, not the register', () async {
    await NimvelloDbPlugin(
      executor: NativeDatabase.memory(),
      migrations: [_Migration(fails: true)],
    ).register(context());
    final db = Get.find<AppDatabase>().db;

    for (var i = 0; i < 2; i++) {
      await expectLater(
        db.customSelect('SELECT 1').get(),
        throwsA(isA<StateError>()),
      );
    }
  });
}

class _Migration extends DbMigration {
  _Migration({this.fails = false});

  final bool fails;
  int runs = 0;

  @override
  int get version => 1;

  @override
  Future<void> up(DbMigrationContext context) async {
    runs++;
    if (fails) throw StateError('broken migration');
    await context.execute('CREATE TABLE notes (id INTEGER PRIMARY KEY)');
  }

  @override
  Future<void> down(DbMigrationContext context) async {}
}
