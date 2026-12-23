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

  final RxList<OfflineRequest> pending = <OfflineRequest>[].obs;

  bool _isFlushing = false;

  /// Whether [flush] is currently replaying the queue. While `true`, the
  /// [OfflineQueueInterceptor] skips enqueuing new failures, since those
  /// failures are replays whose errors would otherwise grow the queue
  /// without bound.
  bool get isFlushing => _isFlushing;

  OfflineRequestQueue({required this.storage, required this.api, this.auth});

  /// Restores any previously persisted queue. Returns `this` for fluent
  /// chaining, mirroring `StorageService.init()`.
  Future<OfflineRequestQueue> load() async {
    final json = storage.getJson(_storageKey);
    final items = json?['items'];
    if (items is List) {
      pending.assignAll(
        items
            .whereType<Map>()
            .map((item) {
              final request = OfflineRequest.fromJson(
                Map<String, dynamic>.from(item),
              );
              // Earlier versions didn't say whose write it is. They cleared the
              // queue on logout, so it is the user of the restored session.
              return item.containsKey('userId')
                  ? request
                  : request.copyWith(userId: auth?.userId);
            })
            .toList(),
      );
    }
    return this;
  }

  Future<void> enqueue(OfflineRequest request) async {
    pending.add(
      request.userId == null
          ? request.copyWith(userId: auth?.userId)
          : request,
    );
    await _persist();
  }

  Future<void> clear() async {
    pending.clear();
    await _persist();
  }

  /// Drops the writes of every user but the one who is signed in. Writes that a
  /// guest made stay.
  Future<void> dropOtherUsers() async {
    final userId = auth?.userId;
    bool isOther(OfflineRequest request) =>
        request.userId != null && request.userId != userId;
    if (!pending.any(isOther)) return;
    pending.removeWhere(isOther);
    await _persist();
  }

  /// Whether the current session may send [request].
  bool _maySend(OfflineRequest request) {
    final auth = this.auth;
    if (auth == null || request.userId == null) return true;
    return auth.check && auth.userId == request.userId;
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
  /// same user to sign in. When it gets another one after that, it is
  /// discarded: the server refuses this write, and keeping it would end every
  /// new session. Writes of another user are left alone.
  ///
  /// Reentrancy-safe — a concurrent call (e.g. two rapid reconnect events) is a
  /// no-op. Never throws — a failed replay just leaves the queue as-is.
  Future<void> flush() async {
    if (_isFlushing) return;
    _isFlushing = true;
    try {
      while (true) {
        final request = pending.where(_maySend).firstOrNull;
        if (request == null) return;
        try {
          await _replay(request);
        } catch (e) {
          final statusCode = e is ApiException ? e.statusCode : null;
          if (statusCode == 401 && await _heldForNextLogin(request, e)) return;
          if (statusCode != null &&
              statusCode >= 400 &&
              statusCode < 500 &&
              statusCode != 408 &&
              statusCode != 429) {
            // Permanent client error: discard and keep going. Removed by
            // identity (not index) so a concurrent clear() during the
            // await above can't cause a RangeError or drop the wrong item.
            pending.remove(request);
            await _persist();
            continue;
          }
          // Still offline, server error, or a transient client error
          // (408 Request Timeout / 429 Too Many Requests): halt and keep
          // the queue for the next reconnect.
          return;
        }
        pending.remove(request);
        await _persist();
      }
    } finally {
      _isFlushing = false;
    }
  }

  /// Whether [request] stays queued after a 401, because its session is over.
  Future<bool> _heldForNextLogin(OfflineRequest request, Object error) async {
    final auth = this.auth;
    if (auth == null || request.userId == null) return false;
    if (error is! ApiException || !error.sessionEnded) {
      // While the app boots, nothing can end the session yet.
      return auth.config.endSessionOnUnauthorized && api.onUnauthorized == null;
    }
    final index = pending.indexOf(request);
    if (index == -1) return true;
    if (request.rejected) {
      pending.removeAt(index);
    } else {
      pending[index] = request.copyWith(rejected: true);
    }
    await _persist();
    return true;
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
