/// Statements that insert [row] into [table], or update the row with the same
/// [primaryKey] in place. Unlike `INSERT OR REPLACE` alone, they don't delete
/// that row, so its other columns stay and no `ON DELETE` action runs.
///
/// A conflict on another unique column still replaces the row that has it.
/// Run them in one transaction. All names must be valid identifiers.
List<(String, List<Object?>)> upsertStatements(
  String table,
  String primaryKey,
  Map<String, dynamic> row,
) {
  final columns = row.keys.toList();
  final values = row.values.toList();
  final changed = [
    for (final column in columns)
      if (column != primaryKey) column,
  ];
  final insert =
      'INSERT OR REPLACE INTO "$table" (${columns.join(', ')}) '
      'SELECT ${List.filled(columns.length, '?').join(', ')}';
  if (!row.containsKey(primaryKey)) return [(insert, values)];
  final id = row[primaryKey];
  return [
    if (changed.isNotEmpty)
      (
        'UPDATE OR REPLACE "$table" SET '
            '${changed.map((c) => '$c = ?').join(', ')} '
            'WHERE "$primaryKey" = ?',
        [for (final column in changed) row[column], id],
      ),
    (
      '$insert WHERE NOT EXISTS '
          '(SELECT 1 FROM "$table" WHERE "$primaryKey" = ?)',
      [...values, id],
    ),
  ];
}
