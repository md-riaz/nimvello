import 'package:drift/drift.dart';

import '../sql_database.dart';
import 'conflict_algorithm.dart';
import 'query_builder.dart';
import 'sql_identifier.dart';
import 'upsert_sql.dart';

/// A single Eloquent-style table binding: maps rows in [table] to/from a
/// model type [T] keyed by [ID], via [fromMap] / [toMap].
///
/// [ID] follows the same convention as `Repository<T, ID>` — `int` for
/// autoincrement rowid tables, `String` for tables keyed by a caller-supplied
/// id (e.g. a UUID). [insert] adapts to both: if `data[primaryKey]` is
/// already present it's returned as-is (the `String` case), otherwise the
/// sqlite-assigned rowid is returned (the `int` autoincrement case).
///
/// Writes that change rows call `db.notifyUpdates({TableUpdate(table)})`, which
/// drives [watchAll] / [watchQuery] / [watchFind] (and any other listener on
/// `db.tableUpdates(...)`) to re-emit.
class DbTable<T, ID> {
  final SqlDatabase db;
  final String table;
  final T Function(Map<String, dynamic> row) fromMap;
  final Map<String, dynamic> Function(T model) toMap;
  final String primaryKey;

  DbTable({
    required this.db,
    required this.table,
    required this.fromMap,
    required this.toMap,
    this.primaryKey = 'id',
  }) {
    validateSqlIdentifier(table, argumentName: 'table');
    validateSqlIdentifier(primaryKey, argumentName: 'primaryKey');
  }

  /// The primary key column, qualified and quoted: SQLite reads a quoted name
  /// that no column has as a string, except when it names its table.
  String get _key => '"$table"."$primaryKey"';

  /// A fresh, unfiltered fluent [QueryBuilder] over [table].
  QueryBuilder query() => QueryBuilder(table);

  /// Every row in [table], mapped to [T].
  Future<List<T>> all() async {
    final rows = await query().get(db);
    return rows.map(fromMap).toList();
  }

  /// Looks up a single row by its primary key, or `null` if none exists.
  Future<T?> find(ID id) async {
    final row = await query().where(primaryKey, id).first(db);
    return row == null ? null : fromMap(row);
  }

  /// Convenience over [query]: every row where [column] equals [value],
  /// mapped to [T].
  Future<List<T>> where(String column, Object? value) async {
    final rows = await query().where(column, value).get(db);
    return rows.map(fromMap).toList();
  }

  /// Inserts a raw row and returns its id.
  ///
  /// Defaults to [ConflictAlgorithm.replace], so re-inserting an existing
  /// primary key (e.g. a client-generated id) replaces the row instead of
  /// throwing a unique-constraint error — convenient for upsert-shaped
  /// writes. Be aware that SQLite implements `REPLACE` as a `DELETE` of the
  /// conflicting row followed by an `INSERT`: this can cascade `ON DELETE`
  /// foreign key actions, and any column not present in [data] reverts to
  /// its table default rather than keeping its previous value. Pass a
  /// different [conflictAlgorithm] (e.g. [ConflictAlgorithm.abort], the
  /// SQLite default) when that data loss / cascade risk isn't acceptable
  /// for a given write, or [upsert] to update the row in place.
  ///
  /// Id resolution: if [data] already has a value for [primaryKey] (the
  /// caller-supplied id case, typically a `String` UUID), that value is
  /// returned as-is. Otherwise the write hands back the raw SQLite rowid
  /// (always an `int`). If [ID] is `int`, that rowid *is* the id and is
  /// returned directly. If [ID] is some other type (e.g. a `String`
  /// primary key populated by a SQL-side default rather than by the
  /// caller), the raw rowid is not a valid [ID] on its own, so the row is
  /// read back by `rowid` to recover the real primary key value; if that
  /// still isn't an [ID], a [StateError] is thrown rather than silently
  /// returning the wrong type.
  Future<ID> insert(
    Map<String, dynamic> data, {
    ConflictAlgorithm conflictAlgorithm = ConflictAlgorithm.replace,
  }) async {
    final columns = data.keys.toList();
    for (final column in columns) {
      validateSqlIdentifier(column, argumentName: 'column');
    }
    final placeholders = List.filled(columns.length, '?').join(', ');
    final sql =
        'INSERT ${conflictAlgorithm.sqlClause} INTO "$table" '
        '(${columns.join(', ')}) VALUES ($placeholders)';

    final rowId = await db.customInsert(
      sql,
      variables: columns.map((c) => Variable<Object>(data[c])).toList(),
    );
    db.notifyUpdates({TableUpdate(table, kind: UpdateKind.insert)});

    final providedId = data[primaryKey];
    if (providedId != null) {
      return providedId as ID;
    }
    if (rowId is ID) {
      return rowId as ID;
    }
    final rows = await db
        .customSelect(
          'SELECT * FROM "$table" WHERE rowid = ?',
          variables: [Variable<Object>(rowId)],
        )
        .get();
    if (rows.isEmpty) {
      throw StateError(
        'Insert into "$table" succeeded (rowid $rowId) but no row could be '
        'read back by that rowid to resolve its "$primaryKey" value.',
      );
    }
    final resolvedId = rows.first.data[primaryKey];
    if (resolvedId is ID) {
      return resolvedId;
    }
    throw StateError(
      'Insert into "$table" produced a "$primaryKey" value of type '
      '${resolvedId.runtimeType} (rowid $rowId), which is not a valid $ID. '
      'Either supply "$primaryKey" explicitly in the inserted data, or '
      'ensure the table\'s primary key type matches $ID.',
    );
  }

