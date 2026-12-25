import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:nimvello_http/nimvello_http.dart';

import 'offline_request.dart';
import 'offline_request_queue.dart';
import 'replay.dart';
import 'uuid.dart';

const _writeMethods = {'POST', 'PUT', 'PATCH', 'DELETE'};

/// Queues write requests (POST/PUT/PATCH/DELETE) that fail with a
/// connection-level error (no server response reached), so they can be
/// replayed once connectivity is restored.
///
/// The original error is still passed through via `handler.next(err)` — the
/// caller sees the failure immediately (e.g. to show "saved offline" UI);
/// the write itself is queued in the background for [OfflineRequestQueue]
/// to replay.
///
/// A request with `userScoped: false` is never queued, unless its path is in
/// [unscopedPathsToQueue]: a registration or a password reset carries secrets.
///
/// Every write that it can queue carries an `Idempotency-Key` header, which the
/// replays send again.
class OfflineQueueInterceptor extends ApiInterceptor {
  final OfflineRequestQueue queue;

  /// Request paths that must never be queued (e.g. auth login/logout/me
  /// endpoints) — replaying them later could resend plaintext credentials or
  /// revoke the wrong session under a different bearer token.
  final Set<String> excludedPaths;

  /// Optional user-supplied predicate for additional exclusion logic. Return
  /// `false` to skip queuing a given request; `null` (the default) queues
  /// everything not otherwise excluded.
  final bool Function(RequestOptions options)? shouldQueue;

  /// Paths that are queued although they are sent with `userScoped: false`.
  /// Their body is stored as plain text, so never add one that carries a
  /// password or a token.
  final Set<String> unscopedPathsToQueue;

  OfflineQueueInterceptor(
    this.queue, {
    this.unscopedPathsToQueue = const {},
    this.excludedPaths = const {},
    this.shouldQueue,
  });

  static const _userKey = '_nimvello_offline_user';

  @override
  void onRequest(RequestOptions options, RequestInterceptorHandler handler) {
    // The session can end before the request fails or is retried.
    options.extra.putIfAbsent(_userKey, () => queue.currentOwner);
    // The first attempt can reach the server and still fail here.
    if (_canQueue(options)) {
      options.headers.putIfAbsent(idempotencyHeader, uuid);
    }
    handler.next(options);
  }

  @override
  void onError(DioException err, ErrorInterceptorHandler handler) {
    final isConnectionFailure =
        err.type == DioExceptionType.connectionError ||
        err.type == DioExceptionType.connectionTimeout ||
        err.type == DioExceptionType.sendTimeout;
    final options = err.requestOptions;

    if (isConnectionFailure && _canQueue(options)) {
      final request = OfflineRequest(
        id: '${DateTime.now().microsecondsSinceEpoch}-${options.path}',
        method: options.method.toUpperCase(),
        path: options.path,
        data: options.data,
        createdAt: DateTime.now(),
        userId: options.extra[_userKey] as String?,
        idempotencyKey: options.headers[idempotencyHeader]?.toString(),
      );
      // Fire-and-forget: persisting the queue must not delay error
      // propagation to the caller.
      unawaited(
        queue.enqueue(request).catchError((Object error) {
          debugPrint(
            'nimvello_offline could not queue ${request.method} '
            '${request.path}: $error',
          );
        }),
      );
    }

    handler.next(err);
  }

  /// Whether a failed [options] goes to the queue. A replay is there already.
  bool _canQueue(RequestOptions options) {
    final data = options.data;
    return _writeMethods.contains(options.method.toUpperCase()) &&
        options.extra[replayExtra] != true &&
        !excludedPaths.contains(options.path) &&
        (options.extra[ApiHttpClient.userScopedExtra] != false ||
            unscopedPathsToQueue.contains(options.path)) &&
        (shouldQueue?.call(options) ?? true) &&
        (data == null ||
            data is Map ||
            data is List ||
            data is String ||
            data is num ||
            data is bool);
  }
}
