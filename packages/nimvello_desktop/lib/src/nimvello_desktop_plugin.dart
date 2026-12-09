import 'dart:async';
import 'dart:io';
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:nimvello_core/nimvello_core.dart';

import 'adapters/auto_start_adapter.dart';
import 'adapters/hotkey_adapter.dart';
import 'adapters/link_adapter.dart';
import 'adapters/permissions_adapter.dart';
import 'adapters/power_adapter.dart';
import 'adapters/single_instance_adapter.dart';
import 'adapters/storage_adapter.dart';
import 'adapters/tray_adapter.dart';
import 'adapters/window_adapter.dart';
import 'desktop_config_extension.dart';
import 'desktop_coordinator.dart';
import 'desktop_event.dart';
import 'desktop_service.dart';
import 'hotkey/hotkey.dart';
import 'input/platform.dart';
import 'input/text_injection.dart';
import 'overlay/adapter.dart';
import 'overlay/overlay_hud.dart';
import 'permissions/permissions.dart';

/// Wires desktop lifecycle (close-to-tray, single instance, protocol links,
/// auto-start, power events) into a Nimvello app.
///
/// ```dart
/// await Nimvello.boot(
///   config: myConfig,
///   plugins: [NimvelloDesktopPlugin(config: desktopConfig)],
/// );
/// ```
///
/// Without [config], the plugin reads [NimvelloDesktopConfigExtension] from
/// [NimvelloConfig.extensions]. On non-desktop platforms an inert service is
/// registered so [NimvelloDesktop] calls stay safe.
class NimvelloDesktopPlugin extends NimvelloPlugin {
  const NimvelloDesktopPlugin({this.config, this.permissionPort});

  final NimvelloDesktopConfig? config;
  final PermissionPort? permissionPort;

  @override
  String get name => 'nimvello_desktop';

  @override
  Future<void> register(NimvelloContext context) async {
    final resolved =
        config ??
        context.configExtension<NimvelloDesktopConfigExtension>()?.config;
    final NimvelloDesktopService service;
    final DesktopPermissions permissions;
    if (_isDesktop) {
      if (resolved == null) {
        throw StateError(
          'NimvelloDesktopPlugin needs a NimvelloDesktopConfig, passed directly '
          'or as a NimvelloDesktopConfigExtension on NimvelloConfig.extensions.',
        );
      }
      final prefs = await SharedPreferences.getInstance();
      final supportsAutomation = Platform.isWindows || Platform.isMacOS;
      service = NimvelloDesktopCoordinator(
        config: resolved,
        window: WindowManagerAdapter(),
        tray: TrayManagerAdapter(),
        autoStart: NativeApiAutoStartAdapter(),
        singleInstance: SingleInstanceAdapter(),
        storage: SharedPreferencesStorageAdapter(prefs),
        links: AppLinksAdapter(),
        power: PowerStateMonitorAdapter(),
        hotkeys: WindowsHotkeyAdapter(),
        foreground: supportsAutomation
            ? const PlatformForegroundAppAdapter()
            : null,
        clipboard: supportsAutomation
            ? const PlatformClipboardPasteAdapter()
            : null,
        textInjection: supportsAutomation
            ? const PlatformTextInjectionAdapter()
            : null,
        secureField: supportsAutomation
            ? const PlatformSecureFieldGuardAdapter()
            : null,
        overlay: OverlayHudAdapter(config: resolved.overlay),
      );
      permissions = DesktopPermissions(
        port: permissionPort ?? PermissionsAdapter(),
      );
    } else {
      service = _InertDesktopService(resolved?.titleBarTheme);
      permissions = DesktopPermissions(
        port: permissionPort ?? const UnsupportedPermissionPort(),
      );
    }

    context.put<NimvelloDesktopService>(service);
    context.put<DesktopPermissions>(permissions);
    // The desktop service is app-wide (tray, window, protocol links), not
    // user-scoped, so it is intentionally not disposed on logout: it could not
    // be revived after re-login.
    await service.initialize();
  }

  static bool get _isDesktop =>
      Platform.isWindows || Platform.isMacOS || Platform.isLinux;
}

class _InertDesktopService implements NimvelloDesktopService {
  _InertDesktopService(this._initialTitleBarTheme);

