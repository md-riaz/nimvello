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
/// A request made while a sign-in runs is never queued either.
///
/// A request with `userScoped: false` is never queued, unless its path is in
/// [unscopedPathsToQueue]: a registration or a password reset carries secrets.
///
/// Every write that it can queue carries an `Idempotency-Key` header, or the one
/// that [OfflineRequestQueue.idempotencyHeader] names, which the replays send
/// again. A header added here doesn't make `RetryInterceptor` repeat the write.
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
  static const _idempotencyKey = '_nimvello_offline_key';
  static const _signInKey = '_nimvello_offline_sign_in';

  @override
  void onRequest(RequestOptions options, RequestInterceptorHandler handler) {
    // The session can end before the request fails or is retried.
    options.extra.putIfAbsent(_userKey, () => queue.currentOwner);
    // A custom driver's sign-in can carry a password, and nothing tells its
    // request from another.
    if (queue.auth?.isSigningIn ?? false) options.extra[_signInKey] = true;
    // The first attempt can reach the server and still fail here.
    if (_canQueue(options)) {
      final key = options.extra.putIfAbsent(_idempotencyKey, uuid);
      final header = queue.idempotencyHeader;
      if (header != null && !options.headers.containsKey(header)) {
        options.headers[header] = key;
        options.extra[RetryInterceptor.autoKeyExtra] = true;
      }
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
        id: '${DateTime.now().microsecondsSinceEpoch}-${_path(options)}',
        method: options.method.toUpperCase(),
        path: _path(options),
        data: options.data,
        createdAt: DateTime.now(),
        userScoped: options.extra[ApiHttpClient.userScopedExtra] != false,
        userId: options.extra[_userKey] as String?,
        idempotencyKey:
            (options.headers[queue.idempotencyHeader ??
                        defaultIdempotencyHeader] ??
                    options.extra[_idempotencyKey])
                ?.toString(),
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

  /// The path as the caller gave it: a replay runs the interceptors again.
  String _path(RequestOptions options) =>
      options.extra[ApiHttpClient.requestPathExtra] as String? ?? options.path;

  /// Whether a failed [options] goes to the queue. A replay is there already.
  bool _canQueue(RequestOptions options) {
    final data = options.data;
    return _writeMethods.contains(options.method.toUpperCase()) &&
        options.extra[replayExtra] != true &&
        options.extra[_signInKey] != true &&
        !excludedPaths.contains(options.path) &&
        !excludedPaths.contains(_path(options)) &&
        (options.extra[ApiHttpClient.userScopedExtra] != false ||
            unscopedPathsToQueue.contains(_path(options))) &&
        (shouldQueue?.call(options) ?? true) &&
        (data == null ||
            data is Map ||
            data is List ||
            data is String ||
            data is num ||
            data is bool);
  }
}
