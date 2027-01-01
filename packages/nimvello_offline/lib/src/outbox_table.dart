import 'dart:convert';

import 'package:drift/drift.dart' show TableUpdate, Variable;
import 'package:nimvello_db/nimvello_db.dart';

import 'outbox_entry.dart';

/// The `nimvello_outbox` table of one database.
///
/// Every query takes the id of the signed-in user, or `null` for a guest, and
/// only sees the rows of that user and those of guests.
class OutboxTable {
  OutboxTable(this.db);

  static const name = 'nimvello_outbox';
  static const _visible = '(owner IS NULL OR owner = ?)';

  final SqlDatabase db;

  Future<void> create() async {
    await db.customStatement(
      'CREATE TABLE IF NOT EXISTS $name ('
      'id TEXT PRIMARY KEY, '
      'seq INTEGER NOT NULL, '
      'owner TEXT, '
      'record TEXT, '
      'method TEXT NOT NULL, '
      'path TEXT NOT NULL, '
      'body TEXT, '
      'user_scoped INTEGER NOT NULL, '
      'state TEXT NOT NULL, '
      'failure TEXT, '
      'created_at INTEGER NOT NULL)',
    );
    // [next] walks by seq and looks for a failed row of the same record.
    await db.customStatement(
      'CREATE INDEX IF NOT EXISTS ${name}_seq ON $name (seq)',
    );
    await db.customStatement(
      'CREATE INDEX IF NOT EXISTS ${name}_record '
      'ON $name (record, state, seq)',
    );
  }

  /// Adds a pending row behind all others. A row with [id] stays as it is.
  /// [body] is JSON already.
  Future<void> insert({
    required String id,
    required String? owner,
    required OutboxOp op,
    required String? body,
    required DateTime createdAt,
  }) => _write(
    'INSERT OR IGNORE INTO $name (id, seq, owner, record, method, path, body, '
    'user_scoped, state, created_at) VALUES (?, '
    '(SELECT COALESCE(MAX(seq), 0) + 1 FROM $name), ?, ?, ?, ?, ?, ?, ?, ?)',
    [
      id,
      owner,
      op.record,
      op.method,
      op.path,
      body,
      op.userScoped ? 1 : 0,
      OutboxState.pending.name,
      createdAt.millisecondsSinceEpoch,
    ],
  );

  /// The rows that [owner] sees, oldest first.
  Future<List<OutboxEntry>> entries(String? owner, {OutboxState? state}) =>
      _select(
        'SELECT * FROM $name WHERE $_visible'
        '${state == null ? '' : ' AND state = ?'} ORDER BY seq',
        [owner, if (state != null) state.name],
      );

  /// The oldest pending row that no refused write of its record holds back.
  Future<OutboxEntry?> next(String? owner) async {
    final rows = await _select(
      'SELECT * FROM $name AS o WHERE $_visible AND state = ? AND NOT EXISTS ('
      'SELECT 1 FROM $name AS f WHERE f.record = o.record AND f.seq < o.seq '
      'AND f.state = ? AND (f.owner IS NULL OR f.owner = ?)) '
      'ORDER BY seq LIMIT 1',
      [owner, OutboxState.pending.name, OutboxState.failed.name, owner],
    );
    return rows.firstOrNull;
  }

  Future<void> markFailed(String id, OutboxFailure failure) =>
      _write('UPDATE $name SET state = ?, failure = ? WHERE id = ?', [
        OutboxState.failed.name,
        jsonEncode({
          'status': failure.status,
          'message': failure.message,
          'errors': failure.errors,
        }),
        id,
      ]);

  Future<void> markPending(String id, String? owner) => _write(
    'UPDATE $name SET state = ?, failure = NULL WHERE id = ? AND $_visible',
    [OutboxState.pending.name, id, owner],
  );

  Future<void> delete(String id) =>
      _write('DELETE FROM $name WHERE id = ?', [id]);

  Future<void> discard(String id, String? owner) =>
      _write('DELETE FROM $name WHERE id = ? AND $_visible', [id, owner]);

  /// Deletes the rows of every user but [keep]. Rows of guests stay.
  Future<void> deleteOwned({String? keep}) => _write(
    'DELETE FROM $name WHERE owner IS NOT NULL'
    '${keep == null ? '' : ' AND owner != ?'}',
    [?keep],
  );

  Future<void> _write(String sql, List<Object?> args) async {
    await db.customStatement(sql, args);
    db.notifyUpdates({const TableUpdate(name)});
  }

  Future<List<OutboxEntry>> _select(String sql, List<Object?> args) async {
    final rows = await db
        .customSelect(
          sql,
          variables: [for (final arg in args) Variable<Object>(arg)],
        )
        .get();
    return [for (final row in rows) _entry(row.data)];
  }

  OutboxEntry _entry(Map<String, Object?> row) {
    final body = row['body'] as String?;
    final failure = row['failure'] as String?;
    return OutboxEntry(
      id: row['id']! as String,
      op: OutboxOp(
        row['method']! as String,
        row['path']! as String,
        body: body == null ? null : jsonDecode(body),
        record: row['record'] as String?,
        userScoped: row['user_scoped'] != 0,
      ),
      state: OutboxState.values.byName(row['state']! as String),
      failure: failure == null ? null : _failure(jsonDecode(failure)),
      createdAt: DateTime.fromMillisecondsSinceEpoch(row['created_at']! as int),
    );
  }

  OutboxFailure _failure(Object? json) {
    final map = json! as Map<String, dynamic>;
    return OutboxFailure(
      status: map['status'] as int?,
      message: map['message'] as String,
      errors: {
        for (final MapEntry(:key, :value)
            in (map['errors'] as Map<String, dynamic>).entries)
          key: [...(value as List).cast<String>()],
      },
    );
  }
}
