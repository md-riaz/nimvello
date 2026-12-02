import 'dart:async';
import 'dart:io';
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:velora_core/velora_core.dart';

import 'adapters/auto_start_adapter.dart';
import 'adapters/link_adapter.dart';
import 'adapters/power_adapter.dart';
import 'adapters/single_instance_adapter.dart';
import 'adapters/storage_adapter.dart';
import 'adapters/tray_adapter.dart';
import 'adapters/window_adapter.dart';
import 'desktop_config_extension.dart';
import 'desktop_coordinator.dart';
import 'desktop_event.dart';
import 'desktop_service.dart';

/// Wires desktop lifecycle (close-to-tray, single instance, protocol links,
/// auto-start, power events) into a Velora app.
///
/// ```dart
/// await Velora.boot(
///   config: myConfig,
///   plugins: [VeloraDesktopPlugin(config: desktopConfig)],
/// );
/// ```
///
/// Without [config], the plugin reads [VeloraDesktopConfigExtension] from
/// [VeloraConfig.extensions]. On non-desktop platforms an inert service is
/// registered so [VeloraDesktop] calls stay safe.
class VeloraDesktopPlugin extends VeloraPlugin {
  const VeloraDesktopPlugin({this.config});

  final VeloraDesktopConfig? config;

  @override
  String get name => 'velora_desktop';

  @override
  Future<void> register(VeloraContext context) async {
    final resolved =
        config ??
        context.configExtension<VeloraDesktopConfigExtension>()?.config;
    final VeloraDesktopService service;
    if (_isDesktop) {
      if (resolved == null) {
        throw StateError(
          'VeloraDesktopPlugin needs a VeloraDesktopConfig, passed directly '
          'or as a VeloraDesktopConfigExtension on VeloraConfig.extensions.',
        );
      }
      final prefs = await SharedPreferences.getInstance();
      service = VeloraDesktopCoordinator(
        config: resolved,
        window: WindowManagerAdapter(),
        tray: TrayManagerAdapter(),
        autoStart: NativeApiAutoStartAdapter(),
        singleInstance: WindowsSingleInstanceAdapter(),
        storage: SharedPreferencesStorageAdapter(prefs),
        links: AppLinksAdapter(),
        power: PowerStateMonitorAdapter(),
      );
    } else {
      service = _InertDesktopService(resolved?.titleBarTheme);
    }

    context.put<VeloraDesktopService>(service);
    // The desktop service is app-wide (tray, window, protocol links), not
    // user-scoped, so it is intentionally not disposed on logout: it could not
    // be revived after re-login.
    await service.initialize();
  }

  static bool get _isDesktop =>
      Platform.isWindows || Platform.isMacOS || Platform.isLinux;
}

class _InertDesktopService implements VeloraDesktopService {
  _InertDesktopService(this._initialTitleBarTheme);

  final VeloraTitleBarTheme? _initialTitleBarTheme;
  final _events = StreamController<VeloraDesktopEvent>.broadcast();
  final _titleBarNotifier = ValueNotifier<int>(0);
  VeloraDesktopCapabilities _capabilities = const VeloraDesktopCapabilities();
  VeloraTitleBarTheme? _titleBarTheme;
  bool _initialized = false;

  @override
  Stream<VeloraDesktopEvent> get events => _events.stream;

  @override
  VeloraDesktopCapabilities get capabilities => _capabilities;

  @override
  VeloraTitleBarTheme? get titleBarTheme => _titleBarTheme;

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
  Future<void> setTitleBarStyle(VeloraTitleBarStyle style) async {}

  @override
  Future<void> setTitleBarTheme(VeloraTitleBarTheme? theme) async {
    _titleBarTheme = null;
    _capabilities = VeloraDesktopCapabilities(
      problems: theme == null
          ? const {}
          : const {'titleBarTheme': 'No desktop window is attached.'},
    );
    _titleBarNotifier.value++;
  }

  @override
  Future<void> setWindowButtonVisibility(bool visible) async {}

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
  Future<void> setTrayIcon(String assetPath) async {
    throw UnsupportedError('Tray is not available on this platform.');
  }

  @override
  Future<void> setTrayTooltip(String? tooltip) async {
    throw UnsupportedError('Tray is not available on this platform.');
  }

  @override
  Future<void> setTrayMenuItems(List<VeloraTrayMenuItem> items) async {
    throw UnsupportedError('Tray is not available on this platform.');
  }

  @override
  Future<void> dispose() async {
    _titleBarNotifier.dispose();
    await _events.close();
  }
}
