import 'package:dio/dio.dart';
import 'package:get/get.dart' hide FormData, MultipartFile, Response;

import '../config/velora_config.dart';

import 'package:velora_storage/velora_storage.dart';

import 'api_exception.dart';
import 'api_response.dart';
import 'velora_api_interceptor.dart';

class VeloraApiService extends GetxService {
  final VeloraConfig config;
  final VeloraTokenStore storage;
  late final Dio dio;
  CancelToken _userCancelToken = CancelToken();

  VeloraApiService({
    required this.config,
    required this.storage,
    List<VeloraApiInterceptor> interceptors = const [],
  }) {
    dio = Dio(
      BaseOptions(
        baseUrl: config.apiBaseUrl,
        headers: const {'Accept': 'application/json'},
      ),
    );
    // Built-in auth token injector (always first).
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) async {
          final token = await storage.getToken();
          if (token != null && token.isNotEmpty) {
            options.headers['Authorization'] = 'Bearer $token';
          }
          handler.next(options);
        },
      ),
    );
    for (final interceptor in interceptors) {
      addInterceptor(interceptor);
    }
  }

  /// Add a [VeloraApiInterceptor] at runtime.
  ///
  /// Interceptors are called in the order they were added, after the
  /// built-in auth token injector. [VeloraApiInterceptor] extends Dio's
  /// [Interceptor] directly, so the instance itself is added to
  /// `dio.interceptors` — its identity and concrete type stay inspectable
  /// (e.g. `dio.interceptors.whereType<MyInterceptor>()`) instead of being
  /// hidden behind an anonymous `InterceptorsWrapper`.
  void addInterceptor(VeloraApiInterceptor interceptor) {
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
      ),
      parser,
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
      ),
      parser,
    );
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
      ),
      parser,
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
      ),
      parser,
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
      ),
      parser,
    );
  }

  /// Multipart file upload that returns the raw decoded response body (no
  /// success/data envelope unwrapping), so endpoints returning a flat record
  /// (e.g. a media object with `id` / `url`) work directly.
  ///
  /// Building [FormData] internally keeps callers (upload adapters) off the raw
  /// [dio] client while still applying the base URL, auth header, cancellation,
  /// and error normalization the service centralizes.
  Future<Map<String, dynamic>> uploadFile(
    String path, {
    required String filePath,
    String field = 'file',
    String? filename,
    String? contentType,
    Map<String, dynamic> fields = const {},
    void Function(int sent, int total)? onSendProgress,
    bool userScoped = true,
  }) async {
    final formData = FormData.fromMap({
      ...fields,
      field: await MultipartFile.fromFile(
        filePath,
        filename: filename,
        contentType: contentType != null
            ? DioMediaType.parse(contentType)
            : null,
      ),
    });
    try {
      final response = await dio.post<Object?>(
        path,
        data: formData,
        onSendProgress: onSendProgress,
        cancelToken: userScoped ? _userCancelToken : null,
      );
      final data = response.data;
      if (data is Map<String, dynamic>) return data;
      if (data is Map) return Map<String, dynamic>.from(data);
      return <String, dynamic>{};
    } on DioException catch (error) {
      throw _normalize(error);
    }
  }

  Future<ApiResponse<T>> _send<T>(
    Future<Response<Object?>> Function() request,
    T Function(Object? value)? parser,
  ) async {
    try {
      final response = await request();
      final r = config.response;
      return ApiResponse<T>.fromJson(
        response.data,
        statusCode: response.statusCode,
        parser: parser,
        successKey: r.successKey,
        dataKey: r.dataKey,
        messageKey: r.messageKey,
        errorsKey: r.errorsKey,
      );
    } on DioException catch (error) {
      throw _normalize(error);
    }
  }

  ApiException _normalize(DioException error) {
    final response = error.response;
    final data = response?.data;
    final r = config.response;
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
      );
    }
    return ApiException(
      message: error.message ?? 'Request failed',
      statusCode: response?.statusCode,
      isConnectionError: isConnectionError,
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
