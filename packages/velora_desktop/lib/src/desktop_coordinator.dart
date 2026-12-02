import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/foundation.dart';

import 'desktop_event.dart';
import 'desktop_ports.dart';
import 'desktop_service.dart';

/// The policy behind [VeloraDesktopService]: it owns no native code and
/// decides only what the ports are asked to do and which events are reported.
///
/// - The window hides to the tray on close only when the tray icon exists.
/// - [quit] always closes.
/// - Activating the tray icon, its Show entry, or a second launch restores
///   and focuses the window.
/// - Cold-start links, links received while running, second launches, and
///   notification activations share one stream, and the same activation
///   delivered twice within [VeloraDesktopConfig.deduplicationWindow] is
///   reported once.
/// - A wake is reported once per sleep.
class VeloraDesktopCoordinator implements VeloraDesktopService {
  VeloraDesktopCoordinator({
    required this.config,
    required this._window,
    this._tray,
    this._autoStart,
    this._singleInstance,
    this._links,
    this._power,
    this._storage,
    this._now = DateTime.now,
  });

  final VeloraDesktopConfig config;
  final VeloraDesktopWindowPort _window;
  final VeloraDesktopTrayPort? _tray;
  final VeloraDesktopAutoStartPort? _autoStart;
  final VeloraDesktopSingleInstancePort? _singleInstance;
  final VeloraDesktopLinkPort? _links;
  final VeloraDesktopPowerPort? _power;
  final VeloraDesktopStoragePort? _storage;

  /// Storage key under which the window bounds are saved.
  static const boundsKey = 'velora_desktop.window_bounds';
  final DateTime Function() _now;

  late final StreamController<VeloraDesktopEvent> _events =
      StreamController<VeloraDesktopEvent>.broadcast(onListen: _flush);
  final List<VeloraDesktopEvent> _pending = [];
  final Map<String, DateTime> _seen = {};
  final List<StreamSubscription<Object?>> _subscriptions = [];

  VeloraDesktopCapabilities _capabilities = const VeloraDesktopCapabilities();
  Future<void>? _initializing;
  bool _trayReady = false;
  bool _quitting = false;
  bool _asleep = false;
  bool _disposed = false;
  bool _isCompactWindow = false;
  late Size? _startupMinimumSize = config.minimumSize;
  WindowBounds? _normalBounds;
  Future<void> _compactToggle = Future<void>.value();
  Future<void> _titleBarUpdate = Future<void>.value();
  late VeloraTitleBarStyle _titleBarStyle = config.titleBarStyle;
  VeloraTitleBarTheme? _titleBarTheme;
  VeloraTitleBarCaptionMode _titleBarCaptionMode =
      VeloraTitleBarCaptionMode.system;
  final ValueNotifier<int> _titleBarNotifier = ValueNotifier<int>(0);

  @override
  Stream<VeloraDesktopEvent> get events => _events.stream;

  @override
  VeloraDesktopCapabilities get capabilities => _capabilities;

  @override
  VeloraTitleBarTheme? get titleBarTheme => _titleBarTheme;

  @override
  Listenable get titleBarListenable => _titleBarNotifier;

  @override
  Future<void> initialize() => _initializing ??= _initialize();

