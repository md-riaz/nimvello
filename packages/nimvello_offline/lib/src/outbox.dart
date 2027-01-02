import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:dio/dio.dart' show Options;
import 'package:drift/drift.dart' show TableUpdateQuery;
import 'package:flutter/foundation.dart';
import 'package:get/get.dart';
import 'package:nimvello_auth/nimvello_auth.dart';
import 'package:nimvello_db/nimvello_db.dart';
import 'package:nimvello_http/nimvello_http.dart';
import 'package:nimvello_storage/nimvello_storage.dart';

import 'legacy_queue.dart';
import 'outbox_entry.dart';
import 'outbox_table.dart';
import 'uuid.dart';

/// The writes that wait for the server, kept in the app's [AppDatabase] so that
/// each is stored together with the local change that it belongs to.
///
/// With [auth], a write belongs to the user who made it and is only sent in
/// their session.
class Outbox extends GetxService {
  Outbox({
    required this._database,
    required this.api,
    this.auth,
    this.storage,
    this.isOnline,
    this.retryDelay = const Duration(seconds: 5),
    this.maxRetryDelay = const Duration(minutes: 5),
    this.idempotencyHeader = 'Idempotency-Key',
    this.receiveTimeout = const Duration(minutes: 2),
  }) : _storedData = auth?.storedData {
    final auth = this.auth;
    if (auth == null) return;
    // A restored session is no new sign-in.
    if (auth.session case SignedIn(:final handle)) {
      _sessionId = handle.id;
      _userId = handle.userId;
    }
    _worker = everAll([auth.state, auth.currentUser], (_) => _onSession());
  }

  final AppDatabase Function() _database;
  final ApiClient api;
  final AuthService? auth;

  /// Where the queue of an earlier version is read from, or `null` to leave it.
  final NimvelloStorage? storage;

  /// Whether there is a connection. Nothing is sent on its own without one.
  final bool Function()? isOnline;

  /// How long the outbox waits before it tries again after the server failed or
  /// couldn't be reached. The wait doubles up to [maxRetryDelay].
  final Duration retryDelay;
  final Duration maxRetryDelay;

  /// The header that carries [OutboxEntry.id], or `null` to send none, for a
  /// server that doesn't allow it, for example in its CORS rules. Without it,
  /// the server can apply a write twice.
  final String? idempotencyHeader;

  /// The receive timeout of a write, when that of [api] is shorter. A server
  /// that is slow with a write would otherwise get it again and again.
  final Duration receiveTimeout;

  /// Whose data was on the device at the start, see [moveLegacyQueue].
  final ({String? userId})? _storedData;

  /// The refusals that [markReported] has answered for.
  final _reported = <String>{};

  /// Goes up with every [commit], so that `OfflineFirstRepository.pull` can
  /// tell whether one was made while the server answered.
  int get revision => _revision;
  int _revision = 0;

  OutboxTable? _table;
  Future<OutboxTable>? _opening;
  Future<void>? _flushing;
  bool _again = false;

  Timer? _retryTimer;
  int _retries = 0;
  bool _disposed = false;
  bool _stopped = false;

  Worker? _worker;
  String? _sessionId;
  String? _userId;

  /// The session whose sign-in is followed by the sending that runs, until the
  /// server answers a write of it.
  String? _unproven;

  /// The id of the signed-in user, or `null` for a guest.
  String? get _owner => switch (auth?.session) {
    SignedIn(:final handle) => handle.userId,
    _ => null,
  };

  bool get _online => isOnline?.call() ?? true;

  /// Creates the table and moves the queue of an earlier version into it. Every
  /// method does this first.
  Future<void> open() async {
    await _open();
  }

  /// Once open, no future of the opening is awaited again: one that completed in
  /// another zone, as in a widget test, would not continue in this one.
  Future<OutboxTable> _open() async {
    if (_table case final table?) return table;
    try {
      return _table = await (_opening ??= _create());
    } catch (_) {
      _opening = null;
      rethrow;
    }
  }

