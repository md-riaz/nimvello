import 'dart:async';

import 'package:dio/dio.dart';
import 'package:nimvello_http/nimvello_http.dart';

/// Set to `true` in `RequestOptions.extra` of a request that the queue replays.
const replayExtra = 'nimvello_offline_replay';

/// The header that names a write, so that the server applies it only once.
const idempotencyHeader = 'Idempotency-Key';

const _markKey = #nimvelloOfflineReplay;

/// The request that the queue is about to send.
class ReplayMark {
  final String method;
  final String path;
  final String? idempotencyKey;
  bool _used = false;

  ReplayMark(this.method, this.path, this.idempotencyKey);
}

/// Runs [send], whose request [ReplayStamp] then marks as [mark]. A zone keeps
/// the mark away from the requests that the rest of the app makes meanwhile.
Future<R> replaying<R>(ReplayMark mark, Future<R> Function() send) =>
    runZoned(send, zoneValues: {_markKey: mark});

/// Marks the replayed requests and adds their [idempotencyHeader].
class ReplayStamp extends ApiInterceptor {
  const ReplayStamp();

  @override
  void onRequest(RequestOptions options, RequestInterceptorHandler handler) {
    final mark = Zone.current[_markKey];
    // Only the first match: another interceptor can send requests of its own.
    if (mark is ReplayMark &&
        !mark._used &&
        mark.method == options.method.toUpperCase() &&
        mark.path == options.path) {
      mark._used = true;
      options.extra[replayExtra] = true;
      if (mark.idempotencyKey case final key?) {
        options.headers[idempotencyHeader] = key;
      }
    }
    handler.next(options);
  }
}
