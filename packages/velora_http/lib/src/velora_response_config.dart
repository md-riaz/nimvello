import 'api_response.dart';

/// Configures how [ApiResponse.fromJson] unwraps your API's JSON envelope.
///
/// Override the defaults to match your backend's response shape:
///
/// ```dart
/// // Backend returns: {"ok": true, "payload": {...}, "error": "..."}
/// VeloraResponseConfig(
///   successKey: 'ok',
///   dataKey: 'payload',
///   messageKey: 'error',
/// )
/// ```
class VeloraResponseConfig {
  /// JSON key whose boolean value signals success. Defaults to `'success'`.
  final String successKey;

  /// JSON key that holds the response payload. Defaults to `'data'`.
  final String dataKey;

  /// JSON key that holds a human-readable message. Defaults to `'message'`.
  final String messageKey;

  /// JSON key that holds field-level validation errors. Defaults to `'errors'`.
  final String errorsKey;

  const VeloraResponseConfig({
    this.successKey = 'success',
    this.dataKey = 'data',
    this.messageKey = 'message',
    this.errorsKey = 'errors',
  });
}