  /// Inserts [data] and returns the newly created model, read back from the
  /// database so DB-computed defaults (e.g. an autoincrement id) are
  /// reflected. See [insert] for [conflictAlgorithm] semantics and id
  /// resolution.
  Future<T> create(
    Map<String, dynamic> data, {
    ConflictAlgorithm conflictAlgorithm = ConflictAlgorithm.replace,
  }) async {
    final id = await insert(data, conflictAlgorithm: conflictAlgorithm);
    final model = await find(id);
    if (model == null) {
      throw StateError(
        'Insert into "$table" did not produce a readable row for id $id.',
      );
    }
    return model;
  }

  /// Inserts [data], or updates the row that has its primary key. Columns that
  /// aren't in [data] keep their value, and no `ON DELETE` action runs. A row
  /// that conflicts on another unique column is replaced.
  ///
  /// [primaryKey] must be the table's primary key or a unique column.
  Future<void> upsert(Map<String, dynamic> data) async {
    final columns = data.keys.toList();
    for (final column in columns) {
      validateSqlIdentifier(column, argumentName: 'column');
    }
    await db.transaction(() async {
      for (final (sql, args) in upsertStatements(table, primaryKey, data)) {
        await db.customStatement(sql, args);
      }
    });
    db.notifyUpdates({TableUpdate(table)});
  }

  /// Makes the table hold [rows] and nothing else, in one transaction that
  /// watchers see as one change. Rows whose primary key, as text, is in [keep]
  /// are neither changed nor deleted.
  Future<void> replaceAll(
    Iterable<Map<String, dynamic>> rows, {
    Set<String> keep = const {},
  }) {
    final byId = {for (final row in rows) '${row[primaryKey]}': row};
    for (final column in {for (final row in byId.values) ...row.keys}) {
      validateSqlIdentifier(column, argumentName: 'column');
    }
    return db.transaction(() async {
      final old = await query().get(db);
      await db.batch((batch) {
        final updates = {TableUpdate(table)};
        for (final row in old) {
          final id = row[primaryKey];
          if (byId.containsKey('$id') || keep.contains('$id')) continue;
          batch.customStatement('DELETE FROM "$table" WHERE $_key = ?', [
            id,
          ], updates);
        }
        for (final MapEntry(key: id, value: row) in byId.entries) {
          if (keep.contains(id)) continue;
          for (final (sql, args) in upsertStatements(table, primaryKey, row)) {
            batch.customStatement(sql, args, updates);
          }
        }
      });
    });
  }

  /// Updates the row identified by [id] with [data]. Returns the number of
  /// rows affected (`0` or `1`).
  Future<int> update(ID id, Map<String, dynamic> data) async {
    final columns = data.keys.toList();
    for (final column in columns) {
      validateSqlIdentifier(column, argumentName: 'column');
    }
    final setClause = columns.map((c) => '$c = ?').join(', ');
    final sql = 'UPDATE "$table" SET $setClause WHERE $_key = ?';
    final variables = [
      ...columns.map((c) => Variable<Object>(data[c])),
      Variable<Object>(id),
    ];

    final affected = await db.customUpdate(
      sql,
      variables: variables,
      updateKind: UpdateKind.update,
    );
    if (affected > 0) {
      db.notifyUpdates({TableUpdate(table, kind: UpdateKind.update)});
    }
    return affected;
  }

  /// Deletes the row identified by [id]. Returns the number of rows affected
  /// (`0` or `1`).
  Future<int> delete(ID id) => _deleteRows(
    'DELETE FROM "$table" WHERE $_key = ?',
    [Variable<Object>(id)],
  );

  /// Deletes every row in [table] and returns the number of rows deleted.
  Future<int> deleteAll() {
    return _deleteRows('DELETE FROM "$table"');
  }

  /// Deletes rows where [column] equals [value] and returns the number deleted.
  /// A `null` value matches SQL `NULL`.
  Future<int> deleteWhere(String column, Object? value) {
    validateSqlIdentifier(column, argumentName: 'column');
    final sql = 'DELETE FROM "$table" WHERE "$table"."$column"';
    if (value == null) {
      return _deleteRows('$sql IS NULL');
    }
    return _deleteRows('$sql = ?', [Variable<Object>(value)]);
  }

  Future<int> _deleteRows(
    String sql, [
    List<Variable> variables = const [],
  ]) async {
    final affected = await db.customUpdate(
      sql,
      variables: variables,
      updateKind: UpdateKind.delete,
    );
    if (affected > 0) {
      db.notifyUpdates({TableUpdate(table, kind: UpdateKind.delete)});
    }
    return affected;
  }

  /// The number of rows in [table].
  Future<int> count() => query().count(db);

  /// A reactive version of [all]: emits the current rows immediately, then
  /// re-emits every time [table] changes.
  Stream<List<T>> watchAll() => watchQuery(query());

  /// A reactive version of running [queryBuilder] via [QueryBuilder.get]:
  /// emits the current matching rows immediately, then re-emits every time
  /// [table] changes. This is the Dexie-`liveQuery`-style entry point for
  /// arbitrary filters -- build a [QueryBuilder] with [query] and pass it
  /// here instead of calling [QueryBuilder.get].
  Stream<List<T>> watchQuery(QueryBuilder queryBuilder) {
    return queryBuilder.watch(db).map((rows) => rows.map(fromMap).toList());
  }

  /// A reactive version of [find]: emits the current row (or `null`)
  /// immediately, then re-emits every time [table] changes.
  Stream<T?> watchFind(ID id) {
    return query().where(primaryKey, id).limit(1).watch(db).map((rows) {
      return rows.isEmpty ? null : fromMap(rows.first);
    });
  }
}
