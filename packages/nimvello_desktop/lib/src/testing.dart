/// In-memory fakes of every port, for unit-testing the coordinator without
/// any desktop package.
library;

import 'dart:async';
import 'dart:ui';

import 'desktop_ports.dart';
import 'desktop_service.dart';
import 'hotkey/hotkey.dart';
import 'permissions/permissions.dart';

/// In-memory [NimvelloDesktopWindowPort].
class FakeWindowPort
    implements NimvelloDesktopWindowPort, NimvelloDesktopDisplayPort {
  bool attached = false;
  bool visible = true;
  bool focused = true;
  bool minimized = false;
  bool skipTaskbar = false;
  bool closed = false;
  bool Function()? onCloseRequested;
  WindowBounds? currentBounds;
  List<Rect> workAreas = const [];
  Size? minimumSize;
  Size? size;
  NimvelloTitleBarStyle titleBarStyle = NimvelloTitleBarStyle.normal;
  NimvelloTitleBarTheme? titleBarTheme;
  bool titleBarThemeSupported = true;
  bool windowButtonVisibility = true;
  bool dockIconVisible = true;

  /// Set to `false` before [attach] to simulate a platform without a window.
  bool supported = true;

  @override
  Future<bool> attach({required bool Function() onCloseRequested}) async {
    if (!supported) return false;
    attached = true;
    this.onCloseRequested = onCloseRequested;
    return true;
  }

  @override
  Future<void> show({required bool focus}) async {
    minimized = false;
    skipTaskbar = false;
    visible = true;
    if (focus) focused = true;
  }

  @override
  Future<void> hide({bool skipTaskbar = false}) async {
    visible = false;
    focused = false;
    if (skipTaskbar) this.skipTaskbar = true;
  }

  @override
  Future<void> setMinimumSize(Size size) async => minimumSize = size;

  @override
  Future<void> setSize(Size size) async => this.size = size;

  @override
  Future<void> setTitleBarStyle(NimvelloTitleBarStyle style) async {
    titleBarStyle = style;
  }

  @override
  Future<void> setTitleBarTheme(NimvelloTitleBarTheme? theme) async {
    if (!titleBarThemeSupported) {
      throw UnsupportedError('Native title bar colors are unavailable.');
    }
    titleBarTheme = theme;
  }

  @override
  Future<void> setWindowButtonVisibility(bool visible) async {
    windowButtonVisibility = visible;
  }

  @override
  Future<void> setDockIconVisible(bool visible) async {
    dockIconVisible = visible;
  }

  @override
  Future<void> close() async {
    final mayClose = onCloseRequested?.call() ?? true;
    if (mayClose) closed = true;
  }

  @override
  Future<WindowBounds?> getBounds() async => currentBounds;

  @override
  Future<List<Rect>> getWorkAreas() async => workAreas;

  @override
  Future<void> setBounds(WindowBounds bounds) async => currentBounds = bounds;

  @override
  Future<void> detach() async {
    onCloseRequested = null;
    attached = false;
  }
}

/// In-memory [NimvelloDesktopStoragePort].
class FakeDesktopStoragePort implements NimvelloDesktopStoragePort {
  final Map<String, String> values = {};

  @override
  Future<String?> get(String key) async => values[key];

  @override
  Future<void> set(String key, String value) async => values[key] = value;
}

/// In-memory [NimvelloDesktopTrayPort].
class FakeTrayPort implements NimvelloDesktopTrayPort {
  bool ready = false;
  bool disposed = false;
  void Function()? onActivate;
  void Function()? onShow;
  void Function()? onQuit;

  /// Set to `false` before [setup] to simulate a platform without tray.
  bool supported = true;

  String? iconAsset;
  bool isTemplate = false;
  String? tooltip;
  List<NimvelloTrayMenuItem> menuItems = [];
  void Function()? menuOnShow;
  void Function()? menuOnQuit;

  @override
  Future<void> setIcon(String assetPath, {bool? isTemplate}) async {
    iconAsset = assetPath;
    if (isTemplate != null) {
      this.isTemplate = isTemplate;
    }
  }

