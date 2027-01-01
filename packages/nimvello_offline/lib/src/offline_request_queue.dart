import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:dio/dio.dart' show Options;
import 'package:flutter/foundation.dart';
import 'package:get/get.dart';
import 'package:nimvello_auth/nimvello_auth.dart';
import 'package:nimvello_http/nimvello_http.dart';
import 'package:nimvello_storage/nimvello_storage.dart';

import 'offline_request.dart';
import 'replay.dart';
import 'uuid.dart';

/// Persists write requests made while offline and replays them, in order,
/// once connectivity is restored.
///
/// With [auth], a write belongs to the user who made it. When the server ends
/// that user's session, the write waits until they sign in again.
class OfflineRequestQueue extends GetxService {
  static const _storageKey = 'velora.offline.queue';

  final NimvelloStorage storage;
  final ApiHttpClient api;
  final AuthService? auth;

  /// Called when the server refuses a queued write for good, for example with a
  /// 422. The write is dropped, so tell the user.
  final void Function(OfflineRequest request, ApiException error)? onRejected;

  /// Whether there is a connection. Retries only run while there is one.
  final bool Function()? isOnline;

  /// How long [flush] waits before it tries again after the server failed or
  /// didn't answer in time. The wait doubles up to [maxRetryDelay].
  final Duration retryDelay;
  final Duration maxRetryDelay;

  /// The header that carries [OfflineRequest.idempotencyKey], or `null` to send
  /// none, for a server that doesn't allow it, for example in its CORS rules.
  /// Without it, the server can apply a write twice.
  final String? idempotencyHeader;

  /// The receive timeout of a replay, when that of [api] is shorter. A server
  /// that is slow with a write would otherwise get it again and again.
  final Duration replayTimeout;

  /// How often the timer sends a write again that the server didn't answer in
  /// time. It then stays queued until the next [flush].
  final int maxTimeoutRetries;

  Timer? _retryTimer;
  int _retries = 0;
  int _timeouts = 0;
  String? _timedOutKey;
  bool _disposed = false;

  final RxList<OfflineRequest> pending = <OfflineRequest>[].obs;

  /// Goes up with every write, so that `OfflineFirstRepository.pull` can tell
  /// whether one was made while the server answered.
  int writeCount = 0;

  Future<void>? _flushing;

  /// Whether the server accepted the token just before this flush.
  bool _tokenIsFresh = false;

  /// The user whose session expired last.
  String? _expiredUserId;

  /// The writes that are being saved, by their idempotency key.
  final _saving = <String, Future<void>>{};

  /// Whether [flush] is currently replaying the queue.
  bool get isFlushing => _flushing != null;