  Future<OutboxTable> _create() async {
    final table = OutboxTable(_database().db);
    await table.create();
    if (storage case final storage?) {
      await moveLegacyQueue(storage, table, storedData: _storedData);
    }
    return table;
  }

  /// Runs [local] and stores [op] in one transaction: both happen, or neither.
  /// Then sends what waits, if there is a connection.
  ///
  /// With a session, the transaction runs in `SessionHandle.commit`. Throws an
  /// [OutboxClosedException] when the session is ending or ended meanwhile.
  /// After the server ended a session, a write that carries a token is still
  /// that user's, for a page that saves while it closes, and throws an
  /// [OutboxClosedException] when that user isn't known, as after a restart.
  /// After a `logout` it is a guest's, as nothing tells the two apart. Throws a
  /// [StateError] for a signed-in user without an id, whose writes couldn't be
  /// told from another user's.
  ///
  /// [local] must write to the same database. It must not call [commit],
  /// `logout`, `signIn` or `me`, and neither must [commit] run inside a
  /// transaction of the app: each would wait for the other.
  Future<void> commit({
    required Future<void> Function() local,
    required OutboxOp op,
  }) async {
    // The write belongs to who is signed in now, not after an await.
    final session = auth?.session;
    final signedInAs = session is SignedIn ? session.handle.userId : null;
    final lastUser = _userId;
    // Throws before anything changes.
    final body = op.body == null ? null : jsonEncode(op.body);
    final table = await _open();
    Future<void> write(String? owner) => table.db.transaction(() async {
      await local();
      await table.insert(
        id: uuid(),
        owner: owner,
        op: op,
        body: body,
        createdAt: DateTime.now(),
      );
      _revision++;
    });

    switch (session) {
      case SignedIn(:final handle):
        final owner = signedInAs;
        if (owner == null) {
          throw StateError(
            'The signed-in user has no id. See AuthConfig.userIdExtractor.',
          );
        }
        Future<void> writeAsOwner() async {
          // A driver can give the session to another user.
          if (handle.userId != owner) throw const OutboxClosedException();
          await write(owner);
        }

        if (!await handle.commit(writeAsOwner)) {
          throw const OutboxClosedException();
        }
      case Ending():
        throw const OutboxClosedException();
      case SignedOut(reason: _?) when op.userScoped:
        await write(lastUser ?? (throw const OutboxClosedException()));
      case SignedOut() || null:
        await write(null);
    }
    if (_online) unawaited(flush());
  }

  /// The writes of the signed-in user and of guests, oldest first.
  Future<List<OutboxEntry>> entries({OutboxState? state}) async =>
      (await _open()).entries(_owner, state: state);

  /// [entries], now and after every change of them.
  Stream<List<OutboxEntry>> watch({OutboxState? state}) =>
      Stream.multi((controller) {
        var closed = false;
        final subscriptions = <StreamSubscription<Object?>>[];

        Future<void> emit() async {
          try {
            final rows = await entries(state: state);
            if (!closed) controller.add(rows);
          } catch (error, stackTrace) {
            if (!closed) controller.addError(error, stackTrace);
          }
        }

        controller.onCancel = () async {
          closed = true;
          for (final subscription in subscriptions) {
            await subscription.cancel();
          }
        };
        unawaited(() async {
          try {
            final table = await _open();
            if (closed) return;
            subscriptions.addAll([
              table.db
                  .tableUpdates(TableUpdateQuery.onTableName(OutboxTable.name))
                  .listen((_) => emit()),
              // Another user sees other rows.
              if (auth case final auth?) ...[
                auth.state.listen((_) => emit()),
                auth.currentUser.listen((_) => emit()),
              ],
            ]);
          } catch (_) {
            // emit() reports it.
          }
          await emit();
        }());
      });

  /// Whether the refusal of the write [id] is still to be told to the user.
  /// Answers `true` once, and again after a [retry] of it.
  bool markReported(String id) => _reported.add(id);

  /// Sends a refused write again, under the same id.
  Future<void> retry(String id) async {
    await (await _open()).markPending(id, _owner);
    _reported.remove(id);
    if (_online) unawaited(flush());
  }

