import 'package:velora_http/velora_http.dart';
import 'package:velora_notifications/velora_notifications.dart';

import 'package:velora_auth/velora_auth.dart';

export 'package:velora_auth/velora_auth.dart' show VeloraAuthConfig;

/// Marker base class for typed config extensions.
///
/// Create a subclass to attach custom configuration to [VeloraConfig] without
/// reaching for an untyped `Map`:
///
/// ```dart
/// class AnalyticsConfig extends VeloraConfigExtension {
///   final String apiKey;
///   const AnalyticsConfig({required this.apiKey});
/// }
///
/// final config = VeloraConfig(
///   appName: 'My App',
///   apiBaseUrl: 'https://api.example.com',
///   extensions: [const AnalyticsConfig(apiKey: 'xyz')],
/// );
///
/// // Access anywhere:
/// final analytics = Velora.config.extension<AnalyticsConfig>();
/// ```
abstract class VeloraConfigExtension {
  const VeloraConfigExtension();
}

class VeloraConfig {
  final String appName;
  final String apiBaseUrl;
  final VeloraAuthConfig auth;
  final VeloraNotificationConfig notifications;

  /// Controls how API responses are unwrapped. Override when your backend
  /// uses different envelope keys than the defaults.
  final VeloraResponseConfig response;

  /// Typed config extensions. Retrieve with [extension<T>()].
  final List<VeloraConfigExtension> extensions;

  /// Formats uncaught errors in [VeloraController.run] when no explicit
  /// `errorMessage` is provided. Defaults to `error.toString()`.
  final String Function(Object error)? errorFormatter;

  const VeloraConfig({
    required this.appName,
    required this.apiBaseUrl,
    this.auth = const VeloraAuthConfig(),
    this.notifications = const VeloraNotificationConfig(),
    this.response = const VeloraResponseConfig(),
    this.extensions = const [],
    this.errorFormatter,
  });

  /// Returns the first registered extension of type [T], or null if none.
  T? extension<T extends VeloraConfigExtension>() {
    for (final ext in extensions) {
      if (ext is T) return ext;
    }
    return null;
  }
}
