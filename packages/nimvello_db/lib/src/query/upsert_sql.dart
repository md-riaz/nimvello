/// An insert of [columns] into [table] that updates the row with the same
/// [primaryKey] in place. Unlike `INSERT OR REPLACE`, it doesn't delete that
/// row, so its other columns stay and no `ON DELETE` action runs.
///
/// A conflict on another unique column still replaces the row that has it.
/// All names must be valid identifiers.
String upsertSql(String table, String primaryKey, List<String> columns) {
  final changes = [
    for (final column in columns)
      if (column != primaryKey) '$column = excluded.$column',
  ];
  return 'INSERT OR REPLACE INTO "$table" (${columns.join(', ')}) '
      'VALUES (${List.filled(columns.length, '?').join(', ')}) '
      'ON CONFLICT("$primaryKey") DO '
      '${changes.isEmpty ? 'NOTHING' : 'UPDATE SET ${changes.join(', ')}'}';
}