  @override
  Future<void> setTooltip(String? tooltip) async {
    this.tooltip = tooltip;
  }

  @override
  Future<void> setMenuItems({
    required String showLabel,
    required String quitLabel,
    required List<NimvelloTrayMenuItem> items,
    required void Function() onShow,
    required void Function() onQuit,
  }) async {
    menuItems = items;
    menuOnShow = onShow;
    menuOnQuit = onQuit;
  }

  @override
  Future<bool> setup({
    required NimvelloTrayConfig config,
    required void Function() onActivate,
    required void Function() onShow,
    required void Function() onQuit,
  }) async {
    if (!supported) return false;
    ready = true;
    iconAsset = config.iconAsset;
    isTemplate = config.isTemplate;
    this.onActivate = onActivate;
    this.onShow = onShow;
    this.onQuit = onQuit;
    return true;
  }

  @override
  Future<void> dispose() async {
    disposed = true;
    ready = false;
  }
}

/// In-memory [NimvelloDesktopAutoStartPort].
class FakeAutoStartPort implements NimvelloDesktopAutoStartPort {
  bool ready = false;
  bool enabled = false;
  bool supported = true;

  @override
  Future<bool> setup({
    required String appId,
    required String appName,
    required List<String> arguments,
  }) async {
    if (!supported) return false;
    ready = true;
    return true;
  }

  @override
  Future<void> setEnabled(bool enabled) async {
    this.enabled = enabled;
  }

  @override
  Future<bool> isEnabled() async => enabled;
}

/// In-memory [NimvelloDesktopSingleInstancePort].
class FakeSingleInstancePort implements NimvelloDesktopSingleInstancePort {
  bool claimed = false;
  bool supported = true;
  void Function(List<String>)? onSecondaryLaunch;

  @override
  Future<bool> ensure({
    required String appId,
    required List<String> arguments,
    required void Function(List<String> arguments) onSecondaryLaunch,
  }) async {
    if (!supported) return false;
    claimed = true;
    this.onSecondaryLaunch = onSecondaryLaunch;
    return true;
  }
}

/// In-memory [NimvelloDesktopLinkPort].
class FakeLinkPort implements NimvelloDesktopLinkPort {
  FakeLinkPort({this.initial});

  final Uri? initial;
  final StreamController<Uri> _controller = StreamController<Uri>.broadcast();

  @override
  Future<Uri?> initialLink() async => initial;

  @override
  Stream<Uri> get links => _controller.stream;

  void add(Uri uri) => _controller.add(uri);

  Future<void> dispose() => _controller.close();
}

/// In-memory [NimvelloDesktopPowerPort].
class FakePowerPort implements NimvelloDesktopPowerPort {
  bool started = false;
  bool supported = true;
  final StreamController<NimvelloPowerSignal> _controller =
      StreamController<NimvelloPowerSignal>.broadcast();

  @override
  Future<bool> start() async {
    if (!supported) return false;
    started = true;
    return true;
  }

  @override
  Stream<NimvelloPowerSignal> get signals => _controller.stream;

  void add(NimvelloPowerSignal signal) => _controller.add(signal);

  @override
  Future<void> stop() async {
    started = false;
    await _controller.close();
  }
}

/// In-memory [HotkeyPort].
class FakeHotkeyPort implements HotkeyPort {
  bool started = false;
  bool stopped = false;
  bool supported = true;

  final Map<String, HotkeyDefinition> registered = {};
  final Set<HotkeyShortcut> conflictingShortcuts = {};
  final Set<HotkeyShortcut> unsupportedShortcuts = {};
  final List<String> unregisteredIds = [];
  int unregisterAllCalls = 0;

  final StreamController<HotkeySignal> _controller =
      StreamController<HotkeySignal>.broadcast();

  @override
  Future<bool> start() async {
    if (!supported) return false;
    started = true;
    return true;
  }

  @override
  Stream<HotkeySignal> get signals => _controller.stream;

