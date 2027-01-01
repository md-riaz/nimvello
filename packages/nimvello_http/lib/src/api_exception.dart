import 'package:dio/dio.dart';
import 'package:nimvello_core/nimvello_core.dart';

import 'decoding.dart';
import 'response_config.dart';

class ApiException implements FailureSource {
  final String message;
  final int? statusCode;
  final Map<String, List<String>> errors;

  /// `true` when this exception was normalized from a connection-level
  /// `DioException` -- the request never reached the server at all (DNS /
  /// connect failure, unreachable host, or a connect/send/receive timeout)
  /// -- as opposed to a well-formed HTTP error response (e.g. a 404/500,
  /// which *did* reach the server) or any other normalized `DioException`.
  ///
  /// `ApiHttpClient` sets this from the originating `DioException`'s
  /// `DioExceptionType` before that type information would otherwise be
  /// discarded. Callers that need to distinguish "offline" from "server
  /// said no" (e.g. `nimvello_db`'s cache-fallback logic) should key off this
  /// flag rather than re-deriving it from `statusCode == null`, which is
  /// also true for other, unrelated normalized errors (e.g. a cancelled
  /// request).
  final bool isConnectionError;

  /// `true` when no answer came in time. A `DioException` timeout sets
  /// [isConnectionError] too.
  final bool isTimeout;

  /// `true` when the request belonged to a user session that is over: the
  /// server rejected its token, or `ApiHttpClient.cancelUserScope` cancelled
  /// it. The user is on the way to the login page, so there is nothing to
  /// report about this one request.
  final bool sessionEnded;

  /// The error behind this one, when there is one: what a parser threw while
  /// reading a response, why the token of a request could not be read, or what
  /// the connection reported.
  final Object? cause;

  const ApiException({
    required this.message,
    this.statusCode,
    this.errors = const {},
    this.isConnectionError = false,
    this.isTimeout = false,
    this.sessionEnded = false,
    this.cause,
  });

  /// The exception of a request that a [Dio] failed, as `ApiHttpClient` throws
  /// it. Use it for a request that you send with a [Dio] of your own.
  factory ApiException.fromDio(
    DioException error, {
    ResponseConfig config = const ResponseConfig(),
    bool sessionEnded = false,
    bool timedOut = false,
  }) {
    // The request never reached the server, or no answer came in time.
    const timeouts = {
      DioExceptionType.connectionTimeout,
      DioExceptionType.receiveTimeout,
      DioExceptionType.sendTimeout,
    };
    return errorFromResponse(
      error.response?.data,
      config: config,
      statusCode: error.response?.statusCode,
      fallbackMessage: error.message,
      isConnectionError:
          error.type == DioExceptionType.connectionError ||
          timeouts.contains(error.type),
      isTimeout: timedOut || timeouts.contains(error.type),
      sessionEnded: sessionEnded,
      cause: error.error,
    );
  }

  @override
  NimvelloFailure toFailure([StackTrace? stackTrace]) {
    final status = statusCode;
    if (sessionEnded || status == 401 || status == 403) {
      return UnauthorizedFailure(this, stackTrace, status);
    }
    if (isTimeout || status == 408) return TimeoutFailure(this, stackTrace);
    if (isConnectionError) return NetworkFailure(this, stackTrace);
    if (status == 422 || (errors.isNotEmpty && (status ?? 0) < 500)) {
      return ValidationFailure(this, stackTrace, errors);
    }
    if (status != null && status >= 400) {
      return ServerFailure(this, stackTrace, status);
    }
    // A request whose token could not be read carries the storage's error.
    if (cause case final Object error
        when NimvelloFailure.from(error) is StorageUnavailableFailure) {
      return StorageUnavailableFailure(this, stackTrace);
    }
    return UnexpectedFailure(this, stackTrace);
  }

  @override
  String toString() => message;
}
