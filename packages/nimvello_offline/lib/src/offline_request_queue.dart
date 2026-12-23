import 'package:flutter/foundation.dart';
import 'package:get/get.dart';
import 'package:nimvello_auth/nimvello_auth.dart';
import 'package:nimvello_http/nimvello_http.dart';
import 'package:nimvello_storage/nimvello_storage.dart';

import 'offline_request.dart';

/// Persists write requests made while offline and replays them, in order,
/// once connectivity is restored.
///
/// With [auth], a write belongs to the user who made it. When the server ends
/// that user's session, the write waits until they sign in again.
class OfflineRequestQueue {
  static const _storageKey = 'velora.offline.queue';

  final StorageService storage;
  final ApiHttpClient api;
  final AuthService? auth;

  /// Called when the server refuses a queued write for good, for example with a
  /// 422. The write is dropped, so tell the user.
  final void Function(OfflineRequest request, ApiException error)? onRejected;

  final RxList<OfflineRequest> pending = <OfflineRequest>[].obs;

  /// Goes up with every write, so that `OfflineFirstRepository.pull` can tell
  /// whether one was made while the server answered.
  int writeCount = 0;

  Future<void>? _flushing;

  /// Whether the server accepted the token just before this flush.
  bool _tokenIsFresh = false;

  /// The user whose session expired last.
  String? _expiredUserId;

  /// Whether [flush] is currently replaying the queue. While `true`, the
  /// [OfflineQueueInterceptor] skips enqueuing new failures, since those
  /// failures are replays whose errors would otherwise grow the queue
  /// without bound.
  bool get isFlushing => _flushing != null;

  OfflineRequestQueue({
    required this.storage,
    required this.api,
    this.auth,
    this.onRejected,
  });

  /// The [OfflineRequest.userId] of a write that is made now.
  String? get currentOwner {
    final auth = this.auth;
    if (auth == null) return null;
    if (auth.currentUser.value != null) return auth.userId ?? '';
    // Pages of the expired session can still save something while they close.
    return auth.sessionExpired ? _expiredUserId ?? '' : null;
  }

  /// Restores any previously persisted queue. Returns `this` for fluent
  /// chaining, mirroring `StorageService.init()`.
  Future<OfflineRequestQueue> load() async {
    final json = storage.getJson(_storageKey);
    final items = json?['items'];
    if (items is! List) return this;
    final requests = <OfflineRequest>[];
    var assigned = false;
    for (final item in items.whereType<Map>()) {
      final request = OfflineRequest.fromJson(Map<String, dynamic>.from(item));
      if (item.containsKey('userId')) {
        requests.add(request);
      } else {
        // Earlier versions didn't say whose write it is. They cleared the queue
        // on logout, so it is the user of the restored session.
        requests.add(request.by(currentOwner));
        assigned = true;
      }
    }
    pending.assignAll(requests);
    if (assigned) await _persist();
    return this;
  }

  Future<void> enqueue(OfflineRequest request) async {
    final owner = request.userId ?? currentOwner;
    // Its session is over, and nothing tells whose it was.
    if (owner == '' && !(auth?.check ?? false)) return;
    writeCount++;
    pending.add(request.by(owner));
    await _persist();
  }

  Future<void> clear() async {
    pending.clear();
    await _persist();
  }

  /// Keeps the writes of the signed-in user, whose session is about to end,
  /// for their next login. Drops those that nothing tells the user of.
  Future<void> keepForNextLogin() async {
    final userId = _expiredUserId = auth?.userId;
    if (userId == null) {
      pending.removeWhere((request) => request.userId == '');
    }
    for (var i = 0; i < pending.length; i++) {
      if (pending[i].userId == '') pending[i] = pending[i].by(userId);
    }
    await _persist();
  }

  /// Drops the writes of other users than the signed-in one. Does nothing until
  /// that user's id is known. Writes that a guest made stay.
  Future<void> dropOtherUsers() async {
    final userId = auth?.userId;
    if (userId == null) return;
    bool isOther(OfflineRequest request) =>
        _isKept(request) && request.userId != userId;
    if (!pending.any(isOther)) return;
    pending.removeWhere(isOther);
    await _persist();
  }

  /// Whether it is known which user made [request].
  bool _isKept(OfflineRequest request) =>
      request.userId != null && request.userId != '';

