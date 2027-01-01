import 'package:dio/dio.dart';
import 'package:logger/logger.dart';

/// Base class for Nimvello HTTP interceptors. Override only the methods you need;
/// the defaults pass everything through unchanged.
///
/// Register interceptors at boot time:
/// ```dart
/// await Nimvello.boot(
///   config: config,
///   interceptors: [ApiLogInterceptor(), RetryInterceptor()],
/// );
/// ```
///
/// Or add them at runtime:
/// ```dart
/// Nimvello.api.addInterceptor(MyCustomInterceptor());
/// ```
abstract class ApiInterceptor extends Interceptor {
  const ApiInterceptor();

  /// Called once when the interceptor is attached to a [Dio] instance.
  /// Override to capture the [Dio] reference (e.g. for retry logic).
  // ignore: use_setters_to_change_properties
  void onAttach(Dio dio) {}

  @override
  void onRequest(RequestOptions options, RequestInterceptorHandler handler) =>
      handler.next(options);

  @override
  void onResponse(
    Response<dynamic> response,
    ResponseInterceptorHandler handler,
  ) => handler.next(response);

  @override
  void onError(DioException err, ErrorInterceptorHandler handler) =>
      handler.next(err);
}

// ---------------------------------------------------------------------------

/// Pretty-prints every request and response to the console.
///
/// Recommended for debug builds only:
/// ```dart
/// if (kDebugMode) interceptors.add(ApiLogInterceptor()),
/// ```
class ApiLogInterceptor extends ApiInterceptor {
  final Logger _log;

  ApiLogInterceptor({Logger? logger})
    : _log = logger ?? Logger(printer: PrettyPrinter(methodCount: 0));

  @override
  void onRequest(RequestOptions options, RequestInterceptorHandler handler) {
    _log.d('→ ${options.method} ${options.path}');
    handler.next(options);
  }

  @override
  void onResponse(
    Response<dynamic> response,
    ResponseInterceptorHandler handler,
  ) {
    _log.d('← ${response.statusCode} ${response.requestOptions.path}');
    handler.next(response);
  }

  @override
  void onError(DioException err, ErrorInterceptorHandler handler) {
    _log.e(
      '✗ ${err.requestOptions.method} ${err.requestOptions.path}',
      error: err.message,
    );
    handler.next(err);
  }
}

// ---------------------------------------------------------------------------

/// Retries failed requests on network / timeout errors.
///
/// Only retries connection-level failures (no server response). Errors with a
/// server response (4xx, 5xx) are passed through immediately.
///
/// A write that failed this way may still have reached the server, so only GET,
/// HEAD and OPTIONS requests are repeated. A [Stream] or [FormData] body cannot
/// be sent twice, so a request with one is never retried. Writes that have to
/// arrive go through the outbox of `nimvello_offline`.
///
/// ```dart
/// RetryInterceptor(maxAttempts: 3, delay: Duration(seconds: 2))
/// ```
class RetryInterceptor extends ApiInterceptor {
  static const _attemptKey = '_nimvello_retry';
  static const _safeMethods = {'GET', 'HEAD', 'OPTIONS'};

  final int maxAttempts;
  final Duration delay;
  late Dio _dio;

  RetryInterceptor({
    this.maxAttempts = 3,
    this.delay = const Duration(seconds: 1),
  });

  @override
  void onAttach(Dio dio) => _dio = dio;

  @override
  void onError(DioException err, ErrorInterceptorHandler handler) async {
    final isRetryable =
        err.type == DioExceptionType.connectionError ||
        err.type == DioExceptionType.connectionTimeout ||
        err.type == DioExceptionType.sendTimeout ||
        err.type == DioExceptionType.receiveTimeout;

    final options = err.requestOptions;
    final attempts = (options.extra[_attemptKey] as int?) ?? 0;
    if (!isRetryable || attempts >= maxAttempts || !_mayRepeat(options)) {
      handler.next(err);
      return;
    }

    await Future<void>.delayed(delay * (attempts + 1));
    options.extra[_attemptKey] = attempts + 1;

    try {
      handler.resolve(await _dio.fetch<dynamic>(options));
    } on DioException catch (retryErr) {
      // `unknown` means the request could not be replayed, which says less
      // than the failure that started it.
      handler.next(retryErr.type == DioExceptionType.unknown ? err : retryErr);
    } catch (_) {
      handler.next(err);
    }
  }

  bool _mayRepeat(RequestOptions options) =>
      _safeMethods.contains(options.method.toUpperCase()) &&
      options.data is! Stream &&
      options.data is! FormData;
}
