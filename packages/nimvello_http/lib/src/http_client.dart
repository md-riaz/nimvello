import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:get/get.dart' hide FormData, MultipartFile, Response;

import 'api_exception.dart';
import 'api_response.dart';
import 'api_interceptor.dart';
import 'response_config.dart';

/// Dio-backed HTTP requests, response decoding, and user-scoped cancellation.
class ApiHttpClient extends GetxService {
  final ResponseConfig responseConfig;
  late final Dio dio;
  CancelToken _userCancelToken = CancelToken();

  /// Called with the token of a user-scoped request that the server answered
  /// with a 401, after every interceptor had a chance to recover from it.
  /// Requests without a token, outside the user scope, or to another server
  /// say nothing about the session and don't call it.
  ///
  /// Completes with whether the session is over, which becomes
  /// [ApiException.sessionEnded]. The failed request waits for the answer.
  Future<bool> Function(String token)? onUnauthorized;

  /// Origins besides the base URL's that may receive the bearer token, such as
  /// `Uri.parse('https://files.example.com')`. Scheme, host, and port must all
  /// match. Only these parts of each entry are used.
  final Set<Uri> trustedOrigins;

  static const _tokenKey = '_nimvello_token';
  static const _bearerKey = '_nimvello_bearer';

  /// `false` in `RequestOptions.extra` of a request that is sent with
  /// `userScoped: false`, such as a login or a password reset. It belongs to no
  /// session: the token is not read for it, so it goes out although the token
  /// can't be read. Interceptors can read this, for example to not store such a
  /// request.
  static const userScopedExtra = 'nimvello_user_scoped';

  /// The path that a request was made with, in `RequestOptions.extra`, before
  /// any interceptor changed it.
  static const requestPathExtra = 'nimvello_request_path';

  Options? _nextOptions;

  /// Runs [send], whose first request through this class is sent with
  /// [options]. Only their `extra`, `headers` and timeouts are meant for this.
  /// The request must be made before [send] first waits.
  R withRequestOptions<R>(Options options, R Function() send) {
    _nextOptions = options;
    try {
      return send();
    } finally {
      _nextOptions = null;
    }
  }

  Options? _options(bool userScoped) {
    final next = _nextOptions;
    _nextOptions = null;
    if (userScoped) return next;
    return (next ?? Options()).copyWith(
      extra: {...?next?.extra, userScopedExtra: false},
    );
  }