  /// Gives up on a write. The local change stays until the next
  /// `OfflineFirstRepository.pull` brings the server's version back.
  Future<void> discard(String id) async {
    await (await _open()).discard(id, _owner);
    if (_online) unawaited(flush());
  }

  /// Gives up on every write that [test] is true for, such as all of one
  /// record. Nothing is sent in between, so a held write can't reach the server
  /// without the one before it. Answers the writes it deleted.
  Future<List<OutboxEntry>> discardWhere(
    bool Function(OutboxOp op) test,
  ) async {
    final table = await _open();
    final owner = _owner;
    final removed = await table.db.transaction(() async {
      final removed = [
        for (final entry in await table.entries(owner))
          if (test(entry.op)) entry,
      ];
      for (final entry in removed) {
        await table.discard(entry.id, owner);
      }
      return removed;
    });
    if (_online) unawaited(flush());
    return removed;
  }

  /// Sends the pending writes, oldest first, one at a time. A call while that
  /// runs waits for it. Never throws.
  ///
  /// An accepted write is deleted. A refused one, by a 4xx or by
  /// `success: false`, is kept as [OutboxState.failed] and holds back the later
  /// writes of its record. Without a connection, and for a 408, 429 or 5xx, it
  /// stays pending and is tried again after [retryDelay]. A 401 stops the
  /// sending too; see [AuthService] for what it does to the session. The first
  /// write after a sign-in that gets one which ends the session is refused, so
  /// that it doesn't end every new session.
  Future<void> flush() {
    if (_stopped) return Future.value();
    _again = true;
    return _flushing ??= _flush();
  }

  Future<void> _flush() async {
    // [flush] sets [_flushing] before the first request is sent.
    await null;
    // This run takes the place of a retry that waits.
    _retryTimer?.cancel();
    try {
      final table = await _open();
      // A write can be stored while the last one is sent.
      var drained = true;
      Session? session;
      // A run that halted goes on only for a caller that came with another
      // session.
      while (_again && (drained || !identical(session, auth?.session))) {
        _again = false;
        session = auth?.session;
        drained = await _drain(table);
      }
    } catch (error) {
      debugPrint('nimvello_offline stopped sending: $error');
    } finally {
      _unproven = null;
      _flushing = null;
    }
  }

  /// Answers whether nothing is left to send.
  Future<bool> _drain(OutboxTable table) async {
    String? retried;
    while (true) {
      if (_stopped) return false;
      final session = auth?.session;
      // Its logout hooks decide what happens to the writes.
      if (session is Ending) return false;
      final owner = _owner;
      final entry = await table.next(owner);
      // The request must be made in the session, and for the user, whose rows
      // were read.
      if (!identical(session, auth?.session) || owner != _owner) continue;
      if (entry == null) return true;
      // [stop] may have been called while the row was read.
      if (_stopped) return false;
      final sessionId = session is SignedIn ? session.handle.id : null;

      final ApiResponse<Object?> response;
      try {
        response = await _send(entry, () => owner == _owner);
      } on ApiException catch (error) {
        final status = error.statusCode;
        // The user changed before the token was read, so nothing was sent.
        if (status == null && owner != _owner) continue;
        if (status == 401) {
          if (!entry.op.userScoped) {
            // No token of a session can change the answer.
            await table.markFailed(entry.id, _refusal(error));
            continue;
          }
          final http = auth?.driver.http;
          if (http == null) return false;
          if (error.sessionEnded) {
            if (sessionId != null && sessionId == _unproven) {
              _unproven = null;
              await table.markFailed(entry.id, _refusal(error));
            }
            return false;
          }
          // The token was replaced meanwhile. Try once with the new one.
          if (sessionId != null &&
              retried != entry.id &&
              http.endSessionOnUnauthorized &&
              auth!.canEndSession()) {
            retried = entry.id;
            continue;
          }
          return false;
        }
        if (error.sessionEnded) return false;
        if (error.isConnectionError ||
            status == 408 ||
            status == 429 ||
            (status != null && status >= 500)) {
          _scheduleRetry();
          return false;
        }
        if (status == null || status < 400) return false;
        _answered(sessionId);
        await table.markFailed(entry.id, _refusal(error));
        continue;
      }
      _answered(sessionId);
      if (response.success) {
        await table.delete(entry.id);
      } else {
        await table.markFailed(
          entry.id,
          OutboxFailure(
            status: response.statusCode,
            message: response.message ?? 'Request refused',
            errors: response.errors,
          ),
        );
      }
    }
  }

