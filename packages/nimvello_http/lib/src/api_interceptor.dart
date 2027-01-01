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
/// HEAD, OPTIONS, and TRACE are repeated by default. Another request is retried
/// if it carries an `Idempotency-Key` header (unless [autoKeyExtra] says that
/// the caller didn't set it), sets [retryKey] in its `extra`,
/// or [retryNonIdempotent] is on. A [FormData] body is cloned for each attempt.
/// A raw [Stream] body cannot be sent twice and is never retried.
///
/// ```dart
/// RetryInterceptor(maxAttempts: 3, delay: Duration(seconds: 2))
/// ```
class RetryInterceptor extends ApiInterceptor {
  /// Set to `true` in `Options.extra` to retry one request that is not safe to
  /// repeat by its method.
  static const retryKey = 'nimvello.retry';

  /// Set to `true` in `RequestOptions.extra` by code that adds an
  /// `Idempotency-Key` header to requests on its own, such as the offline
  /// outbox. That header then doesn't allow a retry.
  static const autoKeyExtra = 'nimvello.auto_idempotency_key';

  static const _attemptKey = '_nimvello_retry';
  static const _safeMethods = {'GET', 'HEAD', 'OPTIONS', 'TRACE'};

  final int maxAttempts;
  final Duration delay;

  /// Retries every method. Turn it on only if the server tolerates repeats.
  final bool retryNonIdempotent;
  late Dio _dio;

  RetryInterceptor({
    this.maxAttempts = 3,
    this.delay = const Duration(seconds: 1),
    this.retryNonIdempotent = false,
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
      final data = options.data;
      if (data is FormData && data.isFinalized) {
        options.data = await _replay(data);
      }
      handler.resolve(await _dio.fetch<dynamic>(options));
    } on DioException catch (retryErr) {
      // `unknown` means the request could not be replayed, which says less
      // than the failure that started it.
      handler.next(retryErr.type == DioExceptionType.unknown ? err : retryErr);
    } catch (_) {
      handler.next(err);
    }
  }

  Future<FormData> _replay(FormData data) async {
    // dio drops an error thrown while it builds a multipart body and sends the
    // request without it, so find out first that each file can still be read.
    for (final file in data.files) {
      await for (final _ in file.value.clone().finalize()) {
        break;
      }
    }
    return data.clone();
  }

  bool _mayRepeat(RequestOptions options) {
    if (options.data is Stream) return false;
    return retryNonIdempotent ||
        _safeMethods.contains(options.method.toUpperCase()) ||
        options.extra[retryKey] == true ||
        (options.extra[autoKeyExtra] != true &&
            options.headers.keys.any(
              (key) => key.toLowerCase() == 'idempotency-key',
            ));
  }
}
