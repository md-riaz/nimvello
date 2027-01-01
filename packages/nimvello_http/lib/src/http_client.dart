import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:get/get.dart' hide FormData, MultipartFile, Response;

import 'api_client.dart';
import 'api_exception.dart';
import 'api_response.dart';
import 'api_interceptor.dart';
import 'decoding.dart';
import 'request_session.dart';
import 'response_config.dart';

/// Dio-backed HTTP requests, response decoding, and user-scoped cancellation.
class ApiHttpClient extends GetxService implements ApiClient {
  final ResponseConfig responseConfig;
  late final Dio dio;
  CancelToken _userCancelToken = CancelToken();

  final RequestSession? Function()? _session;

  /// Origins besides the base URL's that may receive the bearer token, such as
  /// `Uri.parse('https://files.example.com')`. Scheme, host, and port must all
  /// match. Only these parts of each entry are used.
  final Set<Uri> trustedOrigins;

  static const _tokenKey = '_nimvello_token';
  static const _bearerKey = '_nimvello_bearer';
  static const _sessionKey = '_nimvello_session';

  /// `false` in `RequestOptions.extra` of a request that is sent with
  /// `userScoped: false`, such as a login or a password reset. It belongs to no
  /// session: the token is not read for it, so it goes out although the token
  /// can't be read. Interceptors can read this, for example to not store such a
  /// request.
  static const userScopedExtra = 'nimvello_user_scoped';

  /// A `bool Function()` in `RequestOptions.extra`, asked once the token of the
  /// session is read. `false` cancels the request. A caller that sends for one
  /// user uses it, as a session can change its user while a request is made.
  static const sendIfExtra = 'nimvello_send_if';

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

  /// The options of a request that is being made. A user-scoped one belongs to
  /// the session that is open now, not when its interceptors run.
  Options _options(bool userScoped) {
    final next = _nextOptions;
    _nextOptions = null;
    return (next ?? Options()).copyWith(
      extra: {
        ...?next?.extra,
        if (userScoped)
          _sessionKey: _session?.call()
        else
          userScopedExtra: false,
      },
    );
  }

  ApiHttpClient({
    required String baseUrl,
    this.responseConfig = const ResponseConfig(),
    this._session,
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
          String? token;
          try {
            if (_trusts(options.uri)) {
              token = options.extra[_bearerKey] as String?;
              if (token == null && options.extra[userScopedExtra] != false) {
                // A request sent with [dio] directly is captured only here.
                final captured = options.extra.putIfAbsent(
                  _sessionKey,
                  () => _session?.call(),
                ) as RequestSession?;
                token = await captured?.credential();
                final sendIf = options.extra[sendIfExtra] as bool Function()?;
                // It must not go out as a guest's or the next user's.
                if ((captured?.hasEnded ?? false) ||
                    !(sendIf?.call() ?? true)) {
                  return handler.reject(
                    DioException(
                      requestOptions: options,
                      type: DioExceptionType.cancel,
                      message: 'The session of the request has ended.',
                    ),
                  );
                }
              }
            }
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
  @override
  void addInterceptor(ApiInterceptor interceptor) {
    if (dio.interceptors.contains(interceptor)) return;
    interceptor.onAttach(dio);
    dio.interceptors.add(interceptor);
  }

  @override
  void cancelUserScope([String reason = 'User session ended.']) {
    _userCancelToken.cancel(reason);
    _userCancelToken = CancelToken();
  }

  @override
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
      scope: userScoped ? _userCancelToken : null,
    );
  }

  @override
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
      scope: userScoped ? _userCancelToken : null,
    );
  }

  /// Sends a POST outside the user scope and cancels it after [limit]. A plain
  /// `Future.timeout` would leave the request running, and an interceptor that
  /// retries it later would do so after the caller gave up. It is sent with
  /// [token], or without one.
  @override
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
      // Only the timer cancels this request.
      throw _normalize(error, timedOut: cancelToken.isCancelled);
    } finally {
      timer.cancel();
    }
  }

  @override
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
      scope: userScoped ? _userCancelToken : null,
    );
  }

  @override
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
      scope: userScoped ? _userCancelToken : null,
    );
  }

  @override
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
      scope: userScoped ? _userCancelToken : null,
    );
  }

  /// Building [FormData] here keeps callers off the raw [dio] client while the
  /// base URL, auth header, cancellation and error handling still apply.
  @override
  Future<ApiResponse<T>> upload<T>(
    String path, {
    required T Function(Object? value) parser,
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
    // Both before the file is read: an upload belongs to the session that
    // started it.
    final scope = userScoped ? _userCancelToken : null;
    final options = _options(userScoped);
    final type = contentType != null ? DioMediaType.parse(contentType) : null;
    final MultipartFile file;
    try {
      file = bytes != null
          ? MultipartFile.fromBytes(
              bytes,
              filename: filename,
              contentType: type,
            )
          : await MultipartFile.fromFile(
              filePath!,
              filename: filename,
              contentType: type,
            );
    } catch (error, stackTrace) {
      Error.throwWithStackTrace(
        ApiException(message: 'The file could not be read.', cause: error),
        stackTrace,
      );
    }
    return _send<T>(
      () => dio.post<Object?>(
        path,
        data: FormData.fromMap({...fields, field: file}),
        onSendProgress: onSendProgress,
        cancelToken: scope,
        options: options,
      ),
      parser,
      scope: scope,
    );
  }

  /// [scope] is the user scope the request is sent in, or `null` outside of one.
  Future<ApiResponse<T>> _send<T>(
    Future<Response<Object?>> Function() request,
    T Function(Object? value)? parser, {
    required CancelToken? scope,
  }) async {
    try {
      final response = await request();
      return decodeResponse<T>(
        response.data,
        statusCode: response.statusCode,
        parser: parser,
        config: responseConfig,
      );
    } on DioException catch (error) {
      throw _normalize(error, sessionEnded: await _sessionEnded(error, scope));
    }
  }

  /// Whether the request that failed with [error] belonged to a session that is
  /// over. [scope] is the user scope it was sent in, or `null` outside of one.
  /// Reports a rejected token to the session that the request was made in.
  Future<bool> _sessionEnded(DioException error, CancelToken? scope) async {
    if (scope == null) return false;
    if (scope.isCancelled) return true;
    final options = error.requestOptions;
    final session = options.extra[_sessionKey];
    if (session is! RequestSession) return false;
    if (session.hasEnded) return true;
    final token = options.extra[_tokenKey];
    if (token is! String) return false;
    if (error.response?.statusCode != 401) return false;
    final api = Uri.parse(options.baseUrl);
    // A redirect can lead to another server, which refuses its own way.
    final target = options.uri.resolveUri(error.response!.realUri);
    for (final uri in [options.uri, target]) {
      if (uri.host != api.host || uri.port != api.port) return false;
    }
    return session.reject(token);
  }

  ApiException _normalize(
    DioException error, {
    bool sessionEnded = false,
    bool timedOut = false,
  }) => ApiException.fromDio(
    error,
    config: responseConfig,
    sessionEnded: sessionEnded,
    timedOut: timedOut,
  );
}