  final NimvelloTitleBarTheme? _initialTitleBarTheme;
  final _events = StreamController<NimvelloDesktopEvent>.broadcast();
  final _titleBarNotifier = ValueNotifier<int>(0);
  NimvelloDesktopCapabilities _capabilities =
      const NimvelloDesktopCapabilities();
  NimvelloTitleBarTheme? _titleBarTheme;
  bool _initialized = false;

  @override
  Stream<NimvelloDesktopEvent> get events => _events.stream;

  @override
  NimvelloDesktopCapabilities get capabilities => _capabilities;

  @override
  TextInjector get textInjector => const TextInjector.inert();

  @override
  NimvelloTitleBarTheme? get titleBarTheme => _titleBarTheme;

  @override
  Listenable get titleBarListenable => _titleBarNotifier;

  @override
  Future<void> initialize() async {
    if (_initialized) return;
    _initialized = true;
    if (_initialTitleBarTheme != null) {
      await setTitleBarTheme(_initialTitleBarTheme);
    }
  }

  @override
  Future<void> show({bool focus = true}) async {}

  @override
  Future<void> hide() async {}

  @override
  Future<void> setMinimumSize(Size size) async {}

  @override
  Future<void> setSize(Size size) async {}

  @override
  bool get isCompactWindow => false;

  @override
  Future<void> toggleCompactWindow(Size compactSize) async {}

  @override
  Future<void> setTitleBarStyle(NimvelloTitleBarStyle style) async {}

  @override
  Future<void> setTitleBarTheme(NimvelloTitleBarTheme? theme) async {
    _titleBarTheme = null;
    _capabilities = NimvelloDesktopCapabilities(
      problems: theme == null
          ? const {}
          : const {'titleBarTheme': 'No desktop window is attached.'},
    );
    _titleBarNotifier.value++;
  }

  @override
  Future<void> setWindowButtonVisibility(bool visible) async {}

  @override
  Future<void> setDockIconVisible(bool visible) async {}

  @override
  Future<void> quit() async {}

  @override
  void reportNotificationActivation({
    required String id,
    Map<String, Object?> data = const {},
  }) {
    // No-op on non-desktop platforms.
  }

  @override
  Future<void> setAutoStart(bool enabled) async {
    throw UnsupportedError('Auto-start is not available on this platform.');
  }

  @override
  Future<bool> isAutoStartEnabled() async => false;

  @override
  Future<void> setTrayIcon(String assetPath, {bool? isTemplate}) async {
    throw UnsupportedError('Tray is not available on this platform.');
  }

  @override
  Future<void> setTrayTooltip(String? tooltip) async {
    throw UnsupportedError('Tray is not available on this platform.');
  }

  @override
  Future<void> setTrayMenuItems(List<NimvelloTrayMenuItem> items) async {
    throw UnsupportedError('Tray is not available on this platform.');
  }

  @override
  Map<String, HotkeyDefinition> get registeredHotkeys => const {};

  @override
  Future<HotkeyRegistrationResult> registerHotkey(
    HotkeyDefinition hotkey,
  ) async => HotkeyRegistrationResult(
    id: hotkey.id,
    shortcut: hotkey.shortcut,
    status: HotkeyRegistrationStatus.unsupported,
    error: 'Global hotkeys are not available on this platform.',
  );

  @override
  Future<void> unregisterHotkey(String id) async {}

  @override
  Future<Map<String, HotkeyRegistrationResult>> setHotkeys(
    List<HotkeyDefinition> hotkeys,
  ) async => Map.unmodifiable({
    for (final hotkey in hotkeys)
      hotkey.id: await registerHotkey(hotkey),
  });

  @override
  Future<void> unregisterAllHotkeys() async {}

  @override
  bool get isOverlayVisible => false;

  @override
  OverlayHudState? get overlayState => null;

  @override
  Future<void> showOverlay(OverlayHudState state) async {
    throw UnsupportedError('Overlay is not available on this platform.');
  }

  @override
  Future<void> updateOverlay(OverlayHudState state) async {
    throw UnsupportedError('Overlay is not available on this platform.');
  }

  @override
  Future<void> setOverlayLevel(double? level) async {
    throw UnsupportedError('Overlay is not available on this platform.');
  }

  @override
  Future<void> hideOverlay() async {}

  @override
  Future<void> dispose() async {
    _titleBarNotifier.dispose();
    await _events.close();
  }
}
