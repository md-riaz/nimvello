import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/foundation.dart';

import '../ports.dart';
import '../service.dart';
import 'async.dart';
import 'contracts.dart';
import 'startup_report.dart';

/// Owns the window: its visibility, size and bounds, compact mode, and the
/// always-on-top pin.
final class WindowController {
  WindowController({
    required this._config,
    required this._window,
    required this._storage,
    required this._updates,
    required this._disposal,
    required this._startup,
    required this._capabilities,
  });

  /// Storage key under which the window bounds are saved.
  static const boundsKey = 'velora_desktop.window_bounds';

  /// Storage key under which the always-on-top choice is saved.
  static const alwaysOnTopKey = 'nimvello_desktop.always_on_top';

  final DesktopConfig _config;
  final WindowPort _window;
  final DesktopStoragePort? _storage;

  /// Shared with the title bar, which rewrites the same reported problems.
  final SerialQueue _updates;
  final DisposalState _disposal;
  final StartupReadiness _startup;
  final CapabilityReporter _capabilities;

  final ValueNotifier<bool> _alwaysOnTop = ValueNotifier<bool>(false);
  final SerialQueue _compactToggle = SerialQueue();
  late Size? _startupMinimumSize = _config.minimumSize;
  WindowBounds? _normalBounds;
  bool _isCompact = false;

  ValueListenable<bool> get alwaysOnTop => _alwaysOnTop;

  bool get isCompact => _isCompact;

  /// Whether the window can be pinned above others.
  bool get canPin => _alwaysOnTopPort != null;

  /// Starts holding closes back. [onForcedClose] is for a close the platform
  /// cannot refuse.
  Future<bool> attach({
    required bool Function() onCloseRequested,
    required void Function() onForcedClose,
  }) {
    // Before attach, which starts holding the close back.
    final windowPort = _window;
    if (windowPort is ForcedClosePort) {
      (windowPort as ForcedClosePort).onForcedClose = onForcedClose;
    }
    if (windowPort is AlwaysOnTopPort) {
      (windowPort as AlwaysOnTopPort).onAlwaysOnTopLost = _onAlwaysOnTopLost;
    }
    return _window.attach(onCloseRequested: onCloseRequested);
  }

  /// Applies the configured and saved geometry, and the saved pin.
  Future<void> applyStartupState(StartupReport report) async {
    final minimumSize = _config.minimumSize;
    if (minimumSize != null) {
      await report.attempt('minimumSize', () async {
        await _window.setMinimumSize(minimumSize);
        return true;
      });
    }
    final initialSize = _config.initialSize;
    if (initialSize != null) {
      await report.attempt('initialSize', () async {
        await _window.setSize(initialSize);
        return true;
      });
    }
    await _restoreBounds();
    await _restoreAlwaysOnTop(report.problems);
  }

  Future<void> hideAtStartup() => _window.hide(skipTaskbar: true);

  Future<void> show({required bool focus}) async {
    if (_config.hideDockIconWhenHidden) {
      await _window.setDockIconVisible(true);
    }
    await _window.show(focus: focus);
  }

  Future<void> hide() async {
    await _window.hide();
    if (_config.hideDockIconWhenHidden) {
      await _window.setDockIconVisible(false);
    }
  }

  Future<void> setMinimumSize(Size size) => _window.setMinimumSize(size);

  Future<void> setSize(Size size) => _window.setSize(size);

  Future<void> setButtonVisibility(bool visible) =>
      _window.setWindowButtonVisibility(visible);

  Future<void> setDockIconVisible(bool visible) =>
      _window.setDockIconVisible(visible);

  Future<void> close() => _window.close();

  Future<void> detach() => _window.detach();

  void dispose() => _alwaysOnTop.dispose();

  Future<void> toggleCompact(Size compactSize) =>
      _compactToggle.add(() => _performToggleCompact(compactSize));

  Future<void> _performToggleCompact(Size compactSize) async {
    if (!_isCompact) {
      final normal = await _window.getBounds();
      if (normal == null && _config.initialSize == null) {
        return;
      }
      final minSize = _startupMinimumSize;
      if (minSize != null &&
          (compactSize.width < minSize.width ||
              compactSize.height < minSize.height)) {
        await _window.setMinimumSize(compactSize);
      }
      await _window.setSize(compactSize);
      _normalBounds = normal;
      _isCompact = true;
      return;
    }
    final normal = _normalBounds;
    if (normal != null) {
      await _window.setBounds(normal);
    } else if (_config.initialSize != null) {
      await _window.setSize(_config.initialSize!);
    }
    final minimumSize = _startupMinimumSize;
    if (minimumSize != null) {
      await _window.setMinimumSize(minimumSize);
    }
    _normalBounds = null;
    _isCompact = false;
  }

  Future<void> setAlwaysOnTop(bool value) => _updates.add(() async {
    await _startup.windowReady();
    if (_disposal.isDisposed) return;
    final port = _capabilities.capabilities.alwaysOnTop
        ? _alwaysOnTopPort
        : null;
    if (port == null) {
      throw UnsupportedError('Always on top is not available');
    }
    await port.setAlwaysOnTop(value);
    await _commitAlwaysOnTop(value);
  });

