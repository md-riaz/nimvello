import 'package:dio/dio.dart';
import 'package:nimvello_http/nimvello_http.dart';

/// Set to `true` in `RequestOptions.extra` of a request that the queue replays.
const replayExtra = 'nimvello_offline_replay';

/// The `RequestOptions.extra` entry that holds the [ReplayMark] of a replay.
const replayMarkExtra = 'nimvello_offline_replay_mark';

/// The header that names a write, so that the server applies it only once.
const defaultIdempotencyHeader = 'Idempotency-Key';

/// What happened to one replay.
class ReplayMark {
  /// Whether the server didn't answer in time.
  bool timedOut = false;
}

/// Notes on the [ReplayMark] what `ApiException` can't tell.
class ReplayStamp extends ApiInterceptor {
  const ReplayStamp();

  @override
  void onError(DioException err, ErrorInterceptorHandler handler) {
    final mark = err.requestOptions.extra[replayMarkExtra];
    if (mark is ReplayMark && err.type == DioExceptionType.receiveTimeout) {
      mark.timedOut = true;
    }
    handler.next(err);
  }
}