  /// Whether the current session may send [request].
  bool _maySend(OfflineRequest request) {
    final auth = this.auth;
    if (auth == null || request.userId == null) return true;
    if (!auth.check) return false;
    if (_isKept(request)) return request.userId == auth.userId;
    // Until the user is known, older kept writes could be theirs and go first.
    return auth.userId != null || !pending.any(_isKept);
  }

  /// Replays queued requests in order via the matching `api.<method>` call.
  /// Stops at the first failure that isn't a permanent client error (still
  /// offline, the server is down, or a transient `408`/`429` response) so
  /// ordering is preserved and the remaining items stay queued. Any other
  /// 4xx `ApiException` is treated as a poison pill: the request can never
  /// succeed as-is, so it is discarded rather than blocking the rest of the
  /// queue forever.
  ///
  /// A `401` that ended the session also halts, and the request waits for the
  /// same user to sign in. Right after a login the token can't be the reason,
  /// so the request is discarded: keeping it would end every new session.
  /// Writes of another user are left alone.
  ///
  /// A call while the queue is being replayed (e.g. two rapid reconnect events)
  /// waits for that replay. Never throws — a failed replay just leaves the queue
  /// as-is.
  Future<void> flush() => _flushing ??= _flush();

  Future<void> _flush() async {
    // [flush] sets [_flushing] before the first request is sent.
    await null;
    OfflineRequest? retried;
    try {
      while (true) {
        final request = pending.where(_maySend).firstOrNull;
        if (request == null) return;
        try {
          await _replay(request);
        } catch (e) {
          final statusCode = e is ApiException ? e.statusCode : null;
          if (statusCode == 401 && auth != null) {
            if ((e as ApiException).sessionEnded) {
              if (_tokenIsFresh) {
                await _remove(request);
                _reject(request, e);
              }
              return;
            }
            if (auth!.config.endSessionOnUnauthorized) {
              // While the app boots, nothing can end the session yet.
              if (api.onUnauthorized == null) return;
              // The token was replaced meanwhile. Try once with the new one.
              if (retried != request) {
                retried = request;
                continue;
              }
            }
          }
          if (statusCode != null &&
              statusCode >= 400 &&
              statusCode < 500 &&
              statusCode != 408 &&
              statusCode != 429) {
            // Permanent client error: discard and keep going.
            await _remove(request);
            _reject(request, e as ApiException);
            continue;
          }
          // Still offline, server error, or a transient client error
          // (408 Request Timeout / 429 Too Many Requests): halt and keep
          // the queue for the next reconnect.
          return;
        }
        await _remove(request);
      }
    } finally {
      _flushing = null;
      _tokenIsFresh = false;
    }
  }

  void _reject(OfflineRequest request, ApiException error) {
    final onRejected = this.onRejected;
    if (onRejected != null) return onRejected(request, error);
    debugPrint(
      'nimvello_offline dropped ${request.method} ${request.path}, because the '
      'server refused it: $error. Pass onRejected to tell the user.',
    );
  }

  /// Drops the writes of other users and sends those of the signed-in one,
  /// whose token the server just accepted.
  Future<void> flushAfterLogin() async {
    await dropOtherUsers();
    _tokenIsFresh = true;
    await flush();
  }

  /// Removes [request] by its id and time, not by index or instance:
  /// [clear] and [keepForNextLogin] can run while it is sent.
  Future<void> _remove(OfflineRequest request) async {
    final index = pending.indexWhere(
      (item) => item.id == request.id && item.createdAt == request.createdAt,
    );
    if (index == -1) return;
    pending.removeAt(index);
    await _persist();
  }

  Future<void> _replay(OfflineRequest request) {
    switch (request.method.toUpperCase()) {
      case 'POST':
        return api.post<Object?>(request.path, data: request.data);
      case 'PUT':
        return api.put<Object?>(request.path, data: request.data);
      case 'PATCH':
        return api.patch<Object?>(request.path, data: request.data);
      case 'DELETE':
        return api.delete<Object?>(request.path, data: request.data);
      default:
        return api.post<Object?>(request.path, data: request.data);
    }
  }

  Future<void> _persist() {
    return storage.setJson(_storageKey, {
      'items': pending.map((request) => request.toJson()).toList(),
    });
  }
}
