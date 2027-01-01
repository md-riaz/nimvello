// How a response body becomes an [ApiResponse] or an [ApiException], shared by
// the client and its fake. Not exported.
import 'api_exception.dart';
import 'api_response.dart';
import 'response_config.dart';

ApiResponse<T> decodeResponse<T>(
  Object? body, {
  required int? statusCode,
  required T Function(Object? value)? parser,
  required ResponseConfig config,
}) {
  try {
    return ApiResponse<T>.fromJson(
      body,
      statusCode: statusCode,
      parser: parser,
      successKey: config.successKey,
      dataKey: config.dataKey,
      messageKey: config.messageKey,
      errorsKey: config.errorsKey,
    );
  } on ApiException {
    rethrow;
  } catch (error, stackTrace) {
    Error.throwWithStackTrace(
      ApiException(
        message: 'The server response could not be read.',
        statusCode: statusCode,
        cause: error,
      ),
      stackTrace,
    );
  }
}

/// The exception for a failed request. [body] is what the server answered, if
/// it did.
ApiException errorFromResponse(
  Object? body, {
  required ResponseConfig config,
  int? statusCode,
  String? fallbackMessage,
  bool isConnectionError = false,
  bool isTimeout = false,
  bool sessionEnded = false,
  Object? cause,
}) {
  final fallback = fallbackMessage ?? 'Request failed';
  if (body is Map<String, dynamic>) {
    return ApiException(
      message: body[config.messageKey]?.toString() ?? fallback,
      statusCode: statusCode,
      errors: ApiResponse<Object?>.fromJson(
        body,
        messageKey: config.messageKey,
        errorsKey: config.errorsKey,
      ).errors,
      isConnectionError: isConnectionError,
      isTimeout: isTimeout,
      sessionEnded: sessionEnded,
    );
  }
  return ApiException(
    message: fallback,
    statusCode: statusCode,
    isConnectionError: isConnectionError,
    isTimeout: isTimeout,
    sessionEnded: sessionEnded,
    cause: cause,
  );
}