  @override
  Future<HotkeyRegistrationResult> register(HotkeyDefinition hotkey) async {
    if (!started || !supported) {
      return HotkeyRegistrationResult(
        id: hotkey.id,
        shortcut: hotkey.shortcut,
        status: HotkeyRegistrationStatus.unsupported,
        error: 'Global hotkeys are not available.',
      );
    }
    if (unsupportedShortcuts.contains(hotkey.shortcut)) {
      return HotkeyRegistrationResult(
        id: hotkey.id,
        shortcut: hotkey.shortcut,
        status: HotkeyRegistrationStatus.unsupported,
        error:
            'Shortcut ${hotkey.shortcut.toAcceleratorString()} is unsupported.',
      );
    }
    final hasInternalConflict = registered.values.any(
      (existing) =>
          existing.id != hotkey.id && existing.shortcut == hotkey.shortcut,
    );
    if (hasInternalConflict || conflictingShortcuts.contains(hotkey.shortcut)) {
      return HotkeyRegistrationResult(
        id: hotkey.id,
        shortcut: hotkey.shortcut,
        status: HotkeyRegistrationStatus.conflict,
        error:
            'Shortcut ${hotkey.shortcut.toAcceleratorString()} is already registered.',
      );
    }
    registered[hotkey.id] = hotkey;
    return HotkeyRegistrationResult(
      id: hotkey.id,
      shortcut: hotkey.shortcut,
      status: HotkeyRegistrationStatus.registered,
    );
  }

  @override
  Future<void> unregister(String id) async {
    unregisteredIds.add(id);
    registered.remove(id);
  }

  @override
  Future<void> unregisterAll() async {
    unregisterAllCalls++;
    registered.clear();
  }

  void trigger(String id) => _controller.add(
    HotkeySignal(id: id, kind: HotkeySignalKind.triggered),
  );

  void press(String id) => _controller.add(
    HotkeySignal(id: id, kind: HotkeySignalKind.pressed),
  );

  void release(String id) => _controller.add(
    HotkeySignal(id: id, kind: HotkeySignalKind.released),
  );

  void add(HotkeySignal signal) => _controller.add(signal);

  @override
  Future<void> stop() async {
    stopped = true;
    started = false;
    registered.clear();
    if (!_controller.isClosed) {
      await _controller.close();
    }
  }
}

/// In-memory [PermissionPort] for unit tests.
class FakePermissionPort implements PermissionPort {
  FakePermissionPort({
    Map<DesktopPermission, PermissionStatus>? statuses,
    Map<DesktopPermission, PermissionStatus>? requestOutcomes,
    this.supported = true,
    this.openSettingsResult = true,
  }) : statuses = {
         for (final permission in DesktopPermission.values)
           permission: statuses?[permission] ?? PermissionStatus.notDetermined,
       },
       requestOutcomes = Map.of(requestOutcomes ?? const {});

  final Map<DesktopPermission, PermissionStatus> statuses;
  final Map<DesktopPermission, PermissionStatus> requestOutcomes;

  /// Set to `false` to simulate a platform where desktop OS permissions are
  /// unsupported.
  bool supported;

  /// Result returned by [openSettings] when [supported] is `true`.
  bool openSettingsResult;

  final List<DesktopPermission> checkedPermissions = [];
  final List<DesktopPermission> requestedPermissions = [];
  final List<DesktopPermission> openedSettingsFor = [];

  @override
  Future<PermissionStatus> check(DesktopPermission permission) async {
    checkedPermissions.add(permission);
    if (!supported) return PermissionStatus.unsupported;
    return statuses[permission] ?? PermissionStatus.notDetermined;
  }

  @override
  Future<PermissionStatus> request(DesktopPermission permission) async {
    requestedPermissions.add(permission);
    if (!supported) return PermissionStatus.unsupported;
    if (requestOutcomes.containsKey(permission)) {
      final next = requestOutcomes[permission]!;
      statuses[permission] = next;
      return next;
    }
    final current = statuses[permission] ?? PermissionStatus.notDetermined;
    if (current == PermissionStatus.notDetermined) {
      statuses[permission] = PermissionStatus.granted;
    }
    return statuses[permission]!;
  }

  @override
  Future<bool> openSettings(DesktopPermission permission) async {
    openedSettingsFor.add(permission);
    if (!supported) return false;
    return openSettingsResult;
  }
}
