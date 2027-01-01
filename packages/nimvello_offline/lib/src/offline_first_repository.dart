import 'dart:typed_data';

import 'package:get/get.dart';
import 'package:nimvello_auth/nimvello_auth.dart';
import 'package:nimvello_core/nimvello_core.dart';
import 'package:nimvello_db/nimvello_db.dart';

import 'connectivity_service.dart';
import 'outbox.dart';
import 'outbox_entry.dart';
import 'uuid.dart';

/// A local-first, reactive [Repository] over a [DbTable]: reads
/// come straight from the local reactive store and writes are optimistic
/// (applied locally first, for an instantly-updating UI) and stored for the
/// server in [outbox], in the same transaction.
///
/// This is the Dexie-in-a-browser model applied to Nimvello:
///
/// 1. **Reads are reactive and local-first.** [table] — the local drift-
///    backed store from `nimvello_db` — is the source of truth for every read.
///    [watchAll] / [watchQuery] / [watchFind] return Streams that emit
///    immediately and re-emit on every local write, so UI bound to them
///    updates instantly and works fully offline. [index] / [show] are
///    one-shot equivalents that also satisfy [Repository].
/// 2. **Writes are optimistic-local plus outbox sync.** [store] / [update] /
///    [destroy] change [table] and add the request to [outbox] with one
///    [Outbox.commit], so that a local change is never without its request. The
///    server gets them over conventional Laravel resource routes rooted at
///    [endpoint]: create → `POST {endpoint}`, update → `PUT {endpoint}/{id}`,
///    delete → `DELETE {endpoint}/{id}`.
/// 3. **Ids are made on the device.** The server can't give one to a record that
///    is made offline. [store] adds a UUID when [ID] is `String` and the data
///    has no id. With another [ID], put the id in the data yourself.
/// 4. **[pull] brings the server's records.** It sends the waiting writes, then
///    makes [table] match `GET {endpoint}`. Call it when a list opens and on a
///    refresh. For live updates, write what a websocket brings into [table];
///    every open [watchAll] / [watchQuery] / [watchFind] stream shows it.
///
/// Contrast with `CachedRepository` (in `nimvello_db`): that repository
/// is **network-first**, read-through caching — reads always try the remote
/// API first and only fall back to the local cache when offline, and writes
/// go straight to the remote API with the cache updated best-effort
/// afterwards. [OfflineFirstRepository] inverts that: reads never touch
/// the network at all, and writes land locally before the network is even
/// attempted. Pick [CachedRepository] when the server should always win
/// when reachable; pick this class when the local store should always be
/// what the UI renders, network or not.
class OfflineFirstRepository<T, ID> implements Repository<T, ID> {
  final DbTable<T, ID> table;
  final Outbox outbox;
  final ConnectivityService connectivity;
  final String endpoint;

  /// [outbox] and [connectivity] default to those of `NimvelloOfflinePlugin`.
  /// [table] must be in the database of the outbox.
  OfflineFirstRepository({
    required this.table,
    required this.endpoint,
    Outbox? outbox,
    ConnectivityService? connectivity,
  }) : outbox = outbox ?? Get.find<Outbox>(),
       connectivity = connectivity ?? Get.find<ConnectivityService>();

  /// The [OutboxOp.record] of the record with [id].
  String record(ID id) => '${table.table}/$id';

  /// A reactive version of [index]: emits the current rows immediately, then
  /// re-emits every time [table] changes -- the primary way UI should
  /// consume this repository.
  Stream<List<T>> watchAll() => table.watchAll();

  /// A reactive version of running [query] via [table]: emits the current
  /// matching rows immediately, then re-emits every time [table] changes.
  Stream<List<T>> watchQuery(QueryBuilder query) => table.watchQuery(query);

  /// A reactive version of [show]: emits the current row (or `null`)
  /// immediately, then re-emits every time [table] changes.
  Stream<T?> watchFind(ID id) => table.watchFind(id);

  /// A fresh, unfiltered [QueryBuilder] over [table], for building a filter
  /// to pass to [watchQuery].
  QueryBuilder query() => table.query();

  /// The refused write of each record that has one, by the record's id as text,
  /// now and after every change. The writes that it holds back are not in it.
  Stream<Map<String, OutboxEntry>> watchRefused() {
    return outbox
        .watch(state: OutboxState.failed)
        .map((failed) => {for (final entry in failed) ?_idOf(entry.op): entry});
  }

  /// Gives up on the writes of the record with [id], see
  /// [Outbox.discardWhere], then [pull]s the server's version. A record whose
  /// create is among them never reached the server, so it is removed here, also
  /// without a connection.
  Future<void> discard(ID id) async {
    await outbox.open();
    await table.db.transaction(() async {
      final removed = await outbox.discardWhere((op) => _idOf(op) == '$id');
      if (removed.any(
        (entry) => entry.op.method == 'POST' && entry.op.path == endpoint,
      )) {
        await table.delete(id);
      }
    });
    await pull();
  }

