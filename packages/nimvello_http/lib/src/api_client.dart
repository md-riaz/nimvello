import 'dart:typed_data';

import 'api_interceptor.dart';
import 'api_response.dart';

/// The app's HTTP API: `Nimvello.api` in a Nimvello app.
///
/// `ApiHttpClient` is the implementation that talks to a server, and
/// `FakeApiClient` from `package:nimvello_http/testing.dart` is the one for
/// tests.
///
/// Every request throws an `ApiException` when it fails: the server answered
/// with an error status, it could not be reached, or its answer could not be
/// read (a `parser` threw).
///
/// A request belongs to the signed-in user unless it passes `userScoped:
/// false`, as a login does. Such a request is sent without the stored token and
/// survives [cancelUserScope].
abstract interface class ApiClient {
  Future<ApiResponse<T>> get<T>(
    String path, {
    Map<String, dynamic>? queryParameters,
    T Function(Object? value)? parser,
    bool userScoped = true,
  });

  Future<ApiResponse<T>> post<T>(
    String path, {
    Object? data,
    T Function(Object? value)? parser,
    bool userScoped = true,
  });

  Future<ApiResponse<T>> put<T>(
    String path, {
    Object? data,
    T Function(Object? value)? parser,
    bool userScoped = true,
  });

  Future<ApiResponse<T>> patch<T>(
    String path, {
    Object? data,
    T Function(Object? value)? parser,
    bool userScoped = true,
  });

  Future<ApiResponse<T>> delete<T>(
    String path, {
    Object? data,
    T Function(Object? value)? parser,
    bool userScoped = true,
  });

  /// Sends a file as a multipart POST, with [fields] next to it. Pass either
  /// [filePath] or, where there is no file to read (as on the web), [bytes]
  /// with a [filename]; anything else is an [ArgumentError]. A file that can't
  /// be read is an `ApiException` too.
  ///
  /// The answer is read like that of [post]: [parser] gets the value under
  /// `data`, or the whole body when there is no such key.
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
  });

  /// Sends a POST outside the user scope and cancels it after [limit]. With a
  /// [token], that one is sent instead of the stored one. A sign-out uses it.
  Future<void> postWithin(Duration limit, String path, {String? token});

  /// Cancels the requests of the signed-in user that still run.
  void cancelUserScope([String reason]);

  /// Runs [interceptor] on the requests from now on. Adding one that the client
  /// already has does nothing.
  void addInterceptor(ApiInterceptor interceptor);

  /// Called with the token of a user-scoped request that the server answered
  /// with a 401. Completes with whether the session is over, which becomes
  /// `ApiException.sessionEnded`. `AuthService` sets it.
  abstract Future<bool> Function(String token)? onUnauthorized;
}
