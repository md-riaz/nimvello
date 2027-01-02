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
import 'adapters/session_end_adapter.dart';
import 'adapters/session_marker_adapter.dart';
import 'adapters/single_instance_adapter.dart';
import 'adapters/storage_adapter.dart';
import 'adapters/tray_adapter.dart';
import 'adapters/window_adapter.dart';
import 'config_extension.dart';
import 'coordinator.dart';
import 'event.dart';
import 'service.dart';
import 'hotkey/hotkey.dart';
import 'input/platform.dart';
import 'input/text_injection.dart';
import 'overlay/adapter.dart';
import 'overlay/overlay_hud.dart';
import 'permissions/permissions.dart';
import 'session/session_ledger.dart';
import 'startup.dart';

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
/// Without [config], the plugin reads [DesktopConfigExtension] from
/// [NimvelloConfig.extensions]. On non-desktop platforms an inert service is
/// registered so [NimvelloDesktop] calls stay safe.
class NimvelloDesktopPlugin extends NimvelloPlugin {
  const NimvelloDesktopPlugin({this.config, this.osPermissions});

  final DesktopConfig? config;

  /// Replaces the platform's [OsPermissions].
  final OsPermissions? osPermissions;

  @override
  String get name => 'nimvello_desktop';

  @override
  Future<void> register(NimvelloContext context) async {
    final resolved =
        config ?? context.configExtension<DesktopConfigExtension>()?.config;
    final DesktopService service;
    final DesktopCoordinator? coordinator;
    final OsPermissions permissions;
    if (_isDesktop) {
      if (resolved == null) {
        throw StateError(
          'NimvelloDesktopPlugin needs a DesktopConfig, passed directly '
          'or as a DesktopConfigExtension on NimvelloConfig.extensions.',
        );
      }
      final prefs = await SharedPreferences.getInstance();
      final supportsAutomation = Platform.isWindows || Platform.isMacOS;
      final sessionMarker = FileSessionMarkerAdapter.applicationSupport(
        appId: resolved.appId,
      );
      service = coordinator = DesktopCoordinator(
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
        sessionMarker: sessionMarker,
        sessionEnd: WindowsSessionEndAdapter(
          markerPath: () => sessionMarker.path,
        ),
        startup: const DesktopStartup(),
      );
      permissions = osPermissions ?? OsPermissionsAdapter();
    } else {
      coordinator = null;
      service = _InertDesktopService(resolved?.titleBarTheme);
      permissions = osPermissions ?? const UnsupportedOsPermissions();
    }

    // Also takes the tray and the window listeners down after a failed boot.
    context.onDispose(service.dispose);
    context.put<DesktopService>(service);
    context.put<OsPermissions>(permissions);
    // The desktop service is app-wide (tray, window, protocol links), not
    // user-scoped, so it is intentionally not disposed on logout: it could not
    // be revived after re-login.
    // Only the window before the first frame; tray, hotkeys, links and the
    // overlay follow in afterFirstFrame().
    await (coordinator?.initializeWindow() ?? service.initialize());
  }

  @override
  Future<void> afterFirstFrame(NimvelloContext context) =>
      context.find<DesktopService>().initialize();

  static bool get _isDesktop =>
      Platform.isWindows || Platform.isMacOS || Platform.isLinux;
}

class _InertDesktopService implements DesktopService {
  _InertDesktopService(this._initialTitleBarTheme);

  final TitleBarTheme? _initialTitleBarTheme;
  final _events = StreamController<DesktopEvent>.broadcast();
  final _titleBarNotifier = ValueNotifier<int>(0);
  DesktopCapabilities _capabilities = const DesktopCapabilities();
  TitleBarTheme? _titleBarTheme;
  final _alwaysOnTop = ValueNotifier<bool>(false);
  bool _initialized = false;

  @override
  Stream<DesktopEvent> get events => _events.stream;

  @override
  DesktopCapabilities get capabilities => _capabilities;

  @override
  TextInjector get textInjector => const TextInjector.inert();

  @override
  TitleBarTheme? get titleBarTheme => _titleBarTheme;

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
  ValueListenable<bool> get alwaysOnTop => _alwaysOnTop;

  @override
  Future<void> setAlwaysOnTop(bool value) async {
    throw UnsupportedError('Always on top is not available on this platform.');
  }

  @override
  Future<void> setTitleBarStyle(TitleBarStyle style) async {}

  @override
  Future<void> setTitleBarTheme(TitleBarTheme? theme) async {
    _titleBarTheme = null;
    _capabilities = DesktopCapabilities(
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
  PreviousSession get previousSession => const PreviousSession.none();

  @override
  Future<void> recordExitIntent(ExitIntent intent) async {}

  @override
  Future<void> quit({ExitIntent? intent}) async {}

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
  Future<void> setTrayMenuItems(List<TrayMenuItem> items) async {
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
    for (final hotkey in hotkeys) hotkey.id: await registerHotkey(hotkey),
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
    _alwaysOnTop.dispose();
    await _events.close();
  }
}
