import 'dart:async';

import 'package:get/get.dart';

import 'desktop_event.dart';
import 'desktop_service.dart';
import 'input/foreground_window.dart';
import 'input/secure_field_guard.dart';
import 'input/text_injection.dart';

/// Package-level facade for the service `NimvelloDesktopPlugin` registers.
/// Kept out of core `Nimvello` so the framework stays agnostic of this plugin.
class NimvelloDesktop {
  const NimvelloDesktop._();

  static NimvelloDesktopService get service =>
      Get.find<NimvelloDesktopService>();

  static Stream<NimvelloDesktopEvent> get events => service.events;

  static NimvelloDesktopCapabilities get capabilities => service.capabilities;

  static TextInjector get textInjector => service.textInjector;

  static Future<bool> isAppForeground() => textInjector.isAppForeground();

  static Future<ForegroundTarget?> captureForegroundTarget() =>
      textInjector.captureTarget();

  static Future<SecureFieldCheck> checkFocusedField() =>
      textInjector.checkFocusedField();

  static Future<bool> isSecureFieldFocused() =>
      textInjector.isSecureFieldFocused();

  static Future<TextInjectionResult> pastePreservingClipboard(
    String text, {
    bool blockSecureField = true,
    bool blockIfAppForeground = false,
    bool waitForModifiers = true,
    Duration modifierTimeout = const Duration(seconds: 2),
    Duration clipboardRestoreDelay = const Duration(milliseconds: 150),
    bool restoreClipboardOnlyIfUnchanged = true,
  }) => textInjector.pastePreservingClipboard(
    text,
    blockSecureField: blockSecureField,
    blockIfAppForeground: blockIfAppForeground,
    waitForModifiers: waitForModifiers,
    modifierTimeout: modifierTimeout,
    clipboardRestoreDelay: clipboardRestoreDelay,
    restoreClipboardOnlyIfUnchanged: restoreClipboardOnlyIfUnchanged,
  );

  static Future<TextInjectionResult> typeText(
    String text, {
    bool blockSecureField = true,
    bool blockIfAppForeground = false,
    bool waitForModifiers = true,
    Duration modifierTimeout = const Duration(seconds: 2),
  }) => textInjector.typeText(
    text,
    blockSecureField: blockSecureField,
    blockIfAppForeground: blockIfAppForeground,
    waitForModifiers: waitForModifiers,
    modifierTimeout: modifierTimeout,
  );

  static Future<void> show() => service.show();

  static Future<void> hide() => service.hide();

  static Future<void> quit() => service.quit();

  static void reportNotificationActivation({
    required String id,
    Map<String, Object?> data = const {},
  }) => service.reportNotificationActivation(id: id, data: data);

  static Future<void> setTrayIcon(String assetPath) =>
      service.setTrayIcon(assetPath);

  static Future<void> setTrayTooltip(String? tooltip) =>
      service.setTrayTooltip(tooltip);

  static Future<void> setTrayMenuItems(List<NimvelloTrayMenuItem> items) =>
      service.setTrayMenuItems(items);
}
