import 'package:nimvello_core/nimvello_core.dart';

import 'package:nimvello_http/nimvello_http.dart';
import 'package:nimvello_notifications/nimvello_notifications.dart';

import 'package:nimvello_auth/nimvello_auth.dart';

export 'package:nimvello_auth/nimvello_auth.dart' show AuthConfig;
export 'package:nimvello_core/nimvello_core.dart' show NimvelloConfigExtension;

class NimvelloConfig implements NimvelloCoreConfig {
  final String appName;

  /// The base URL of the app's API. Leave it out for an app without one.
  final String apiBaseUrl;
  final AuthConfig auth;
  final NotificationConfig notifications;

  /// Controls how API responses are unwrapped. Override when your backend
  /// uses different envelope keys than the defaults.
  final ResponseConfig response;

  /// The languages of the app, for example `['en', 'bn']`, each with its texts
  /// in `lang/<locale>.json`. The first is the default and the fallback for
  /// missing texts. Empty when the app isn't translated.
  final List<String> locales;

  /// Typed config extensions. Retrieve with [extension<T>()].
  final List<NimvelloConfigExtension> extensions;

  /// Formats uncaught errors in [NimvelloController.run] when no explicit
  /// `errorMessage` is provided. Defaults to `error.toString()`.
  final String Function(Object error)? errorFormatter;

  const NimvelloConfig({
    required this.appName,
    this.apiBaseUrl = '',
    this.auth = const AuthConfig(),
    this.notifications = const NotificationConfig(),
    this.response = const ResponseConfig(),
    this.locales = const [],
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