  /// The user unpinned the window outside the app, which counts as a choice.
  void _onAlwaysOnTopLost() {
    _updates.add(() async {
      if (_disposal.isDisposed || !_alwaysOnTop.value) return;
      await _commitAlwaysOnTop(false);
    });
  }

  Future<void> _commitAlwaysOnTop(bool value) async {
    _alwaysOnTop.value = value;
    final problems = Map.of(_capabilities.capabilities.problems)
      ..remove('alwaysOnTop');
    try {
      await _storage?.set(alwaysOnTopKey, '$value');
    } on Object catch (error) {
      problems['alwaysOnTop'] = 'The choice was not saved: $error';
    }
    _capabilities.refresh(problems: problems);
  }

  AlwaysOnTopPort? get _alwaysOnTopPort {
    final window = _window;
    if (window is! AlwaysOnTopPort) return null;
    final port = window as AlwaysOnTopPort;
    return port.supportsAlwaysOnTop ? port : null;
  }

  Future<void> _restoreAlwaysOnTop(Map<String, String> problems) async {
    try {
      if (await _storage?.get(alwaysOnTopKey) != 'true') return;
      final port = _alwaysOnTopPort;
      if (port == null) {
        problems['alwaysOnTop'] = 'Not supported on this platform.';
        return;
      }
      await port.setAlwaysOnTop(true);
      _alwaysOnTop.value = true;
    } on Object catch (error) {
      problems['alwaysOnTop'] = '$error';
    }
  }

  Future<void> _restoreBounds() async {
    if (!_config.persistWindowBounds) return;
    final storage = _storage;
    if (storage == null) return;
    try {
      final raw = await storage.get(boundsKey);
      if (raw == null) return;
      final json = jsonDecode(raw);
      if (json is! Map<String, Object?>) return;
      final saved = WindowBounds.fromJson(json);
      if (!saved.isValid) return;
      final rect = Rect.fromLTWH(saved.x, saved.y, saved.width, saved.height);
      if (!rect.isFinite || rect.isEmpty) return;
      final displayPort = _window;
      if (displayPort is! DisplayPort) {
        await _window.setBounds(saved);
        return;
      }
      List<Rect>? areas;
      try {
        areas = await (displayPort as DisplayPort).getWorkAreas();
      } on Object {
        // Display enumeration is optional; saved bounds remain usable as-is.
      }
      final area = areas == null ? null : _bestWorkArea(rect, areas);
      if (area == null) {
        await _window.setBounds(saved);
        return;
      }

      final minimum = _config.minimumSize;
      final minimumWidth = math.min(minimum?.width ?? 0.0, area.width);
      final minimumHeight = math.min(minimum?.height ?? 0.0, area.height);
      if (minimum != null &&
          (minimumWidth < minimum.width || minimumHeight < minimum.height)) {
        final fittedMinimum = Size(minimumWidth, minimumHeight);
        await _window.setMinimumSize(fittedMinimum);
        _startupMinimumSize = fittedMinimum;
      }
      final width = saved.width.clamp(minimumWidth, area.width);
      final height = saved.height.clamp(minimumHeight, area.height);
      await _window.setBounds(
        WindowBounds(
          x: saved.x.clamp(area.left, math.max(area.left, area.right - width)),
          y: saved.y.clamp(area.top, math.max(area.top, area.bottom - height)),
          width: width,
          height: height,
        ),
      );
    } on Object {
      // A missing or corrupt record just means the default window size.
    }
  }

  Rect? _bestWorkArea(Rect saved, List<Rect> areas) {
    Rect? best;
    var bestOverlap = -1.0;
    var bestDistance = double.infinity;
    final center = saved.center;
    for (final area in areas) {
      if (!area.isFinite || area.isEmpty) continue;
      final overlap = saved.intersect(area);
      final overlapArea = overlap.isEmpty
          ? 0.0
          : overlap.width * overlap.height;
      final closest = Offset(
        center.dx.clamp(area.left, area.right),
        center.dy.clamp(area.top, area.bottom),
      );
      final distance = (center - closest).distanceSquared;
      if (overlapArea > bestOverlap ||
          (overlapArea == bestOverlap && distance < bestDistance)) {
        best = area;
        bestOverlap = overlapArea;
        bestDistance = distance;
      }
    }
    return best;
  }

  /// Saves the bounds for the next launch; in compact mode, the normal ones.
  Future<void> saveBounds() async {
    if (!_config.persistWindowBounds) return;
    final storage = _storage;
    if (storage == null) return;
    try {
      final bounds = _isCompact ? _normalBounds : await _window.getBounds();
      if (bounds == null || !bounds.isValid) return;
      await storage.set(boundsKey, jsonEncode(bounds.toJson()));
    } on Object {
      // Closing must not depend on persistence.
    }
  }
}
