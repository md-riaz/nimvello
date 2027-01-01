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

  /// How long a request may take to connect, or `null` for no limit.
  final Duration? connectTimeout;

  /// How long a request waits for the next data of the answer, or `null` for no
  /// limit. Uploads are exempt.
  final Duration? receiveTimeout;

  /// How long sending a request body may take, or `null` for no limit. Uploads
  /// are exempt.
  final Duration? sendTimeout;

  /// Origins besides [apiBaseUrl]'s that may receive the bearer token, such as
  /// `Uri.parse('https://files.example.com')`.
  final List<Uri> trustedOrigins;

  /// Typed config extensions. Retrieve with [extension<T>()].
  final List<NimvelloConfigExtension> extensions;

  /// Replaces the text of a failure, as [NimvelloFailureMessage.message] gives
  /// it. Return `null` to keep the translated text of its kind. `failure.cause`
  /// is what was thrown: show no more of it than the user should read.
  final String? Function(NimvelloFailure failure)? errorFormatter;

  const NimvelloConfig({
    required this.appName,
    this.apiBaseUrl = '',
    this.auth = const AuthConfig(),
    this.notifications = const NotificationConfig(),
    this.response = const ResponseConfig(),
    this.locales = const [],
    this.connectTimeout = const Duration(seconds: 15),
    this.receiveTimeout = const Duration(seconds: 30),
    this.sendTimeout = const Duration(seconds: 30),
    this.trustedOrigins = const [],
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
