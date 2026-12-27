import 'dart:collection';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';

import 'api_client.dart';
import 'api_exception.dart';
import 'api_interceptor.dart';
import 'api_response.dart';
import 'decoding.dart';
import 'response_config.dart';

/// A request that a [FakeApiClient] received.
final class FakeApiRequest {
  const FakeApiRequest({
    required this.method,
    required this.path,
    this.data,
    this.queryParameters,
    this.userScoped = true,
    this.file,
    this.token,
  });

  /// `GET`, `POST`, `PUT`, `PATCH` or `DELETE`. An upload is a `POST`.
  final String method;
  final String path;

  /// The body as it was passed. The fields of an upload.
  final Object? data;
  final Map<String, dynamic>? queryParameters;
  final bool userScoped;

  /// The file of an upload, else null.
  final FakeUpload? file;

  /// The token that [ApiClient.postWithin] was given.
  final String? token;

  @override
  String toString() => '$method $path';
}

/// The file part of an upload that a [FakeApiClient] received.
final class FakeUpload {
  const FakeUpload({
    required this.field,
    this.filePath,
    this.bytes,
    this.filename,
    this.contentType,
  });

  final String field;
  final String? filePath;
  final Uint8List? bytes;
  final String? filename;
  final String? contentType;
}

/// An [ApiClient] without a server, for tests. It answers with what [reply] and
/// [fail] set up, and reads an answer the way the real client does.
///
/// ```dart
/// final api = FakeApiClient()..reply('GET', '/posts', {'data': []});
/// await Nimvello.testBoot(api: api);
/// await PostsRepository().index();
/// expect(api.requests.single.path, '/posts');
/// ```
///
/// A request without an answer set up throws a [StateError]. No file is read,
/// no interceptor runs, no token is sent, and [onUnauthorized] is not called:
/// to test a rejected token, [fail] with `sessionEnded: true`.
class FakeApiClient implements ApiClient {
  FakeApiClient({this.responseConfig = const ResponseConfig()});

  /// Must match the app's, which the fake can't know.
  final ResponseConfig responseConfig;

  final _answers = <(String, String), Object? Function()>{};
  final _requests = <FakeApiRequest>[];
  final _interceptors = <ApiInterceptor>[];
  CancelToken _userScope = CancelToken();

  /// What was requested, in order.
  late final List<FakeApiRequest> requests = UnmodifiableListView(_requests);

  /// What [addInterceptor] received.
  late final List<ApiInterceptor> interceptors = UnmodifiableListView(
    _interceptors,
  );

  @override
  Future<bool> Function(String token)? onUnauthorized;

  /// Answers every [method] request to [path] with [body], which must be JSON.
  /// A [statusCode] outside 200-299 makes the request throw, as a server's
  /// error does. The latest answer for a method and path wins.
  void reply(String method, String path, Object? body, {int statusCode = 200}) {
    final json = body == null ? null : jsonEncode(body);
    _answers[(method.toUpperCase(), path)] = () {
      // Decoded for each request: the same types as from the network.
      final decoded = json == null ? null : jsonDecode(json) as Object?;
      if (statusCode >= 200 && statusCode < 300) return (decoded, statusCode);
      throw errorFromResponse(
        decoded,
        config: responseConfig,
        statusCode: statusCode,
        // What Dio reports, for a body without a message.
        fallbackMessage: DioException.badResponse(
          statusCode: statusCode,
          requestOptions: RequestOptions(),
          response: Response<Object?>(
            requestOptions: RequestOptions(),
            statusCode: statusCode,
          ),
        ).message,
      );
    };
  }

  /// Makes every [method] request to [path] throw [error], such as
  /// `ApiException(message: 'Offline', isConnectionError: true)`.
  void fail(String method, String path, ApiException error) {
    _answers[(method.toUpperCase(), path)] = () => throw error;
  }

  Future<ApiResponse<T>> _answer<T>(
    FakeApiRequest request,
    T Function(Object? value)? parser,
  ) async {
    _requests.add(request);
    final scope = request.userScoped ? _userScope : null;
    final answer = _answers[(request.method, request.path)];
    if (answer == null) {
      throw StateError('FakeApiClient has no reply for $request.');
    }
    // The request is in flight until here, so cancelUserScope can reach it.
    await null;
    if (scope?.cancelError case final cancelled?) {
      throw errorFromResponse(
        null,
        config: responseConfig,
        fallbackMessage: cancelled.message,
        sessionEnded: true,
        cause: cancelled.error,
      );
    }
    final (body, statusCode) = answer() as (Object?, int);
    return decodeResponse<T>(
      body,
      statusCode: statusCode,
      parser: parser,
      config: responseConfig,
    );
  }

  @override
  Future<ApiResponse<T>> get<T>(
    String path, {
    Map<String, dynamic>? queryParameters,
    T Function(Object? value)? parser,
    bool userScoped = true,
  }) => _answer(
    FakeApiRequest(
      method: 'GET',
      path: path,
      queryParameters: queryParameters,
      userScoped: userScoped,
    ),
    parser,
  );

  Future<ApiResponse<T>> _write<T>(
    String method,
    String path,
    Object? data,
    T Function(Object? value)? parser,
    bool userScoped,
  ) => _answer(
    FakeApiRequest(
      method: method,
      path: path,
      data: data,
      userScoped: userScoped,
    ),
    parser,
  );

  @override
  Future<ApiResponse<T>> post<T>(
    String path, {
    Object? data,
    T Function(Object? value)? parser,
    bool userScoped = true,
  }) => _write('POST', path, data, parser, userScoped);

  @override
  Future<ApiResponse<T>> put<T>(
    String path, {
    Object? data,
    T Function(Object? value)? parser,
    bool userScoped = true,
  }) => _write('PUT', path, data, parser, userScoped);

  @override
  Future<ApiResponse<T>> patch<T>(
    String path, {
    Object? data,
    T Function(Object? value)? parser,
    bool userScoped = true,
  }) => _write('PATCH', path, data, parser, userScoped);

  @override
  Future<ApiResponse<T>> delete<T>(
    String path, {
    Object? data,
    T Function(Object? value)? parser,
    bool userScoped = true,
  }) => _write('DELETE', path, data, parser, userScoped);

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
    if (bytes != null) onSendProgress?.call(bytes.length, bytes.length);
    return _answer(
      FakeApiRequest(
        method: 'POST',
        path: path,
        data: fields,
        userScoped: userScoped,
        file: FakeUpload(
          field: field,
          filePath: filePath,
          bytes: bytes,
          filename: filename,
          contentType: contentType,
        ),
      ),
      parser,
    );
  }

  @override
  Future<void> postWithin(Duration limit, String path, {String? token}) async {
    await _answer<Object?>(
      FakeApiRequest(
        method: 'POST',
        path: path,
        userScoped: false,
        token: token,
      ),
      null,
    );
  }

  @override
  void cancelUserScope([String reason = 'User session ended.']) {
    _userScope.cancel(reason);
    _userScope = CancelToken();
  }

  @override
  void addInterceptor(ApiInterceptor interceptor) {
    if (!_interceptors.contains(interceptor)) _interceptors.add(interceptor);
  }
}