  Future<void> _initialize() async {
    if (_disposed) return;

    final problems = <String, String>{};
    Future<bool> attempt(String name, Future<bool> Function() body) async {
      if (_disposed) return false;
      try {
        final ok = await body();
        if (!ok) problems[name] = 'Not supported on this platform.';
        return ok;
      } on Object catch (error) {
        problems[name] = '$error';
        return false;
      }
    }

    // First, so a second copy exits before it creates a tray icon or window
    // listeners of its own.
    final singleInstancePort = _singleInstance;
    final singleInstance =
        config.singleInstance &&
        singleInstancePort != null &&
        await attempt(
          'singleInstance',
          () => singleInstancePort.ensure(
            appId: config.appId,
            arguments: config.launchArguments,
            onSecondaryLaunch: _onSecondaryLaunch,
          ),
        );

    final window = await attempt('window', () async {
      return _window.attach(onCloseRequested: _onCloseRequested);
    });

    if (window) {
      final minimumSize = config.minimumSize;
      if (minimumSize != null) {
        await attempt('minimumSize', () async {
          await _window.setMinimumSize(minimumSize);
          return true;
        });
      }
      final initialSize = config.initialSize;
      if (initialSize != null) {
        await attempt('initialSize', () async {
          await _window.setSize(initialSize);
          return true;
        });
      }
      await _restoreBounds();
      if (config.titleBarStyle != VeloraTitleBarStyle.normal) {
        await attempt('titleBarStyle', () async {
          await _window.setTitleBarStyle(config.titleBarStyle);
          return true;
        });
      }
      if (config.titleBarStyle != VeloraTitleBarStyle.normal ||
          !config.windowButtonVisibility) {
        await attempt('windowButtonVisibility', () async {
          await _window.setWindowButtonVisibility(
            config.windowButtonVisibility,
          );
          return true;
        });
      }
    }
    final titleBarTheme = config.titleBarTheme;
    if (titleBarTheme != null) {
      await _resolveTitleBarTheme(
        titleBarTheme,
        windowAttached: window,
        problems: problems,
      );
    }

    final trayPort = _tray;
    final trayConfig = config.tray;
    _trayReady =
        trayPort != null &&
        trayConfig != null &&
        await attempt(
          'tray',
          () => trayPort.setup(
            config: trayConfig,
            onActivate: () => unawaited(show()),
            onShow: () => unawaited(show()),
            onQuit: () => unawaited(quit()),
          ),
        );

    if (_trayReady && trayConfig!.customItems.isNotEmpty) {
      await attempt('trayMenuItems', () async {
        await trayPort!.setMenuItems(
          showLabel: trayConfig.showLabel,
          quitLabel: trayConfig.quitLabel,
          items: trayConfig.customItems,
          onShow: () => unawaited(show()),
          onQuit: () => unawaited(quit()),
        );
        return true;
      });
    }

    final autoStartPort = _autoStart;
    final autoStart =
        autoStartPort != null &&
        await attempt(
          'autoStart',
          () => autoStartPort.setup(
            appId: config.appId,
            appName: config.appName,
            arguments: [config.autoStartArgument],
          ),
        );

    final powerPort = _power;
    final power =
        powerPort != null &&
        await attempt('powerEvents', () async {
          if (!await powerPort.start()) return false;
          _subscriptions.add(
            powerPort.signals.listen(
              _onPowerSignal,
              onError: (_) {
                /* degraded; already started */
              },
            ),
          );
          return true;
        });

    final linkPort = _links;
    StreamSubscription<Uri>? linkSub;
    final links =
        linkPort != null &&
        await attempt('protocolLinks', () async {
          linkSub = linkPort.links.listen(
            _onLink,
            onError: (_) {
              /* degraded; stream stays open */
            },
          );
          final initial = await linkPort.initialLink();
          if (initial != null) _onLink(initial);
          return true;
        });
    if (linkSub != null) {
      if (links) {
        _subscriptions.add(linkSub!);
      } else {
        await linkSub!.cancel();
      }
    }

    _capabilities = VeloraDesktopCapabilities(
      window: window,
      tray: _trayReady,
      autoStart: autoStart,
      singleInstance: singleInstance,
      protocolLinks: links,
      powerEvents: power,
      titleBarCaptionMode: _titleBarCaptionMode,
      problems: Map.unmodifiable(problems),
    );
    _notifyTitleBarListeners();
  }

  @override
  Future<void> show({bool focus = true}) => _window.show(focus: focus);

  @override
  Future<void> hide() => _window.hide();

  @override
  Future<void> setMinimumSize(Size size) => _window.setMinimumSize(size);

  @override
  Future<void> setSize(Size size) => _window.setSize(size);

  @override
  bool get isCompactWindow => _isCompactWindow;

  @override
  Future<void> toggleCompactWindow(Size compactSize) {
    final next = _compactToggle.then((_) => _performToggleCompact(compactSize));
    _compactToggle = next.catchError((_) {});
    return next;
  }