  ApiHttpClient({
    required String baseUrl,
    this.responseConfig = const ResponseConfig(),
    Future<String?> Function()? readToken,
    List<ApiInterceptor> interceptors = const [],
    Iterable<Uri> trustedOrigins = const [],
    Duration? connectTimeout = const Duration(seconds: 15),
    Duration? receiveTimeout = const Duration(seconds: 30),
    Duration? sendTimeout = const Duration(seconds: 30),
  }) : trustedOrigins = {...trustedOrigins} {
    dio = Dio(
      BaseOptions(
        baseUrl: baseUrl,
        headers: const {'Accept': 'application/json'},
        connectTimeout: connectTimeout,
        receiveTimeout: receiveTimeout,
        sendTimeout: sendTimeout,
      ),
    );
    // Built-in auth token injector (always first).
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) async {
          options.extra.putIfAbsent(requestPathExtra, () => options.path);
          _spareTransfers(options);
          final String? token;
          try {
            token = !_trusts(options.uri)
                ? null
                : options.extra[_bearerKey] as String? ??
                      (options.extra[userScopedExtra] == false
                          ? null
                          : await readToken?.call());
          } catch (error, stackTrace) {
            // Dio waits for the handler: an error that only escapes this
            // callback would leave the request hanging.
            return handler.reject(
              DioException(
                requestOptions: options,
                error: error,
                stackTrace: stackTrace,
                message: 'The token of the request could not be read.',
              ),
            );
          }
          if (token != null && token.isNotEmpty) {
            options.headers['Authorization'] = 'Bearer $token';
            options.extra[_tokenKey] = token;
          }
          handler.next(options);
        },
      ),
    );
    for (final interceptor in interceptors) {
      addInterceptor(interceptor);
    }
  }

  /// Drops the inherited timeouts that would cut off a slow but healthy
  /// transfer. Timeouts set on the request itself are kept.
  void _spareTransfers(RequestOptions options) {
    final data = options.data;
    final upload = data is FormData || data is Stream || data is List<int>;
    final download =
        options.responseType == ResponseType.bytes ||
        options.responseType == ResponseType.stream;
    // dart:io counts the send timeout over the whole body, and without a body
    // there is nothing to time.
    if ((upload || data == null || kIsWeb) &&
        options.sendTimeout == dio.options.sendTimeout) {
      options.sendTimeout = Duration.zero;
    }
    // A server may take long to process an upload, and a stream such as
    // server-sent events can stay silent. A browser also counts the connect and
    // receive timeouts over the whole request.
    if ((upload ||
            options.responseType == ResponseType.stream ||
            (kIsWeb && download)) &&
        options.receiveTimeout == dio.options.receiveTimeout) {
      options.receiveTimeout = Duration.zero;
    }
    if (kIsWeb &&
        (upload || download) &&
        options.connectTimeout == dio.options.connectTimeout) {
      options.connectTimeout = Duration.zero;
    }
  }

  bool _trusts(Uri target) {
    final base = Uri.parse(dio.options.baseUrl);
    return _sameOrigin(target, base) ||
        trustedOrigins.any((origin) => _sameOrigin(target, origin));
  }

  static bool _sameOrigin(Uri a, Uri b) {
    // A relative web base URL is resolved against the page.
    final first = Uri.base.resolveUri(a);
    final second = Uri.base.resolveUri(b);
    return first.scheme == second.scheme &&
        first.host == second.host &&
        first.port == second.port;
  }

  /// Add a [ApiInterceptor] at runtime.
  ///
  /// Interceptors are called in the order they were added, after the
  /// built-in auth token injector. [ApiInterceptor] extends Dio's
  /// [Interceptor] directly, so the instance itself is added to
  /// `dio.interceptors` — its identity and concrete type stay inspectable
  /// (e.g. `dio.interceptors.whereType<MyInterceptor>()`) instead of being
  /// hidden behind an anonymous `InterceptorsWrapper`.
  void addInterceptor(ApiInterceptor interceptor) {
    interceptor.onAttach(dio);
    dio.interceptors.add(interceptor);
  }

  void cancelUserScope([String reason = 'User session ended.']) {
    _userCancelToken.cancel(reason);
    _userCancelToken = CancelToken();
  }

  Future<ApiResponse<T>> get<T>(
    String path, {
    Map<String, dynamic>? queryParameters,
    T Function(Object? value)? parser,
    bool userScoped = true,
  }) {
    return _send<T>(
      () => dio.get<Object?>(
        path,
        queryParameters: queryParameters,
        cancelToken: userScoped ? _userCancelToken : null,
        options: _options(userScoped),
      ),
      parser,
      userScoped: userScoped,
    );
  }

  Future<ApiResponse<T>> post<T>(
    String path, {
    Object? data,
    T Function(Object? value)? parser,
    bool userScoped = true,
  }) {
    return _send<T>(
      () => dio.post<Object?>(
        path,
        data: data,
        cancelToken: userScoped ? _userCancelToken : null,
        options: _options(userScoped),
      ),
      parser,
      userScoped: userScoped,
    );
  }

  /// Sends a POST outside the user scope and cancels it after [limit]. A plain
  /// `Future.timeout` would leave the request running, and an interceptor that
  /// retries it later would send whichever token is stored by then. With a
  /// [token], that one is sent instead of the stored one.
  Future<void> postWithin(Duration limit, String path, {String? token}) async {
    final cancelToken = CancelToken();
    final timer = Timer(limit, () => cancelToken.cancel('No answer in time.'));
    try {
      await dio.post<Object?>(
        path,
        cancelToken: cancelToken,
        options: Options(extra: {userScopedExtra: false, _bearerKey: ?token}),
      );
    } on DioException catch (error) {
      throw _normalize(error);
    } finally {
      timer.cancel();
    }
  }

  Future<ApiResponse<T>> put<T>(
    String path, {
    Object? data,
    T Function(Object? value)? parser,
    bool userScoped = true,
  }) {
    return _send<T>(
      () => dio.put<Object?>(
        path,
        data: data,
        cancelToken: userScoped ? _userCancelToken : null,
        options: _options(userScoped),
      ),
      parser,
      userScoped: userScoped,
    );
  }

  Future<ApiResponse<T>> patch<T>(
    String path, {
    Object? data,
    T Function(Object? value)? parser,
    bool userScoped = true,
  }) {
    return _send<T>(
      () => dio.patch<Object?>(
        path,
        data: data,
        cancelToken: userScoped ? _userCancelToken : null,
        options: _options(userScoped),
      ),
      parser,
      userScoped: userScoped,
    );
  }

  Future<ApiResponse<T>> delete<T>(
    String path, {
    Object? data,
    T Function(Object? value)? parser,
    bool userScoped = true,
  }) {
    return _send<T>(
      () => dio.delete<Object?>(
        path,
        data: data,
        cancelToken: userScoped ? _userCancelToken : null,
        options: _options(userScoped),
      ),
      parser,
      userScoped: userScoped,
    );
  }

  /// Multipart file upload that returns the raw decoded response body (no
  /// success/data envelope unwrapping), so endpoints returning a flat record
  /// (e.g. a media object with `id` / `url`) work directly.
  ///
  /// Pass either [filePath] or, where there is no file to read (as on the web),
  /// [bytes] with a [filename].
  ///
  /// Building [FormData] internally keeps callers (upload adapters) off the raw
  /// [dio] client while still applying the base URL, auth header, cancellation,
  /// and error normalization the service centralizes.
  Future<Map<String, dynamic>> uploadFile(
    String path, {
    String? filePath,
    Uint8List? bytes,
    String field = 'file',
    String? filename,
    String? contentType,
    Map<String, dynamic> fields = const {},
    void Function(int sent, int total)? onSendProgress,
    bool userScoped = true,
  }) async {
    if ((filePath == null) == (bytes == null)) {
      throw ArgumentError('Pass either filePath or bytes.');
    }
    final scope = userScoped ? _userCancelToken : null;
    final type = contentType != null ? DioMediaType.parse(contentType) : null;
    final formData = FormData.fromMap({
      ...fields,
      field: bytes != null
          ? MultipartFile.fromBytes(
              bytes,
              filename: filename,
              contentType: type,
            )
          : await MultipartFile.fromFile(
              filePath!,
              filename: filename,
              contentType: type,
            ),
    });
    try {
      final response = await dio.post<Object?>(
        path,
        data: formData,
        onSendProgress: onSendProgress,
        cancelToken: scope,
        options: _options(userScoped),
      );
      final data = response.data;
      if (data is Map<String, dynamic>) return data;
      if (data is Map) return Map<String, dynamic>.from(data);
      return <String, dynamic>{};
    } on DioException catch (error) {
      throw _normalize(error, sessionEnded: await _sessionEnded(error, scope));
    }
  }

  Future<ApiResponse<T>> _send<T>(
    Future<Response<Object?>> Function() request,
    T Function(Object? value)? parser, {
    required bool userScoped,
  }) async {
    final scope = userScoped ? _userCancelToken : null;
    try {
      final response = await request();
      return _decode<T>(response, parser);
    } on DioException catch (error) {
      throw _normalize(error, sessionEnded: await _sessionEnded(error, scope));
    }
  }

  ApiResponse<T> _decode<T>(
    Response<Object?> response,
    T Function(Object? value)? parser,
  ) {
    final r = responseConfig;
    try {
      return ApiResponse<T>.fromJson(
        response.data,
        statusCode: response.statusCode,
        parser: parser,
        successKey: r.successKey,
        dataKey: r.dataKey,
        messageKey: r.messageKey,
        errorsKey: r.errorsKey,
      );
    } on ApiException {
      rethrow;
    } catch (error, stackTrace) {
      Error.throwWithStackTrace(
        ApiException(
          message: 'The server response could not be read.',
          statusCode: response.statusCode,
          cause: error,
        ),
        stackTrace,
      );
    }
  }

  /// Whether the request that failed with [error] belonged to a session that is
  /// over. [scope] is the user scope it was sent in, or `null` outside of one.
  /// Reports a rejected token to [onUnauthorized].
  Future<bool> _sessionEnded(DioException error, CancelToken? scope) async {
    if (scope == null) return false;
    if (scope.isCancelled) return true;
    final report = onUnauthorized;
    final options = error.requestOptions;
    final token = options.extra[_tokenKey];
    if (report == null || token is! String) return false;
    if (error.response?.statusCode != 401) return false;
    final api = Uri.parse(options.baseUrl);
    // A redirect can lead to another server, which refuses its own way.
    final target = options.uri.resolveUri(error.response!.realUri);
    for (final uri in [options.uri, target]) {
      if (uri.host != api.host || uri.port != api.port) return false;
    }
    return report(token);
  }

  ApiException _normalize(DioException error, {bool sessionEnded = false}) {
    final response = error.response;
    final data = response?.data;
    final r = responseConfig;
    final isConnectionError = _connectionErrorTypes.contains(error.type);
    if (data is Map<String, dynamic>) {
      return ApiException(
        message:
            data[r.messageKey]?.toString() ?? error.message ?? 'Request failed',
        statusCode: response?.statusCode,
        errors: ApiResponse<Object?>.fromJson(
          data,
          messageKey: r.messageKey,
          errorsKey: r.errorsKey,
        ).errors,
        isConnectionError: isConnectionError,
        sessionEnded: sessionEnded,
      );
    }
    return ApiException(
      message: error.message ?? 'Request failed',
      statusCode: response?.statusCode,
      isConnectionError: isConnectionError,
      sessionEnded: sessionEnded,
      cause: error.error,
    );
  }
}

/// [DioExceptionType]s that mean "the request never reached the server" --
/// mirrored by [ApiException.isConnectionError] so callers can recognize a
/// connection-level failure even after it's been normalized away from the
/// original [DioException].
const _connectionErrorTypes = {
  DioExceptionType.connectionError,
  DioExceptionType.connectionTimeout,
  DioExceptionType.receiveTimeout,
  DioExceptionType.sendTimeout,
};
