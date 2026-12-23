import 'package:nimvello_db/nimvello_db.dart';

class CreateExpensesMigration extends DbMigration {
  @override
  int get version => 2;

  @override
  Future<void> up(DbMigrationContext context) async {
    await context.execute('''
      CREATE TABLE expenses (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        amount NUMERIC NOT NULL,
        spent_on TEXT
      )
    ''');
  }
}