  /// Sends the waiting writes, then makes [table] match the server: adds and
  /// updates the records of [fetch], and deletes the others. A record with a
  /// write in the outbox, waiting or refused, stays as it is here.
  ///
  /// Does nothing while offline, and waits for the first connectivity check to
  /// know that. Stops when the session ends. Throws when the request fails, so
  /// call it inside `run()`.
  Future<void> pull() async {
    await connectivity.checked();
    if (!connectivity.isOnline.value) return;
    final auth = outbox.auth;
    final session = auth?.session;
    if (session is Ending) return;
    final userId = auth?.userId;
    // The logout empties the table. An answer for its user must not refill it.
    bool sessionEnded() =>
        !identical(session, auth?.session) || userId != auth?.userId;

    await outbox.flush();
    if (sessionEnded()) return;
    final revision = outbox.revision;
    // A write that is sent while the server answers may not be in the answer.
    final held = await _held();
    final records = (await fetch()).map(table.toMap).toList();

    var outdated = false;
    await table.db.transaction(() async {
      if (sessionEnded()) return;
      // Something was written meanwhile, and the answer may not have it.
      outdated = outbox.revision != revision;
      if (outdated) return;
      await table.replaceAll(records, keep: {...held, ...await _held()});
    });
    if (outdated) await pull();
  }

  /// The ids of the records of this repository that have a write in [outbox].
  Future<Set<String>> _held() async => {
    for (final entry in await outbox.entries()) ?_idOf(entry.op),
  };

  /// The id, as text, of the record of this repository that [op] changes, or
  /// `null`.
  String? _idOf(OutboxOp op) {
    final OutboxOp(:record, :path, :body) = op;
    final prefix = '${table.table}/';
    if (record != null) {
      return record.startsWith(prefix) ? record.substring(prefix.length) : null;
    }
    // A write without a record, as one of an earlier version.
    if (path == endpoint && body is Map) {
      return body[table.primaryKey]?.toString();
    }
    // The id comes first: `{endpoint}/{id}/complete` names it too.
    return path.startsWith('$endpoint/')
        ? path.substring(endpoint.length + 1).split(RegExp('[/?]')).first
        : null;
  }

  /// The records that [pull] stores: all that `GET {endpoint}` answers, with or
  /// without a `data` envelope. [pull] deletes what isn't in the list, so
  /// override this when the server answers in pages.
  Future<List<T>> fetch() async {
    final response = await outbox.api.get<List<T>>(
      endpoint,
      parser: (value) {
        final data = value is Map && value.containsKey('data')
            ? value['data']
            : value;
        return [
          for (final record in data as List)
            table.fromMap(Map<String, dynamic>.from(record as Map)),
        ];
      },
    );
    return response.data!;
  }

  @override
  Future<List<T>> index() => table.all();

  @override
  Future<T> show(ID id) async {
    final model = await table.find(id);
    if (model == null) {
      throw StateError('No row found in "${table.table}" for id $id.');
    }
    return model;
  }

  @override
  Future<T> store(Map<String, dynamic> data) async {
    data = _withId(_snapshot(data));
    final id = data[table.primaryKey] as ID;
    await outbox.commit(
      local: () => table.upsert(data),
      op: OutboxOp.post(endpoint, body: data, record: record(id)),
    );
    return show(id);
  }

  @override
  Future<T> update(ID id, Map<String, dynamic> data) async {
    data = _snapshot(data);
    await outbox.commit(
      local: () => table.update(id, data),
      op: OutboxOp.put('$endpoint/$id', body: data, record: record(id)),
    );
    return show(id);
  }

  @override
  Future<void> destroy(ID id) => outbox.commit(
    local: () => table.delete(id),
    op: OutboxOp.delete('$endpoint/$id', record: record(id)),
  );

  /// A copy of [data], so that the row and the request get the same values
  /// although the caller changes its map before the row is written.
  static Map<String, dynamic> _snapshot(Map<String, dynamic> data) {
    Object? copy(Object? value) => switch (value) {
      Uint8List() => Uint8List.fromList(value),
      TypedData() => value,
      Map() => <String, dynamic>{
        for (final MapEntry(:key, :value) in value.entries)
          key as String: copy(value),
      },
      List() => [for (final item in value) copy(item)],
      _ => value,
    };
    return copy(data)! as Map<String, dynamic>;
  }

  /// [data] with an id: a new UUID when it has none and [ID] is `String`.
  Map<String, dynamic> _withId(Map<String, dynamic> data) {
    if (data[table.primaryKey] != null) return data;
    if (ID == String) return {...data, table.primaryKey: uuid()};
    throw ArgumentError.value(
      data,
      'data',
      'store() needs a "${table.primaryKey}", because the server gives none to '
          'a record that is made offline. Make it a String to get a UUID.',
    );
  }
}
