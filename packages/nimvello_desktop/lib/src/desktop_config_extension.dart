import 'package:nimvello_core/nimvello_core.dart';

import 'desktop_service.dart';

/// Carries [NimvelloDesktopConfig] on [NimvelloConfig.extensions] so
/// `NimvelloDesktopPlugin()` can be constructed without repeating it.
class NimvelloDesktopConfigExtension extends NimvelloConfigExtension {
  const NimvelloDesktopConfigExtension(
    this.config, {
    this.windowsNotificationGuid,
    this.windowsAppUserModelId,
  });

  final NimvelloDesktopConfig config;

  /// COM activator CLSID Windows uses to route toast activations back to this
  /// app.
  final String? windowsNotificationGuid;

  /// Identity of the app in Windows notifications and the Start menu.
  final String? windowsAppUserModelId;
}