  Future<void> _performToggleCompact(Size compactSize) async {
    if (!_isCompactWindow) {
      final normal = await _window.getBounds();
      if (normal == null && config.initialSize == null) {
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
      _isCompactWindow = true;
      return;
    }
    final normal = _normalBounds;
    if (normal != null) {
      await _window.setBounds(normal);
    } else if (config.initialSize != null) {
      await _window.setSize(config.initialSize!);
    }
    final minimumSize = _startupMinimumSize;
    if (minimumSize != null) {
      await _window.setMinimumSize(minimumSize);
    }
    _normalBounds = null;
    _isCompactWindow = false;
  }

  @override
  Future<void> setTitleBarStyle(VeloraTitleBarStyle style) {
    final next = _titleBarUpdate.then((_) async {
      await initialize();
      if (_disposed) return;
      try {
        await _window.setTitleBarStyle(style);
      } catch (_) {
        if (_titleBarCaptionMode == VeloraTitleBarCaptionMode.flutterFallback) {
          try {
            await _window.setTitleBarStyle(VeloraTitleBarStyle.hidden);
          } catch (_) {}
        }
        rethrow;
      }
      _titleBarStyle = style;
      if (_titleBarCaptionMode == VeloraTitleBarCaptionMode.flutterFallback &&
          style != VeloraTitleBarStyle.hidden) {
        _titleBarCaptionMode = VeloraTitleBarCaptionMode.system;
        _updateTitleBarCapabilities(Map.of(_capabilities.problems));
      }
    });
    _titleBarUpdate = next.catchError((_) {});
    return next;
  }

  @override
  Future<void> setTitleBarTheme(VeloraTitleBarTheme? theme) =>
      _titleBarUpdate = _titleBarUpdate.then((_) => _applyTitleBarTheme(theme));

  Future<void> _applyTitleBarTheme(VeloraTitleBarTheme? theme) async {
    await initialize();
    if (_disposed) return;
    final current = _capabilities;
    final problems = Map.of(current.problems);
    await _resolveTitleBarTheme(
      theme,
      windowAttached: current.window,
      problems: problems,
    );
    _updateTitleBarCapabilities(problems);
  }

  void _updateTitleBarCapabilities(Map<String, String> problems) {
    final current = _capabilities;
    _capabilities = VeloraDesktopCapabilities(
      window: current.window,
      tray: current.tray,
      autoStart: current.autoStart,
      singleInstance: current.singleInstance,
      protocolLinks: current.protocolLinks,
      powerEvents: current.powerEvents,
      titleBarCaptionMode: _titleBarCaptionMode,
      problems: Map.unmodifiable(problems),
    );
    _notifyTitleBarListeners();
  }

  Future<void> _resolveTitleBarTheme(
    VeloraTitleBarTheme? theme, {
    required bool windowAttached,
    required Map<String, String> problems,
  }) async {
    if (!windowAttached) {
      problems['titleBarTheme'] = 'No desktop window is attached.';
      _titleBarCaptionMode = VeloraTitleBarCaptionMode.system;
      return;
    }

    if (theme == null) {
      if (_titleBarCaptionMode == VeloraTitleBarCaptionMode.flutterFallback) {
        try {
          if (_titleBarStyle != VeloraTitleBarStyle.hidden) {
            await _window.setTitleBarStyle(_titleBarStyle);
          }
          _titleBarTheme = null;
          _titleBarCaptionMode = VeloraTitleBarCaptionMode.system;
          problems.remove('titleBarTheme');
        } on Object catch (error) {
          problems['titleBarTheme'] = '$error';
        }
        return;
      }
      try {
        await _window.setTitleBarTheme(null);
        _titleBarTheme = null;
        _titleBarCaptionMode = VeloraTitleBarCaptionMode.system;
        problems.remove('titleBarTheme');
      } on Object catch (error) {
        problems['titleBarTheme'] = '$error';
      }
      return;
    }

    try {
      await _window.setTitleBarTheme(theme);
      if (_titleBarCaptionMode == VeloraTitleBarCaptionMode.flutterFallback &&
          _titleBarStyle != VeloraTitleBarStyle.hidden) {
        await _window.setTitleBarStyle(_titleBarStyle);
      }
      _titleBarTheme = theme;
      _titleBarCaptionMode = VeloraTitleBarCaptionMode.native;
      problems.remove('titleBarTheme');
    } on Object catch (error) {
      if (!config.titleBarFallback) {
        problems['titleBarTheme'] = '$error';
        _titleBarCaptionMode = VeloraTitleBarCaptionMode.system;
        return;
      }
      try {
        if (_titleBarCaptionMode != VeloraTitleBarCaptionMode.flutterFallback &&
            _titleBarStyle != VeloraTitleBarStyle.hidden) {
          await _window.setTitleBarStyle(VeloraTitleBarStyle.hidden);
        }
        _titleBarTheme = theme;
        _titleBarCaptionMode = VeloraTitleBarCaptionMode.flutterFallback;
        problems.remove('titleBarTheme');
      } on Object catch (fallbackError) {
        problems['titleBarTheme'] = '$fallbackError';
        _titleBarCaptionMode = VeloraTitleBarCaptionMode.system;
      }
    }
  }

  void _notifyTitleBarListeners() {
    if (_disposed) return;
    _titleBarNotifier.value++;
  }

  @override
  Future<void> setWindowButtonVisibility(bool visible) =>
      _window.setWindowButtonVisibility(visible);

  @override
  Future<void> quit() async {
    await _saveBounds();
    _quitting = true;
    await _window.close();
  }

  @override
  Future<void> setAutoStart(bool enabled) async {
    final port = _autoStart;
    if (port == null || !_capabilities.autoStart) {
      throw UnsupportedError(
        'Auto-start is not available'
        '${_capabilities.problems['autoStart'] == null ? '' : ': ${_capabilities.problems['autoStart']}'}',
      );
    }
    await port.setEnabled(enabled);
  }

  @override
  Future<bool> isAutoStartEnabled() async {
    final port = _autoStart;
    if (port == null || !_capabilities.autoStart) return false;
    return port.isEnabled();
  }

  @override
  void reportNotificationActivation({
    required String id,
    Map<String, Object?> data = const {},
  }) {
    _activate(
      VeloraDesktopEvent(
        type: VeloraDesktopEventType.notificationActivation,
        id: id,
        data: data,
      ),
      key: 'notification:$id',
    );
  }

  @override
  Future<void> setTrayIcon(String assetPath) async {
    final port = _tray;
    if (port == null || !_trayReady) {
      throw UnsupportedError('Tray is not available');
    }
    await port.setIcon(assetPath);
  }

  @override
  Future<void> setTrayTooltip(String? tooltip) async {
    final port = _tray;
    if (port == null || !_trayReady) {
      throw UnsupportedError('Tray is not available');
    }
    await port.setTooltip(tooltip);
  }

  @override
  Future<void> setTrayMenuItems(List<VeloraTrayMenuItem> items) async {
    final port = _tray;
    if (port == null || !_trayReady) {
      throw UnsupportedError('Tray is not available');
    }
    final trayConfig = config.tray;
    if (trayConfig == null) {
      throw UnsupportedError('Tray is not available');
    }
    await port.setMenuItems(
      showLabel: trayConfig.showLabel,
      quitLabel: trayConfig.quitLabel,
      items: items,
      onShow: () => unawaited(show()),
      onQuit: () => unawaited(quit()),
    );
  }

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    // Wait for any in-flight initialization to finish before tearing down.
    try {
      await _initializing;
      await _titleBarUpdate;
    } on Object {
      // Initialization may have failed; still clean up whatever was set up.
    }
    for (final subscription in _subscriptions) {
      await subscription.cancel();
    }
    _subscriptions.clear();
    await _ignoreErrors(() async => _power?.stop());
    await _ignoreErrors(() async => _tray?.dispose());
    await _ignoreErrors(_window.detach);
    _trayReady = false;
    _titleBarNotifier.dispose();
    await _events.close();
  }