  OfflineRequestQueue({
    required this.storage,
    required this.api,
    this.auth,
    this.onRejected,
    this.isOnline,
    this.retryDelay = const Duration(seconds: 5),
    this.maxRetryDelay = const Duration(minutes: 5),
    this.idempotencyHeader = defaultIdempotencyHeader,
    this.replayTimeout = const Duration(minutes: 2),
    this.maxTimeoutRetries = 3,
  }) {
    if (!api.dio.interceptors.any((other) => other is ReplayStamp)) {
      api.addInterceptor(const ReplayStamp());
    }
  }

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
    Map<String, dynamic>? json;
    try {
      json = storage.getJson(_storageKey);
    } on StorageException catch (error) {
      debugPrint('nimvello_offline could not read the stored queue: $error');
    }
    final items = json?['items'];
    if (items is! List) return this;
    final requests = <OfflineRequest>[];
    var assigned = false;
    // Without a session a stored user is still the one who made the writes.
    final auth = this.auth;
    // Deprecated until WP 4.2 moves the queue's owner into the outbox.
    // ignore_for_file: deprecated_member_use
    final stored =
        auth != null && auth.currentUser.value == null && auth.hasStoredUser;
    final owner = stored ? auth.storedUserId : currentOwner;
    for (final item in items.whereType<Map>()) {
      var request = OfflineRequest.fromJson(Map<String, dynamic>.from(item));
      if (request.ownerUnknown && !(stored && owner == null)) {
        // Earlier versions didn't say whose write it is. They cleared the queue
        // on logout, so it is the stored user's, or a guest's without one.
        request = request.by(owner);
        assigned = true;
      }
      if (request.idempotencyKey == null) {
        request = request.keyed(uuid());
        assigned = true;
      }
      requests.add(request);
    }
    pending.assignAll(requests);
    if (assigned) await _persist();
    return this;
  }

  /// Adds [request] to the queue and saves it. Throws, and doesn't queue it,
  /// when its data isn't JSON or when it can't be saved. A write with the same
  /// idempotency key, method and path as one that waits is that write.
  Future<void> enqueue(OfflineRequest request) async {
    final owner = request.userId ?? currentOwner;
    // Its session is over, and nothing tells whose it was.
    if (owner == '' && !(auth?.check ?? false)) return;
    final key = request.idempotencyKey ?? uuid();
    final queued = request.by(owner, idempotencyKey: key);
    jsonEncode(queued.toJson()); // Throws before anything changes.
    // A request that was retried fails once per attempt.
    if (pending.any(
      (item) =>
          item.idempotencyKey == key &&
          item.method == queued.method &&
          item.path == queued.path,
    )) {
      await _saving[key];
      return;
    }
    writeCount++;
    pending.add(queued);
    final saving = _saving[key] = _persist();
    try {
      await saving;
    } catch (_) {
      pending.removeWhere((item) => item.idempotencyKey == key);
      // Another save can have stored it meanwhile.
      try {
        await _persist();
      } catch (_) {
        // The caller gets the first error.
      }
      rethrow;
    } finally {
      _saving.remove(key);
    }
  }

  Future<void> clear() async {
    _stopRetrying();
    pending.clear();
    await _persist();
  }

  /// Keeps the writes of the signed-in user, whose session is about to end,
  /// for their next login. Drops those that nothing tells the user of.
  Future<void> keepForNextLogin() async {
    _stopRetrying();
    final userId = _expiredUserId = auth?.userId;
    if (userId == null) {
      pending.removeWhere((request) => request.userId == '');
    }
    for (var i = 0; i < pending.length; i++) {
      if (pending[i].userId == '') pending[i] = pending[i].by(userId);
    }
    await _persist();
  }

  /// Stops retrying. [flush] still sends the queue when called.
  void dispose() {
    _disposed = true;
    _stopRetrying();
  }

  @override
  void onClose() {
    dispose();
    super.onClose();
  }

  void _stopRetrying() {
    _retryTimer?.cancel();
    _retries = 0;
  }

  void _scheduleRetry() {
    if (_disposed || !_online || !pending.any(_maySend)) return;
    var delay = retryDelay * (1 << min(_retries++, 20));
    if (delay > maxRetryDelay) delay = maxRetryDelay;
    _retryTimer = Timer(delay, () {
      if (_online) unawaited(flush());
    });
  }

  bool get _online => isOnline?.call() ?? true;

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
    if (request.ownerUnknown) return false;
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
  /// A 2xx answer with `success: false` is a refusal too.
  ///
  /// A `401` that ended the session also halts, and the request waits for the
  /// same user to sign in. Right after a login the token can't be the reason,
  /// so the request is discarded: keeping it would end every new session.
  /// Writes of another user are left alone.
  ///
  /// With an auth driver whose `http` is `null`, a `401` halts too and the
  /// request stays queued.
  ///
  /// While there is a connection, a flush that stopped because the server
  /// failed, was busy or didn't answer in time runs again after [retryDelay].
  ///
  /// A call while the queue is being replayed (e.g. two rapid reconnect events)
  /// waits for that replay. Never throws — a failed replay just leaves the queue
  /// as-is.
  Future<void> flush() => _flushing ??= _flush();

  Future<void> _flush() async {
    // [flush] sets [_flushing] before the first request is sent.
    await null;
    // This run takes the place of a retry that waits.
    _retryTimer?.cancel();
    OfflineRequest? retried;
    try {
      while (true) {
        final request = pending.where(_maySend).firstOrNull;
        if (request == null) return;
        if (_saving[request.idempotencyKey] case final saving?) {
          // Send it once it is saved. enqueue() drops it when that fails.
          try {
            await saving;
          } catch (_) {}
          continue;
        }
        final ApiResponse<Object?> response;
        final mark = ReplayMark();
        try {
          response = await _replay(request, mark);
        } catch (e) {
          final statusCode = e is ApiException ? e.statusCode : null;
          if (statusCode == 401 && auth != null) {
            // The app signs these requests itself, so the write can still go
            // through with a new credential.
            if (auth!.driver.http == null) return;
            if ((e as ApiException).sessionEnded) {
              if (_tokenIsFresh) {
                await _remove(request);
                _reject(request, e);
              }
              return;
            }
            if (auth!.driver.http?.endSessionOnUnauthorized ?? false) {
              // While the app boots, nothing can end the session yet.
              if (!auth!.canEndSession()) return;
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
          if (mark.timedOut && _countTimeout(request) > maxTimeoutRetries) {
            debugPrint(
              'nimvello_offline got no answer in time to ${request.method} '
              '${request.path}. It stays queued until the next flush.',
            );
            return;
          }
          // Still offline, server error, or a transient client error
          // (408 Request Timeout / 429 Too Many Requests): halt and keep
          // the queue for a retry or the next reconnect.
          if (e is ApiException &&
              !e.sessionEnded &&
              (e.isConnectionError ||
                  statusCode == 408 ||
                  statusCode == 429 ||
                  (statusCode != null && statusCode >= 500))) {
            _scheduleRetry();
          }
          return;
        }
        _retries = 0;
        _timeouts = 0;
        await _remove(request);
        if (!response.success) {
          _reject(
            request,
            ApiException(
              message: response.message ?? 'Request refused',
              statusCode: response.statusCode,
              errors: response.errors,
            ),
          );
        }
      }
    } catch (error) {
      debugPrint('nimvello_offline stopped sending: $error');
    } finally {
      _flushing = null;
      _tokenIsFresh = false;
    }
  }

  /// How often in a row [request] got no answer in time.
  int _countTimeout(OfflineRequest request) {
    if (_timedOutKey != request.idempotencyKey) _timeouts = 0;
    _timedOutKey = request.idempotencyKey;
    return ++_timeouts;
  }

  void _reject(OfflineRequest request, ApiException error) {
    final onRejected = this.onRejected;
    if (onRejected != null) {
      try {
        onRejected(request, error);
      } catch (e) {
        debugPrint('nimvello_offline: onRejected failed: $e');
      }
      return;
    }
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
    try {
      await _persist();
    } catch (error) {
      // It can be sent again after a restart, under the same idempotency key.
      debugPrint('nimvello_offline could not save the queue: $error');
    }
  }

  Future<ApiResponse<Object?>> _replay(
    OfflineRequest request,
    ReplayMark mark,
  ) {
    var method = request.method.toUpperCase();
    if (!const {'PUT', 'PATCH', 'DELETE'}.contains(method)) method = 'POST';
    final send = switch (method) {
      'PUT' => api.put<Object?>,
      'PATCH' => api.patch<Object?>,
      'DELETE' => api.delete<Object?>,
      _ => api.post<Object?>,
    };
    final limit = api.dio.options.receiveTimeout;
    final header = idempotencyHeader;
    final options = Options(
      receiveTimeout:
          limit != null && limit > Duration.zero && limit < replayTimeout
          ? replayTimeout
          : null,
      headers: {
        if (header != null && request.idempotencyKey != null)
          header: request.idempotencyKey,
      },
      extra: {
        replayExtra: true,
        replayMarkExtra: mark,
        // The queue does the retrying.
        RetryInterceptor.autoKeyExtra: true,
      },
    );
    return api.withRequestOptions(
      options,
      () => send(
        request.path,
        data: request.data,
        userScoped: request.userScoped,
      ),
    );
  }

  Future<void> _persist() {
    return storage.setJson(_storageKey, {
      'items': pending.map((request) => request.toJson()).toList(),
    });
  }
}
