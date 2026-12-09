import 'dart:async';

import 'package:get/get.dart';

import 'desktop_event.dart';
import 'desktop_service.dart';

/// Package-level facade for the service `NimvelloDesktopPlugin` registers.
/// Kept out of core `Nimvello` so the framework stays agnostic of this plugin.
class NimvelloDesktop {
  const NimvelloDesktop._();

  static NimvelloDesktopService get service =>
      Get.find<NimvelloDesktopService>();

  static Stream<NimvelloDesktopEvent> get events => service.events;

  static NimvelloDesktopCapabilities get capabilities => service.capabilities;

  static Future<void> show() => service.show();

  static Future<void> hide() => service.hide();

  static Future<void> quit() => service.quit();

  static void reportNotificationActivation({
    required String id,
    Map<String, Object?> data = const {},
  }) => service.reportNotificationActivation(id: id, data: data);

  static Future<void> setDockIconVisible(bool visible) =>
      service.setDockIconVisible(visible);

  static Future<void> setTrayIcon(String assetPath, {bool? isTemplate}) =>
      service.setTrayIcon(assetPath, isTemplate: isTemplate);

  static Future<void> setTrayTooltip(String? tooltip) =>
      service.setTrayTooltip(tooltip);

  static Future<void> setTrayMenuItems(List<NimvelloTrayMenuItem> items) =>
      service.setTrayMenuItems(items);
}