  Future<void> _ignoreErrors(Future<void> Function() body) async {
    try {
      await body();
    } on Object {
      // Teardown continues; there is nobody left to report to.
    }
  }

  /// Decides a close request: `true` lets the window close.
  bool _onCloseRequested() {
    if (_quitting) return true;
    final hideInstead = config.closeToTray && _trayReady;
    _emit(
      VeloraDesktopEvent(
        type: VeloraDesktopEventType.closeRequested,
        data: {'hidden': hideInstead},
      ),
    );
    if (hideInstead) {
      unawaited(hide());
    } else {
      // Defer to quit() so bounds are persisted before the window is destroyed.
      unawaited(quit());
    }
    return false;
  }

  Future<void> _restoreBounds() async {
    if (!config.persistWindowBounds) return;
    final storage = _storage;
    if (storage == null) return;
    try {
      final raw = await storage.get(boundsKey);
      if (raw == null) return;
      final json = jsonDecode(raw);
      if (json is! Map<String, Object?>) return;
      final saved = WindowBounds.fromJson(json);
      final rect = Rect.fromLTWH(saved.x, saved.y, saved.width, saved.height);
      if (!rect.isFinite || rect.isEmpty) return;
      final displayPort = _window;
      if (displayPort is! VeloraDesktopDisplayPort) {
        await _window.setBounds(saved);
        return;
      }
      List<Rect>? areas;
      try {
        areas = await (displayPort as VeloraDesktopDisplayPort).getWorkAreas();
      } on Object {
        // Display enumeration is optional; saved bounds remain usable as-is.
      }
      final area = areas == null ? null : _bestWorkArea(rect, areas);
      if (area == null) {
        await _window.setBounds(saved);
        return;
      }

      final minimum = config.minimumSize;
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

  Future<void> _saveBounds() async {
    if (!config.persistWindowBounds) return;
    final storage = _storage;
    if (storage == null) return;
    try {
      final bounds = _isCompactWindow
          ? _normalBounds
          : await _window.getBounds();
      if (bounds == null) return;
      await storage.set(boundsKey, jsonEncode(bounds.toJson()));
    } on Object {
      // Closing must not depend on persistence.
    }
  }

  void _onSecondaryLaunch(List<String> arguments) {
    final exact = List<String>.unmodifiable(arguments);
    final link = _protocolLink(exact);
    if (link != null) {
      _activate(
        VeloraDesktopEvent(
          type: VeloraDesktopEventType.protocolActivation,
          id: link.toString(),
          arguments: exact,
          uri: link,
        ),
        key: 'link:$link',
      );
    } else {
      // Two launches with the same command line are two requests, so a
      // secondary launch is never treated as a duplicate.
      _emit(
        VeloraDesktopEvent(
          type: VeloraDesktopEventType.secondaryLaunch,
          arguments: exact,
        ),
      );
    }
    unawaited(show());
  }

  Uri? _protocolLink(List<String> arguments) {
    for (final argument in arguments) {
      final uri = Uri.tryParse(argument);
      if (uri != null &&
          uri.hasScheme &&
          config.protocolSchemes.contains(uri.scheme.toLowerCase())) {
        return uri;
      }
    }
    return null;
  }

  void _onLink(Uri link) {
    _activate(
      VeloraDesktopEvent(
        type: VeloraDesktopEventType.protocolActivation,
        id: link.toString(),
        uri: link,
      ),
      key: 'link:$link',
    );
  }

  void _onPowerSignal(VeloraPowerSignal signal) {
    switch (signal) {
      case VeloraPowerSignal.suspending:
        if (_asleep) return;
        _asleep = true;
        _emit(
          const VeloraDesktopEvent(type: VeloraDesktopEventType.suspending),
        );
      case VeloraPowerSignal.resumed:
        // The system can announce one wake more than once.
        if (!_asleep) return;
        _asleep = false;
        _emit(const VeloraDesktopEvent(type: VeloraDesktopEventType.resumed));
    }
  }

  void _activate(VeloraDesktopEvent event, {required String key}) {
    final now = _now();
    _seen.removeWhere(
      (_, at) => now.difference(at) > config.deduplicationWindow,
    );
    if (_seen.containsKey(key)) return;
    _seen[key] = now;
    _emit(event);
  }

  void _emit(VeloraDesktopEvent event) {
    if (_disposed) return;
    if (_events.hasListener) {
      _events.add(event);
    } else {
      _pending.add(event);
    }
  }

  void _flush() {
    final pending = List.of(_pending);
    _pending.clear();
    pending.forEach(_events.add);
  }
}
