import 'package:nimvello_core/nimvello_core.dart';

import 'package:nimvello_http/nimvello_http.dart';
import 'package:nimvello_notifications/nimvello_notifications.dart';

import 'package:nimvello_auth/nimvello_auth.dart';

export 'package:nimvello_auth/nimvello_auth.dart' show AuthConfig;
export 'package:nimvello_core/nimvello_core.dart' show NimvelloConfigExtension;

class NimvelloConfig implements NimvelloCoreConfig {
  final String appName;
  final String apiBaseUrl;
  final AuthConfig auth;
  final NotificationConfig notifications;

  /// Controls how API responses are unwrapped. Override when your backend
  /// uses different envelope keys than the defaults.
  final ResponseConfig response;

  /// Typed config extensions. Retrieve with [extension<T>()].
  final List<NimvelloConfigExtension> extensions;

  /// Formats uncaught errors in [NimvelloController.run] when no explicit
  /// `errorMessage` is provided. Defaults to `error.toString()`.
  final String Function(Object error)? errorFormatter;

  const NimvelloConfig({
    required this.appName,
    required this.apiBaseUrl,
    this.auth = const AuthConfig(),
    this.notifications = const NotificationConfig(),
    this.response = const ResponseConfig(),
    this.extensions = const [],
    this.errorFormatter,
  });

  /// Returns the first registered extension of type [T], or null if none.
  @override
  T? extension<T extends NimvelloConfigExtension>() {
    for (final ext in extensions) {
      if (ext is T) return ext;
    }
    return null;
  }
}
