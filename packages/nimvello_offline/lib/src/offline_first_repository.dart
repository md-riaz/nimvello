import 'dart:async';
import 'dart:math';

import 'package:get/get.dart';
import 'package:nimvello_auth/nimvello_auth.dart';
import 'package:nimvello_core/nimvello_core.dart';
import 'package:nimvello_db/nimvello_db.dart';

import 'connectivity_service.dart';
import 'offline_request.dart';
import 'offline_request_queue.dart';

/// A local-first, reactive [Repository] over a [DbTable]: reads
/// come straight from the local reactive store and writes are optimistic
/// (applied locally first, for an instantly-updating UI) plus queued for
/// eventual server sync via [queue].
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
///    [destroy] write to [table] *first* (so watchers fire immediately),
///    then enqueue a matching request onto [queue] for eventual delivery to
///    the server over conventional Laravel resource routes rooted at
///    [endpoint]: create → `POST {endpoint}`, update → `PUT {endpoint}/{id}`,
///    delete → `DELETE {endpoint}/{id}`. If [connectivity] is already online,
///    a flush is kicked off immediately; otherwise the enqueued request just
///    waits for `NimvelloOfflinePlugin`'s `connectivity.onOnline` hook to flush
///    it on reconnect. If the outbox enqueue fails to persist, the optimistic
///    local mutation is rolled back (and the error rethrown) so [table] never
///    diverges from the durable outbox.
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
  final OfflineRequestQueue queue;
  final ConnectivityService connectivity;
  final String endpoint;

  /// [queue] and [connectivity] default to those of `NimvelloOfflinePlugin`.
  OfflineFirstRepository({
    required this.table,
    required this.endpoint,
    OfflineRequestQueue? queue,
    ConnectivityService? connectivity,
  }) : queue = queue ?? Get.find<OfflineRequestQueue>(),
       connectivity = connectivity ?? Get.find<ConnectivityService>();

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

  /// Sends the waiting writes, then makes [table] match the server: adds and
  /// updates the records of [fetch], and deletes the others. A record with a
  /// write that still waits stays as it is here.
  ///
  /// Does nothing while offline, and stops when the session ends. Throws when the request fails, so call it
  /// inside `run()`.
  Future<void> pull() async {
    if (!connectivity.isOnline.value) return;
    final auth = queue.auth;
    if (auth?.state.value == SessionState.loggingOut) return;
    final session = (auth?.state.value, auth?.userId);
    // The logout empties the table. An answer for its user must not refill it.
    bool sessionEnded() => session != (auth?.state.value, auth?.userId);

    await queue.flush();
    if (sessionEnded()) return;
    final writes = queue.writeCount;
    final records = (await fetch()).map(table.toMap).toList();
    if (sessionEnded()) return;
    // Something was written meanwhile, and the answer may not have it.
    if (queue.writeCount != writes) return pull();

    final waiting = {
      for (final OfflineRequest(:path, :data) in queue.pending)
        if (path == endpoint && data is Map)
          '${data[table.primaryKey]}'
        else if (path.startsWith('$endpoint/'))
          path.substring(endpoint.length + 1),
    };
    await table.replaceAll(records, keep: waiting);
  }

  /// The records that [pull] stores: all that `GET {endpoint}` answers, with or
  /// without a `data` envelope. [pull] deletes what isn't in the list, so
  /// override this when the server answers in pages.
  Future<List<T>> fetch() async {
    final response = await queue.api.get<List<T>>(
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
    data = _withId(data);
    queue.writeCount++;
    final id = data[table.primaryKey] as ID;
    final prior = await _row(id);
    // Local write first -- this is what makes watchAll()/watchQuery()/
    // watchFind() re-emit immediately, before the server ever hears about it.
    await table.upsert(data);
    final model = await show(id);
    try {
      await _enqueueSync('POST', endpoint, data);
    } catch (_) {
      // Enqueue failed to persist the outbox request: undo the optimistic
      // local write so the table never diverges from a durable sync request.
      if (prior == null) {
        await table.delete(id);
      } else {
        await _restore(id, prior, data.keys);
      }
      rethrow;
    }
    return model;
  }

  @override
  Future<T> update(ID id, Map<String, dynamic> data) async {
    queue.writeCount++;
    final prior = await _row(id);
    await table.update(id, data);
    try {
      await _enqueueSync('PUT', '$endpoint/$id', data);
    } catch (_) {
      // Restore the prior row so the local table stays consistent with the
      // durable outbox. (If there was no prior row, the update affected
      // nothing and there is nothing to restore.)
      if (prior != null) await _restore(id, prior, data.keys);
      rethrow;
    }
    return show(id);
  }

  @override
  Future<void> destroy(ID id) async {
    queue.writeCount++;
    final prior = await _row(id);
    await table.delete(id);
    try {
      await _enqueueSync('DELETE', '$endpoint/$id', null);
    } catch (_) {
      // Re-insert the row we just deleted so the local table stays consistent
      // with the durable outbox.
      if (prior != null) {
        // A generated column can't be written, and table_info leaves it out.
        final columns = await table.db
            .customSelect('PRAGMA table_info("${table.table}")')
            .get();
        await table.upsert({
          for (final column in columns)
            column.data['name'] as String: prior[column.data['name']],
        });
      }
      rethrow;
    }
  }

  /// The stored row, with the columns that [DbTable.toMap] may leave out.
  Future<Map<String, dynamic>?> _row(ID id) =>
      table.query().where(table.primaryKey, id).first(table.db);

  /// Puts the [columns] that a write changed back to their [prior] values.
  Future<void> _restore(
    ID id,
    Map<String, dynamic> prior,
    Iterable<String> columns,
  ) => table.update(id, {for (final column in columns) column: prior[column]});

  /// [data] with an id: a new UUID when it has none and [ID] is `String`.
  Map<String, dynamic> _withId(Map<String, dynamic> data) {
    if (data[table.primaryKey] != null) return data;
    if (ID == String) return {...data, table.primaryKey: _uuid()};
    throw ArgumentError.value(
      data,
      'data',
      'store() needs a "${table.primaryKey}", because the server gives none to '
          'a record that is made offline. Make it a String to get a UUID.',
    );
  }

  /// A random (version 4) UUID.
  static String _uuid() {
    final random = Random.secure();
    final bytes = List.generate(16, (_) => random.nextInt(256));
    bytes[6] = bytes[6] & 0x0f | 0x40;
    bytes[8] = bytes[8] & 0x3f | 0x80;
    final hex = [for (final b in bytes) b.toRadixString(16).padLeft(2, '0')];
    return [
      hex.sublist(0, 4),
      hex.sublist(4, 6),
      hex.sublist(6, 8),
      hex.sublist(8, 10),
      hex.sublist(10),
    ].map((part) => part.join()).join('-');
  }

  Future<void> _enqueueSync(String method, String path, Object? data) async {
    await queue.enqueue(
      OfflineRequest(
        id: '${DateTime.now().microsecondsSinceEpoch}-$path',
        method: method,
        path: path,
        data: data,
        createdAt: DateTime.now(),
      ),
    );
    // If we're already online, kick a flush now; otherwise ConnectivityService's
    // onOnline hook (wired by NimvelloOfflinePlugin) flushes on reconnect.
    if (connectivity.isOnline.value) {
      unawaited(queue.flush());
    }
  }
}
