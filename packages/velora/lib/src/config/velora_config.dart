import 'package:velora_core/velora_core.dart';

import 'package:velora_http/velora_http.dart';
import 'package:velora_notifications/velora_notifications.dart';

import 'package:velora_auth/velora_auth.dart';

export 'package:velora_auth/velora_auth.dart' show VeloraAuthConfig;
export 'package:velora_core/velora_core.dart' show VeloraConfigExtension;

class VeloraConfig implements VeloraCoreConfig {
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
  @override
  T? extension<T extends VeloraConfigExtension>() {
    for (final ext in extensions) {
      if (ext is T) return ext;
    }
    return null;
  }
}
