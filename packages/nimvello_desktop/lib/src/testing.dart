/// In-memory fakes of every port, for unit-testing the coordinator without
/// any desktop package.
library;

import 'dart:async';
import 'dart:ui';

import 'desktop_ports.dart';
import 'desktop_service.dart';
import 'overlay/overlay_hud.dart';

/// In-memory [NimvelloDesktopWindowPort].
class FakeWindowPort
    implements NimvelloDesktopWindowPort, NimvelloDesktopDisplayPort {
  bool attached = false;
  bool visible = true;
  bool focused = true;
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
    visible = true;
    if (focus) focused = true;
  }

  @override
  Future<void> hide() async {
    visible = false;
    focused = false;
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
  String? tooltip;
  List<NimvelloTrayMenuItem> menuItems = [];
  void Function()? menuOnShow;
  void Function()? menuOnQuit;

  @override
  Future<void> setIcon(String assetPath) async {
    iconAsset = assetPath;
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

/// In-memory [OverlayHudPort] for testing non-activating HUD lifecycles.
class FakeOverlayHudPort implements OverlayHudPort {
  bool ready = false;
  bool supported = true;
  bool disposed = false;

  bool _visible = false;
  OverlayHudState? _currentState;

  int showCount = 0;
  int updateCount = 0;
  int setLevelCount = 0;
  int hideCount = 0;
  int activationCount = 0;
  final List<OverlayHudState> history = [];

  /// Always `false` — non-activating HUD overlays must never steal focus.
  bool get stoleFocus => activationCount > 0;

  @override
  bool get isVisible => _visible;

  @override
  OverlayHudState? get currentState => _currentState;

  @override
  Future<bool> setup() async {
    if (!supported) return false;
    ready = true;
    return true;
  }

  @override
  Future<void> show(OverlayHudState state) async {
    final normalized = state.normalized();
    _currentState = normalized;
    _visible = true;
    showCount++;
    history.add(normalized);
  }

  @override
  Future<void> update(OverlayHudState state) async {
    final normalized = state.normalized();
    _currentState = normalized;
    updateCount++;
    if (_visible) {
      history.add(normalized);
    }
  }

  @override
  Future<void> setLevel(double? level) async {
    setLevelCount++;
    final current = _currentState;
    if (current == null) return;
    final clamped = clampOverlayUnit(level);
    final updated = current
        .copyWith(level: clamped, clearLevel: clamped == null)
        .normalized();
    _currentState = updated;
    if (_visible) {
      history.add(updated);
    }
  }

  @override
  Future<void> hide() async {
    hideCount++;
    _visible = false;
    _currentState = null;
  }

  @override
  Future<void> dispose() async {
    disposed = true;
    ready = false;
    _visible = false;
    _currentState = null;
  }
}