  void _answered(String? sessionId) {
    _retries = 0;
    if (sessionId == _unproven) _unproven = null;
  }

  static OutboxFailure _refusal(ApiException error) => OutboxFailure(
    status: error.statusCode,
    message: error.message,
    errors: error.errors,
  );

  Future<ApiResponse<Object?>> _send(
    OutboxEntry entry,
    bool Function() sendIf,
  ) {
    final op = entry.op;
    final method = switch (op.method.toUpperCase()) {
      'PUT' => api.put<Object?>,
      'PATCH' => api.patch<Object?>,
      'DELETE' => api.delete<Object?>,
      _ => api.post<Object?>,
    };
    Future<ApiResponse<Object?>> request() =>
        method(op.path, data: op.body, userScoped: op.userScoped);

    final client = api;
    if (client is! ApiHttpClient) return request();
    final limit = client.dio.options.receiveTimeout;
    final header = idempotencyHeader;
    return client.withRequestOptions(
      Options(
        receiveTimeout:
            limit != null && limit > Duration.zero && limit < receiveTimeout
            ? receiveTimeout
            : null,
        headers: {?header: entry.id},
        extra: {ApiHttpClient.sendIfExtra: sendIf},
      ),
      request,
    );
  }

  /// The logout hook: deletes the writes of users, unless the session expired,
  /// where they wait for their user's next login. Safe to run again.
  Future<void> clearForLogout() async {
    _stopRetrying();
    final reason = switch (auth?.session) {
      Ending(:final reason) || SignedOut(:final reason) => reason,
      _ => null,
    };
    if (reason == AuthEnd.expired) return;
    await (await _open()).deleteOwned();
  }

  void _onSession() {
    final session = auth?.session;
    if (session is! SignedIn) return;
    final id = session.handle.id;
    final userId = session.handle.userId;
    if (id == _sessionId && userId == _userId) return;
    final signedIn = id != _sessionId;
    _sessionId = id;
    _userId = userId;
    unawaited(_takeOver(userId, signedIn ? id : null));
  }

  /// Drops what is left of other users than [userId] and sends what waits.
  /// [signedIn] is the id of a session that just began.
  Future<void> _takeOver(String? userId, String? signedIn) async {
    try {
      // Until the id is known, nothing says which rows are another user's.
      if (userId != null) await (await _open()).deleteOwned(keep: userId);
    } catch (error) {
      debugPrint('nimvello_offline could not drop other users: $error');
    }
    if (!_online) return;
    _unproven = signedIn ?? _unproven;
    await flush();
  }

  void _scheduleRetry() {
    _retryTimer?.cancel();
    if (_disposed || !_online) return;
    var delay = retryDelay * (1 << min(_retries++, 20));
    if (delay > maxRetryDelay) delay = maxRetryDelay;
    _retryTimer = Timer(delay, () {
      if (_online) unawaited(flush());
    });
  }

  void _stopRetrying() {
    _retryTimer?.cancel();
    _retries = 0;
  }

  /// Ends the sending for good, before the database closes. The write that is
  /// being sent is finished and its answer stored, so that the server doesn't
  /// get it again; no other is started. Calls [dispose].
  Future<void> stop() async {
    _stopped = true;
    dispose();
    await _flushing;
  }

  /// Stops retrying and watching the session. [flush] still sends when called.
  void dispose() {
    _disposed = true;
    _stopRetrying();
    _worker?.dispose();
    _worker = null;
  }

  @override
  void onClose() {
    dispose();
    super.onClose();
  }
}
