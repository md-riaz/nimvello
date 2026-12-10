import 'package:nimvello_core/nimvello_core.dart';

import 'service.dart';

/// Carries [DesktopConfig] on [NimvelloConfig.extensions] so
/// `NimvelloDesktopPlugin()` can be constructed without repeating it.
class DesktopConfigExtension extends NimvelloConfigExtension {
  const DesktopConfigExtension(
    this.config, {
    this.windowsNotificationGuid,
    this.windowsAppUserModelId,
  });

  final DesktopConfig config;

  /// COM activator CLSID Windows uses to route toast activations back to this
  /// app.
  final String? windowsNotificationGuid;

  /// Identity of the app in Windows notifications and the Start menu.
  final String? windowsAppUserModelId;
}

typedef NimvelloDesktopConfigExtension = DesktopConfigExtension;
