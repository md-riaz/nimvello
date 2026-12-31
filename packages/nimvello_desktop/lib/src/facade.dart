import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:get/get.dart';

import 'event.dart';
import 'hotkey/hotkey.dart';
import 'service.dart';
import 'input/foreground_window.dart';
import 'input/secure_field_guard.dart';
import 'input/text_injection.dart';
import 'overlay/overlay_hud.dart';
import 'permissions/permissions.dart';
import 'session/session_ledger.dart';

/// Package-level facade for the service `NimvelloDesktopPlugin` registers.
/// Kept out of core `Nimvello` so the framework stays agnostic of this plugin.
class NimvelloDesktop {
  const NimvelloDesktop._();

  static DesktopService get service => Get.find<DesktopService>();

  static OsPermissions get osPermissions => Get.find<OsPermissions>();

  static Stream<DesktopEvent> get events => service.events;

  static DesktopCapabilities get capabilities => service.capabilities;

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
    bool blockUnverifiedField = false,
  }) => textInjector.pastePreservingClipboard(
    text,
    blockSecureField: blockSecureField,
    blockIfAppForeground: blockIfAppForeground,
    waitForModifiers: waitForModifiers,
    modifierTimeout: modifierTimeout,
    clipboardRestoreDelay: clipboardRestoreDelay,
    restoreClipboardOnlyIfUnchanged: restoreClipboardOnlyIfUnchanged,
    blockUnverifiedField: blockUnverifiedField,
  );

  static Future<TextInjectionResult> typeText(
    String text, {
    bool blockSecureField = true,
    bool blockIfAppForeground = false,
    bool waitForModifiers = true,
    Duration modifierTimeout = const Duration(seconds: 2),
    bool blockUnverifiedField = false,
  }) => textInjector.typeText(
    text,
    blockSecureField: blockSecureField,
    blockIfAppForeground: blockIfAppForeground,
    waitForModifiers: waitForModifiers,
    modifierTimeout: modifierTimeout,
    blockUnverifiedField: blockUnverifiedField,
  );

  static Future<void> show() => service.show();

  static Future<void> hide() => service.hide();

  static Future<void> quit({ExitIntent? intent}) =>
      service.quit(intent: intent);

  static PreviousSession get previousSession => service.previousSession;

  static Future<void> recordExitIntent(ExitIntent intent) =>
      service.recordExitIntent(intent);

  static void reportNotificationActivation({
    required String id,
    Map<String, Object?> data = const {},
  }) => service.reportNotificationActivation(id: id, data: data);

  static ValueListenable<bool> get alwaysOnTop => service.alwaysOnTop;

  static Future<void> setAlwaysOnTop(bool value) =>
      service.setAlwaysOnTop(value);

  static Future<void> setDockIconVisible(bool visible) =>
      service.setDockIconVisible(visible);

  static Future<void> setTrayIcon(String assetPath, {bool? isTemplate}) =>
      service.setTrayIcon(assetPath, isTemplate: isTemplate);

  static Future<void> setTrayTooltip(String? tooltip) =>
      service.setTrayTooltip(tooltip);

  static Future<void> setTrayMenuItems(List<TrayMenuItem> items) =>
      service.setTrayMenuItems(items);

  static Map<String, HotkeyDefinition> get registeredHotkeys =>
      service.registeredHotkeys;

  static Future<HotkeyRegistrationResult> registerHotkey(
    HotkeyDefinition hotkey,
  ) => service.registerHotkey(hotkey);

  static Future<void> unregisterHotkey(String id) =>
      service.unregisterHotkey(id);

  static Future<Map<String, HotkeyRegistrationResult>> setHotkeys(
    List<HotkeyDefinition> hotkeys,
  ) => service.setHotkeys(hotkeys);

  static Future<void> unregisterAllHotkeys() => service.unregisterAllHotkeys();

  static bool get isOverlayVisible => service.isOverlayVisible;

  static OverlayHudState? get overlayState => service.overlayState;

  static Future<void> showOverlay(OverlayHudState state) =>
      service.showOverlay(state);

  static Future<void> updateOverlay(OverlayHudState state) =>
      service.updateOverlay(state);

  static Future<void> setOverlayLevel(double? level) =>
      service.setOverlayLevel(level);

  static Future<void> hideOverlay() => service.hideOverlay();
}
