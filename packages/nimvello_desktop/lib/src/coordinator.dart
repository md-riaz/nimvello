import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/foundation.dart';

import 'event.dart';
import 'ports.dart';
import 'service.dart';
import 'hotkey/hotkey.dart';
import 'input/clipboard_paste.dart';
import 'input/foreground_window.dart';
import 'input/secure_field_guard.dart';
import 'input/text_injection.dart';
import 'overlay/overlay_hud.dart';
import 'session/session_ledger.dart';

/// The policy behind [DesktopService]: it owns no native code and
/// decides only what the ports are asked to do and which events are reported.
///
/// - The window hides to the tray on close only when the tray icon exists.
/// - [quit] always closes.
/// - Activating the tray icon, its Show entry, or a second launch restores
///   and focuses the window.
/// - Cold-start links, links received while running, second launches, and
///   notification activations share one stream, and the same activation
///   delivered twice within [DesktopConfig.deduplicationWindow] is
///   reported once.
/// - A wake is reported once per sleep.
/// - A session that the system ends is recorded as such, and stays recorded.
/// - The session ledger is written only by the process that owns the single
///   instance, and an exit is recorded before the window closes.
class DesktopCoordinator implements DesktopService {
  DesktopCoordinator({
    required this.config,
    required this._window,
    this._tray,
    this._autoStart,
    this._singleInstance,
    this._links,
    this._power,
    this._storage,
    this._hotkeys,
    this._foreground,
    this._clipboard,
    this._textInjection,
    this._secureField,
    this._overlay,
    this._sessionMarker,
    this._sessionEnd,
    this._startup,
    this._now = DateTime.now,
  });

  final DesktopConfig config;
  final WindowPort _window;
  final TrayPort? _tray;
  final AutoStartPort? _autoStart;
  final SingleInstancePort? _singleInstance;
  final LinkPort? _links;
  final PowerPort? _power;
  final DesktopStoragePort? _storage;
  final HotkeyPort? _hotkeys;
  final ForegroundAppPort? _foreground;
  final ClipboardPastePort? _clipboard;
  final TextInjectionPort? _textInjection;
  final SecureFieldGuardPort? _secureField;
  final OverlayHudPort? _overlay;
  final SessionMarkerPort? _sessionMarker;
  final SessionEndPort? _sessionEnd;
  final StartupPort? _startup;

  /// Storage key under which the window bounds are saved.
  static const boundsKey = 'velora_desktop.window_bounds';

  /// Storage key under which the always-on-top choice is saved.
  static const alwaysOnTopKey = 'nimvello_desktop.always_on_top';
  final DateTime Function() _now;

  late final StreamController<DesktopEvent> _events =
      StreamController<DesktopEvent>.broadcast(onListen: _flush);
  final List<DesktopEvent> _pending = [];
  final Map<String, DateTime> _seen = {};
  final List<StreamSubscription<Object?>> _subscriptions = [];

  DesktopCapabilities _capabilities = const DesktopCapabilities();
  Future<void>? _initializing;
  Future<void>? _initializingWindow;
  bool _trayReady = false;

  /// Completes when the tray setup has succeeded or failed.
  final Completer<void> _traySettled = Completer<void>();
  bool _closeAwaitsTray = false;
  bool _hotkeysAvailable = false;
  bool _overlayReady = false;
  bool _quitting = false;
  Future<void>? _quit;
  ExitIntent? _quitIntent;
  bool _closing = false;
  bool _asleep = false;
  bool _disposed = false;
  bool _isCompactWindow = false;
  SessionLedger? _ledger;
  PreviousSession _previousSession = const PreviousSession.none();
  late Size? _startupMinimumSize = config.minimumSize;
  WindowBounds? _normalBounds;
  Future<void> _compactToggle = Future<void>.value();

  /// Orders the title bar and always-on-top changes, which both rewrite
  /// [DesktopCapabilities.problems].
  Future<void> _windowUpdate = Future<void>.value();
  final ValueNotifier<bool> _alwaysOnTop = ValueNotifier<bool>(false);
  Future<void> _hotkeyUpdate = Future<void>.value();
  final Map<String, HotkeyDefinition> _desiredHotkeys = {};
  final Map<String, HotkeyDefinition> _registeredHotkeys = {};
  final Map<String, String> _hotkeyConflicts = {};
  final Set<String> _heldHotkeys = {};
  late TitleBarStyle _titleBarStyle = config.titleBarStyle;
  TitleBarTheme? _titleBarTheme;
  TitleBarCaptionMode _titleBarCaptionMode = TitleBarCaptionMode.system;
  final ValueNotifier<int> _titleBarNotifier = ValueNotifier<int>(0);

  @override
  Stream<DesktopEvent> get events => _events.stream;

  @override
  DesktopCapabilities get capabilities => _capabilities;

  @override
  late final TextInjector textInjector = TextInjector(
    foreground: _foreground,
    clipboard: _clipboard,
    textInjection: _textInjection,
    secureField: _secureField,
  );

  @override
  TitleBarTheme? get titleBarTheme => _titleBarTheme;

  @override
  Listenable get titleBarListenable => _titleBarNotifier;

  @override
  Future<void> initialize() => _initializing ??= _initialize();

  /// The part of [initialize] that decides what the first frame looks like and
  /// whether there is one: the single instance, the window and its geometry,
  /// and starting hidden, which needs the tray. [initialize] does the rest.
  Future<void> initializeWindow() =>
      _initializingWindow ??= _initializeWindow();

  Future<void> _initialize() async {
    await initializeWindow();
    await _initializeServices();
  }

  Future<bool> _attempt(
    Map<String, String> problems,
    String name,
    Future<bool> Function() body,
  ) async {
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

  Future<void> _setUpTray(Map<String, String> problems) async {
    final trayPort = _tray;
    final trayConfig = config.tray;
    _trayReady =
        trayPort != null &&
        trayConfig != null &&
        await _attempt(
          problems,
          'tray',
          () => trayPort.setup(
            config: trayConfig,
            onActivate: () => unawaited(show()),
            onShow: () => unawaited(show()),
            onQuit: () => unawaited(quit()),
          ),
        );

    if (_trayReady && trayConfig!.customItems.isNotEmpty) {
      await _attempt(problems, 'trayMenuItems', () async {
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
    if (!_traySettled.isCompleted) _traySettled.complete();
  }

  Future<void> _initializeWindow() async {
    if (_disposed) return;

    final problems = <String, String>{};
    Future<bool> attempt(String name, Future<bool> Function() body) =>
        _attempt(problems, name, body);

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

    final sessionEnd = _sessionEnd;
    if (sessionEnd != null) {
      _subscriptions.add(sessionEnd.ending.listen(_onSessionEnding));
    }

    // After the claim, so a second copy never touches the record of the first.
    final sessionMarker = _sessionMarker;
    if (config.sessionLedger && sessionMarker != null) {
      if (singleInstance) {
        await attempt('sessionLedger', () async {
          final ledger = SessionLedger(sessionMarker, end: sessionEnd);
          try {
            await ledger.begin();
          } finally {
            // Kept after a failure too: a later write can still replace the
            // record of the previous session, which would be wrong by then.
            _ledger = ledger;
            _previousSession = ledger.previous;
          }
          return true;
        });
      } else {
        problems['sessionLedger'] = 'Needs single-instance ownership.';
      }
    }

    // Before attach, which starts holding the close back.
    final windowPort = _window;
    if (windowPort is ForcedClosePort) {
      (windowPort as ForcedClosePort).onForcedClose = _onForcedClose;
    }
    if (windowPort is AlwaysOnTopPort) {
      (windowPort as AlwaysOnTopPort).onAlwaysOnTopLost = _onAlwaysOnTopLost;
    }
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
      await _restoreAlwaysOnTop(problems);
      if (config.titleBarStyle != TitleBarStyle.normal) {
        await attempt('titleBarStyle', () async {
          await _window.setTitleBarStyle(config.titleBarStyle);
          return true;
        });
      }
      if (config.titleBarStyle != TitleBarStyle.normal ||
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

    // A hidden app is opened from the tray, so it cannot wait.
    final trayFirst = window && config.startHidden;
    if (trayFirst) await _setUpTray(problems);

    var hidden = false;
    if (window && config.startHidden) {
      if (_trayReady) {
        hidden = await attempt('startHidden', () async {
          await _window.hide(skipTaskbar: true);
          return true;
        });
      } else if (config.tray == null) {
        problems['startHidden'] = 'Tray is not configured.';
      }
    }
    // The runner shows the window at the first frame, which comes later. It must
    // show it when there is no tray to open the app from.
    await _ignoreErrors(() async => _startup?.setStartHidden(hidden));

    _capabilities = DesktopCapabilities(
      window: window,
      tray: _trayReady,
      singleInstance: singleInstance,
      foregroundDetection: _foreground != null,
      clipboardPaste: _clipboard != null,
      textInjection: _textInjection != null,
      secureFieldGuard: _secureField != null,
      alwaysOnTop: window && _alwaysOnTopPort != null,
      titleBarCaptionMode: _titleBarCaptionMode,
      problems: Map.unmodifiable(problems),
    );
    _notifyTitleBarListeners();
    final state = hidden || await _runnerKeepsHidden()
        ? SessionState.hidden
        : SessionState.visible;
    await _updateLedger((ledger) => ledger.started(state));
  }

  Future<void> _initializeServices() async {
    if (_disposed) return;

    final problems = <String, String>{};
    Future<bool> attempt(String name, Future<bool> Function() body) =>
        _attempt(problems, name, body);

    if (!(_capabilities.window && config.startHidden)) {
      await _setUpTray(problems);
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

    final hotkeyPort = _hotkeys;
    StreamSubscription<HotkeySignal>? hotkeySub;
    _hotkeysAvailable =
        hotkeyPort != null &&
        await attempt('hotkeys', () async {
          if (!await hotkeyPort.start()) return false;
          hotkeySub = hotkeyPort.signals.listen(
            _onHotkeySignal,
            onError: (_) {
              /* degraded; stream stays open */
            },
          );
          return true;
        });
    if (hotkeySub != null) {
      if (_hotkeysAvailable) {
        _subscriptions.add(hotkeySub!);
      } else {
        await hotkeySub!.cancel();
      }
    }

    if (_hotkeysAvailable && config.hotkeys.isNotEmpty) {
      for (final hotkey in config.hotkeys) {
        if (hotkey.id.trim().isEmpty) continue;
        _desiredHotkeys[hotkey.id] = hotkey;
      }
      for (final hotkey in List<HotkeyDefinition>.of(_desiredHotkeys.values)) {
        await _registerSingleHotkey(hotkey);
      }
    }

    final overlayPort = _overlay;
    _overlayReady =
        overlayPort != null && await attempt('overlay', overlayPort.setup);

    final current = _capabilities;
    _capabilities = DesktopCapabilities(
      window: current.window,
      tray: _trayReady,
      autoStart: autoStart,
      singleInstance: current.singleInstance,
      protocolLinks: links,
      powerEvents: power,
      hotkeysAvailable: _hotkeysAvailable,
      foregroundDetection: current.foregroundDetection,
      clipboardPaste: current.clipboardPaste,
      textInjection: current.textInjection,
      secureFieldGuard: current.secureFieldGuard,
      overlay: _overlayReady,
      alwaysOnTop: current.alwaysOnTop,
      titleBarCaptionMode: _titleBarCaptionMode,
      // The window phase and later title bar changes reported theirs already.
      problems: Map.unmodifiable({...current.problems, ...problems}),
      hotkeyConflicts: Map.unmodifiable(_hotkeyConflicts),
    );
  }

  /// Waits for an [initialize] that the app started, so that a call made
  /// between the two phases does not find its service missing.
  Future<void> _initialized() async {
    if (_initializingWindow != null) await initialize();
  }

  Future<bool> _runnerKeepsHidden() async {
    try {
      return await _startup?.isHidden() ?? false;
    } on Object {
      return false;
    }
  }

  @override
  Future<void> show({bool focus = true}) async {
    if (config.hideDockIconWhenHidden) {
      await _window.setDockIconVisible(true);
    }
    await _window.show(focus: focus);
    await _updateLedger((ledger) => ledger.setState(SessionState.visible));
  }

  @override
  Future<void> hide() async {
    await _window.hide();
    if (config.hideDockIconWhenHidden) {
      await _window.setDockIconVisible(false);
    }
    await _updateLedger((ledger) => ledger.setState(SessionState.hidden));
  }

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
  ValueListenable<bool> get alwaysOnTop => _alwaysOnTop;

  @override
  Future<void> setAlwaysOnTop(bool value) {
    final next = _windowUpdate.then((_) async {
      await initializeWindow();
      if (_disposed) return;
      final port = _capabilities.alwaysOnTop ? _alwaysOnTopPort : null;
      if (port == null) {
        throw UnsupportedError('Always on top is not available');
      }
      await port.setAlwaysOnTop(value);
      await _commitAlwaysOnTop(value);
    });
    _windowUpdate = next.catchError((_) {});
    return next;
  }

  /// The user unpinned the window outside the app, which counts as a choice.
  void _onAlwaysOnTopLost() {
    _windowUpdate = _windowUpdate.then((_) async {
      if (_disposed || !_alwaysOnTop.value) return;
      await _commitAlwaysOnTop(false);
    });
  }

  Future<void> _commitAlwaysOnTop(bool value) async {
    _alwaysOnTop.value = value;
    final problems = Map.of(_capabilities.problems)..remove('alwaysOnTop');
    try {
      await _storage?.set(alwaysOnTopKey, '$value');
    } on Object catch (error) {
      problems['alwaysOnTop'] = 'The choice was not saved: $error';
    }
    _rebuildCapabilities(problems: problems);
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

  @override
  Future<void> setTitleBarStyle(TitleBarStyle style) {
    final next = _windowUpdate.then((_) async {
      await initializeWindow();
      if (_disposed) return;
      try {
        await _window.setTitleBarStyle(style);
      } catch (_) {
        if (_titleBarCaptionMode == TitleBarCaptionMode.flutterFallback) {
          try {
            await _window.setTitleBarStyle(TitleBarStyle.hidden);
          } catch (_) {}
        }
        rethrow;
      }
      _titleBarStyle = style;
      if (_titleBarCaptionMode == TitleBarCaptionMode.flutterFallback &&
          style != TitleBarStyle.hidden) {
        _titleBarCaptionMode = TitleBarCaptionMode.system;
        _updateTitleBarCapabilities(Map.of(_capabilities.problems));
      }
    });
    _windowUpdate = next.catchError((_) {});
    return next;
  }

  @override
  Future<void> setTitleBarTheme(TitleBarTheme? theme) =>
      _windowUpdate = _windowUpdate.then((_) => _applyTitleBarTheme(theme));

  Future<void> _applyTitleBarTheme(TitleBarTheme? theme) async {
    await initializeWindow();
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
    _rebuildCapabilities(problems: problems);
    _notifyTitleBarListeners();
  }

  void _rebuildCapabilities({Map<String, String>? problems}) {
    final current = _capabilities;
    _capabilities = DesktopCapabilities(
      window: current.window,
      tray: current.tray,
      autoStart: current.autoStart,
      singleInstance: current.singleInstance,
      protocolLinks: current.protocolLinks,
      powerEvents: current.powerEvents,
      hotkeysAvailable: _hotkeysAvailable,
      foregroundDetection: current.foregroundDetection,
      clipboardPaste: current.clipboardPaste,
      textInjection: current.textInjection,
      secureFieldGuard: current.secureFieldGuard,
      overlay: current.overlay,
      alwaysOnTop: current.alwaysOnTop,
      titleBarCaptionMode: _titleBarCaptionMode,
      problems: problems == null
          ? current.problems
          : Map.unmodifiable(problems),
      hotkeyConflicts: Map.unmodifiable(_hotkeyConflicts),
    );
  }

  Future<void> _resolveTitleBarTheme(
    TitleBarTheme? theme, {
    required bool windowAttached,
    required Map<String, String> problems,
  }) async {
    if (!windowAttached) {
      problems['titleBarTheme'] = 'No desktop window is attached.';
      _titleBarCaptionMode = TitleBarCaptionMode.system;
      return;
    }

    if (theme == null) {
      if (_titleBarCaptionMode == TitleBarCaptionMode.flutterFallback) {
        try {
          if (_titleBarStyle != TitleBarStyle.hidden) {
            await _window.setTitleBarStyle(_titleBarStyle);
          }
          _titleBarTheme = null;
          _titleBarCaptionMode = TitleBarCaptionMode.system;
          problems.remove('titleBarTheme');
        } on Object catch (error) {
          problems['titleBarTheme'] = '$error';
        }
        return;
      }
      try {
        await _window.setTitleBarTheme(null);
        _titleBarTheme = null;
        _titleBarCaptionMode = TitleBarCaptionMode.system;
        problems.remove('titleBarTheme');
      } on Object catch (error) {
        problems['titleBarTheme'] = '$error';
      }
      return;
    }

    try {
      await _window.setTitleBarTheme(theme);
      if (_titleBarCaptionMode == TitleBarCaptionMode.flutterFallback &&
          _titleBarStyle != TitleBarStyle.hidden) {
        await _window.setTitleBarStyle(_titleBarStyle);
      }
      _titleBarTheme = theme;
      _titleBarCaptionMode = TitleBarCaptionMode.native;
      problems.remove('titleBarTheme');
    } on Object catch (error) {
      if (!config.titleBarFallback) {
        problems['titleBarTheme'] = '$error';
        _titleBarCaptionMode = TitleBarCaptionMode.system;
        return;
      }
      try {
        if (_titleBarCaptionMode != TitleBarCaptionMode.flutterFallback &&
            _titleBarStyle != TitleBarStyle.hidden) {
          await _window.setTitleBarStyle(TitleBarStyle.hidden);
        }
        _titleBarTheme = theme;
        _titleBarCaptionMode = TitleBarCaptionMode.flutterFallback;
        problems.remove('titleBarTheme');
      } on Object catch (fallbackError) {
        problems['titleBarTheme'] = '$fallbackError';
        _titleBarCaptionMode = TitleBarCaptionMode.system;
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
  Future<void> setDockIconVisible(bool visible) =>
      _window.setDockIconVisible(visible);

  @override
  PreviousSession get previousSession => _previousSession;

  @override
  Future<void> recordExitIntent(ExitIntent intent) async {
    await _ledger?.recordExit(intent);
  }

  /// Calls made while one is in progress share its result. A failed quit can
  /// be tried again.
  @override
  Future<void> quit({ExitIntent? intent}) {
    _quitIntent ??= intent;
    return _quit ??= _performQuit().onError<Object>((error, stackTrace) {
      _quit = null;
      _quitIntent = null;
      Error.throwWithStackTrace(error, stackTrace);
    });
  }

  Future<void> _performQuit() async {
    await _saveBounds();
    await _enqueueHotkeyUpdate(_quitHotkeys);
    _quitting = true;
    final ledger = _ledger;
    if (ledger != null) {
      final reason = _quitIntent ?? ledger.exitIntent ?? ExitIntent.userQuit;
      // Quitting must not depend on the record.
      await _ignoreErrors(() => ledger.recordExit(reason));
    }
    _closing = true;
    try {
      await _window.close();
    } on Object {
      _closing = false;
      _quitting = false;
      if (ledger != null) await _ignoreErrors(ledger.cancelExit);
      rethrow;
    }
  }

  /// Applies a state change to the ledger, unless the exit is already recorded.
  Future<void> _updateLedger(
    Future<void> Function(SessionLedger ledger) update,
  ) async {
    final ledger = _ledger;
    if (ledger == null || _quitting) return;
    await _ignoreErrors(() => update(ledger));
  }

  @override
  Future<void> setAutoStart(bool enabled) async {
    await _initialized();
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
    await _initialized();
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
      DesktopEvent(
        type: DesktopEventType.notificationActivation,
        id: id,
        data: data,
      ),
      key: 'notification:$id',
    );
  }

  @override
  Future<void> setTrayIcon(String assetPath, {bool? isTemplate}) async {
    await _initialized();
    final port = _tray;
    if (port == null || !_trayReady) {
      throw UnsupportedError('Tray is not available');
    }
    await port.setIcon(assetPath, isTemplate: isTemplate);
  }

  @override
  Future<void> setTrayTooltip(String? tooltip) async {
    await _initialized();
    final port = _tray;
    if (port == null || !_trayReady) {
      throw UnsupportedError('Tray is not available');
    }
    await port.setTooltip(tooltip);
  }

  @override
  Future<void> setTrayMenuItems(List<TrayMenuItem> items) async {
    await _initialized();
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
  Map<String, HotkeyDefinition> get registeredHotkeys =>
      Map.unmodifiable(_registeredHotkeys);

  @override
  Future<HotkeyRegistrationResult> registerHotkey(HotkeyDefinition hotkey) =>
      _enqueueHotkeyUpdate(() => _performRegisterHotkey(hotkey));

  @override
  Future<void> unregisterHotkey(String id) =>
      _enqueueHotkeyUpdate(() => _performUnregisterHotkey(id));

  @override
  Future<Map<String, HotkeyRegistrationResult>> setHotkeys(
    List<HotkeyDefinition> hotkeys,
  ) => _enqueueHotkeyUpdate(() => _performSetHotkeys(hotkeys));

  @override
  Future<void> unregisterAllHotkeys() =>
      _enqueueHotkeyUpdate(_performUnregisterAllHotkeys);

  Future<T> _enqueueHotkeyUpdate<T>(Future<T> Function() action) {
    final next = _hotkeyUpdate.then((_) => action());
    _hotkeyUpdate = next.then((_) {}, onError: (_) {});
    return next;
  }

  Future<HotkeyRegistrationResult> _performRegisterHotkey(
    HotkeyDefinition hotkey,
  ) async {
    await initialize();
    if (_disposed) {
      return HotkeyRegistrationResult(
        id: hotkey.id,
        shortcut: hotkey.shortcut,
        status: HotkeyRegistrationStatus.failed,
        error: 'Desktop coordinator has been disposed.',
      );
    }
    if (hotkey.id.trim().isEmpty) {
      return HotkeyRegistrationResult(
        id: hotkey.id,
        shortcut: hotkey.shortcut,
        status: HotkeyRegistrationStatus.failed,
        error: 'Hotkey id must not be empty.',
      );
    }
    if (!_hotkeysAvailable || _hotkeys == null) {
      return HotkeyRegistrationResult(
        id: hotkey.id,
        shortcut: hotkey.shortcut,
        status: HotkeyRegistrationStatus.unsupported,
        error: 'Global hotkeys are not available on this platform.',
      );
    }
    _desiredHotkeys[hotkey.id] = hotkey;
    if (_asleep) {
      _releaseHeldHotkey(hotkey.id, reason: 'replaced');
      _registeredHotkeys.remove(hotkey.id);
      _hotkeyConflicts.remove(hotkey.id);
      _rebuildCapabilities();
      return HotkeyRegistrationResult(
        id: hotkey.id,
        shortcut: hotkey.shortcut,
        status: HotkeyRegistrationStatus.registered,
      );
    }
    final result = await _registerSingleHotkey(hotkey);
    _rebuildCapabilities();
    return result;
  }

  Future<void> _performUnregisterHotkey(String id) async {
    await initialize();
    if (_disposed) return;
    _desiredHotkeys.remove(id);
    _hotkeyConflicts.remove(id);
    _releaseHeldHotkey(id, reason: 'unregistered');
    if (_registeredHotkeys.remove(id) != null &&
        _hotkeysAvailable &&
        _hotkeys != null) {
      await _ignoreErrors(() => _hotkeys.unregister(id));
    }
    _rebuildCapabilities();
  }

  Future<Map<String, HotkeyRegistrationResult>> _performSetHotkeys(
    List<HotkeyDefinition> hotkeys,
  ) async {
    await initialize();
    final results = <String, HotkeyRegistrationResult>{};
    if (_disposed) {
      for (final hotkey in hotkeys) {
        results[hotkey.id] = HotkeyRegistrationResult(
          id: hotkey.id,
          shortcut: hotkey.shortcut,
          status: HotkeyRegistrationStatus.failed,
          error: 'Desktop coordinator has been disposed.',
        );
      }
      return Map.unmodifiable(results);
    }
    if (!_hotkeysAvailable || _hotkeys == null) {
      for (final hotkey in hotkeys) {
        results[hotkey.id] = HotkeyRegistrationResult(
          id: hotkey.id,
          shortcut: hotkey.shortcut,
          status: HotkeyRegistrationStatus.unsupported,
          error: 'Global hotkeys are not available on this platform.',
        );
      }
      return Map.unmodifiable(results);
    }

    final nextById = <String, HotkeyDefinition>{};
    for (final hotkey in hotkeys) {
      if (hotkey.id.trim().isEmpty) {
        results[hotkey.id] = HotkeyRegistrationResult(
          id: hotkey.id,
          shortcut: hotkey.shortcut,
          status: HotkeyRegistrationStatus.failed,
          error: 'Hotkey id must not be empty.',
        );
        continue;
      }
      nextById[hotkey.id] = hotkey;
    }

    final existingIds = List<String>.of(_desiredHotkeys.keys);
    for (final id in existingIds) {
      final next = nextById[id];
      if (next == null || _registeredHotkeys[id] != next) {
        _desiredHotkeys.remove(id);
        _hotkeyConflicts.remove(id);
        _releaseHeldHotkey(
          id,
          reason: next == null ? 'unregistered' : 'replaced',
        );
        if (_registeredHotkeys.remove(id) != null && !_asleep) {
          await _ignoreErrors(() => _hotkeys.unregister(id));
        }
      }
    }

    for (final hotkey in nextById.values) {
      _desiredHotkeys[hotkey.id] = hotkey;
      if (_asleep) {
        results[hotkey.id] = HotkeyRegistrationResult(
          id: hotkey.id,
          shortcut: hotkey.shortcut,
          status: HotkeyRegistrationStatus.registered,
        );
        continue;
      }
      if (_registeredHotkeys[hotkey.id] == hotkey) {
        results[hotkey.id] = HotkeyRegistrationResult(
          id: hotkey.id,
          shortcut: hotkey.shortcut,
          status: HotkeyRegistrationStatus.registered,
        );
        continue;
      }
      results[hotkey.id] = await _registerSingleHotkey(hotkey);
    }

    _rebuildCapabilities();
    return Map.unmodifiable(results);
  }

  Future<void> _performUnregisterAllHotkeys() async {
    await initialize();
    if (_disposed) return;
    _desiredHotkeys.clear();
    _hotkeyConflicts.clear();
    _releaseAllHeldHotkeys(reason: 'unregistered');
    _registeredHotkeys.clear();
    if (_hotkeysAvailable && _hotkeys != null) {
      await _ignoreErrors(() => _hotkeys.unregisterAll());
    }
    _rebuildCapabilities();
  }

  Future<void> _quitHotkeys() async {
    if (_disposed) return;
    _desiredHotkeys.clear();
    _hotkeyConflicts.clear();
    _releaseAllHeldHotkeys(reason: 'quit');
    _registeredHotkeys.clear();
    if (_hotkeysAvailable && _hotkeys != null) {
      await _ignoreErrors(() => _hotkeys.unregisterAll());
    }
    _rebuildCapabilities();
  }

  Future<HotkeyRegistrationResult> _registerSingleHotkey(
    HotkeyDefinition hotkey,
  ) async {
    final port = _hotkeys;
    if (port == null || !_hotkeysAvailable) {
      return HotkeyRegistrationResult(
        id: hotkey.id,
        shortcut: hotkey.shortcut,
        status: HotkeyRegistrationStatus.unsupported,
        error: 'Global hotkeys are not available on this platform.',
      );
    }
    if (_registeredHotkeys.containsKey(hotkey.id)) {
      _releaseHeldHotkey(hotkey.id, reason: 'replaced');
      await _ignoreErrors(() => port.unregister(hotkey.id));
      _registeredHotkeys.remove(hotkey.id);
    }
    final HotkeyRegistrationResult result;
    try {
      result = await port.register(hotkey);
    } on Object catch (error) {
      _registeredHotkeys.remove(hotkey.id);
      _hotkeyConflicts.remove(hotkey.id);
      return HotkeyRegistrationResult(
        id: hotkey.id,
        shortcut: hotkey.shortcut,
        status: HotkeyRegistrationStatus.failed,
        error: '$error',
      );
    }
    if (result.isRegistered) {
      _registeredHotkeys[hotkey.id] = hotkey;
      _hotkeyConflicts.remove(hotkey.id);
    } else {
      _registeredHotkeys.remove(hotkey.id);
      if (result.isConflict) {
        _hotkeyConflicts[hotkey.id] =
            result.error ??
            'Shortcut ${hotkey.shortcut.toAcceleratorString()} is already registered.';
      } else {
        _hotkeyConflicts.remove(hotkey.id);
      }
    }
    return result;
  }

  @override
  bool get isOverlayVisible => _overlayReady && (_overlay?.isVisible ?? false);

  @override
  OverlayHudState? get overlayState =>
      _overlayReady ? _overlay?.currentState : null;

  @override
  Future<void> showOverlay(OverlayHudState state) async {
    await _initialized();
    final port = _requireOverlayPort();
    await port.show(state);
  }

  @override
  Future<void> updateOverlay(OverlayHudState state) async {
    await _initialized();
    final port = _requireOverlayPort();
    await port.update(state);
  }

  @override
  Future<void> setOverlayLevel(double? level) async {
    await _initialized();
    final port = _requireOverlayPort();
    await port.setLevel(clampOverlayUnit(level));
  }

  @override
  Future<void> hideOverlay() async {
    await _initialized();
    if (!_overlayReady) return;
    await _overlay?.hide();
  }

  OverlayHudPort _requireOverlayPort() {
    final port = _overlay;
    if (port == null || !_overlayReady) {
      final problem = _capabilities.problems['overlay'];
      throw UnsupportedError(
        'Overlay is not available${problem == null ? '' : ': $problem'}',
      );
    }
    return port;
  }

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    // Wait for any in-flight initialization to finish before tearing down.
    try {
      await _initializingWindow;
      await _initializing;
      await _windowUpdate;
      await _hotkeyUpdate;
    } on Object {
      // Initialization may have failed; still clean up whatever was set up.
    }
    for (final subscription in _subscriptions) {
      await subscription.cancel();
    }
    _subscriptions.clear();
    _desiredHotkeys.clear();
    _registeredHotkeys.clear();
    _hotkeyConflicts.clear();
    _heldHotkeys.clear();
    await _ignoreErrors(() async => _hotkeys?.stop());
    await _ignoreErrors(() async => _overlay?.dispose());
    await _ignoreErrors(() async => _power?.stop());
    _ledger?.dispose();
    await _ignoreErrors(() async => _sessionEnd?.disarm());
    await _ignoreErrors(() async => _tray?.dispose());
    await _ignoreErrors(_window.detach);
    _trayReady = false;
    _hotkeysAvailable = false;
    _overlayReady = false;
    _titleBarNotifier.dispose();
    _alwaysOnTop.dispose();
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
    if (_closing) return true;
    // The close at the end of quit() follows once the exit is recorded.
    if (_quitting) return false;
    // Once the app has recorded why it exits, a close comes from whatever ends
    // it, such as an installer. Hiding would keep it running.
    final exitIntent = _ledger?.exitIntent;
    // Too early to know whether the app can hide: the tray comes after the
    // first frame.
    if (exitIntent == null &&
        config.closeToTray &&
        config.tray != null &&
        _tray != null &&
        !_traySettled.isCompleted) {
      if (!_closeAwaitsTray) {
        _closeAwaitsTray = true;
        unawaited(_closeAfterTray());
      }
      return false;
    }
    final hideInstead = config.closeToTray && _trayReady && exitIntent == null;
    _emit(
      DesktopEvent(
        type: DesktopEventType.closeRequested,
        data: {'hidden': hideInstead},
      ),
    );
    if (hideInstead) {
      unawaited(_hideToTray());
    } else {
      // Defer to quit() so bounds are persisted before the window is destroyed.
      unawaited(quit(intent: exitIntent));
    }
    return false;
  }

  Future<void> _closeAfterTray() async {
    unawaited(_ignoreErrors(initialize));
    await _traySettled.future;
    _closeAwaitsTray = false;
    if (!_disposed) _onCloseRequested();
  }

  /// A close that would end the app without asking. Quitting in order saves
  /// the bounds and records why, and hiding would only be undone by the next
  /// one.
  void _onForcedClose() {
    if (_closing || _quitting) return;
    _emit(
      const DesktopEvent(
        type: DesktopEventType.closeRequested,
        data: {'hidden': false},
      ),
    );
    unawaited(quit());
  }

  Future<void> _hideToTray() async {
    await _saveBounds();
    await hide();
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
      if (bounds == null || !bounds.isValid) return;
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
        DesktopEvent(
          type: DesktopEventType.protocolActivation,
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
        DesktopEvent(type: DesktopEventType.secondaryLaunch, arguments: exact),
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
      DesktopEvent(
        type: DesktopEventType.protocolActivation,
        id: link.toString(),
        uri: link,
      ),
      key: 'link:$link',
    );
  }

  /// The native side has already written the marker. This keeps later state
  /// changes from replacing it.
  void _onSessionEnding(ExitIntent intent) {
    final ledger = _ledger;
    if (ledger != null) {
      unawaited(_ignoreErrors(() => ledger.endSession(intent)));
    }
    _emit(
      DesktopEvent(
        type: DesktopEventType.sessionEnding,
        data: {'intent': intent.name},
      ),
    );
  }

  void _onPowerSignal(PowerSignal signal) {
    switch (signal) {
      case PowerSignal.suspending:
        if (_asleep) return;
        _asleep = true;
        _emit(const DesktopEvent(type: DesktopEventType.suspending));
        unawaited(_updateLedger((ledger) => ledger.suspend()));
        unawaited(_enqueueHotkeyUpdate(_suspendHotkeys));
      case PowerSignal.resumed:
        // The system can announce one wake more than once.
        if (!_asleep) return;
        _asleep = false;
        _emit(const DesktopEvent(type: DesktopEventType.resumed));
        unawaited(_updateLedger((ledger) => ledger.resume()));
        unawaited(_enqueueHotkeyUpdate(_resumeHotkeys));
    }
  }

  Future<void> _suspendHotkeys() async {
    if (_disposed || !_hotkeysAvailable || _hotkeys == null) return;
    _releaseAllHeldHotkeys(reason: 'suspending');
    _registeredHotkeys.clear();
    await _ignoreErrors(() => _hotkeys.unregisterAll());
    _rebuildCapabilities();
  }

  Future<void> _resumeHotkeys() async {
    if (_disposed || _quitting || _asleep) return;
    if (!_hotkeysAvailable || _hotkeys == null) return;
    for (final hotkey in List<HotkeyDefinition>.of(_desiredHotkeys.values)) {
      await _registerSingleHotkey(hotkey);
    }
    _rebuildCapabilities();
  }

  void _onHotkeySignal(HotkeySignal signal) {
    if (_disposed || _asleep) return;
    final definition = _registeredHotkeys[signal.id];
    if (definition == null) return;
    final shortcutData = {
      'shortcut': definition.shortcut.toAcceleratorString(),
    };
    switch (signal.kind) {
      case HotkeySignalKind.triggered:
        if (definition.mode != HotkeyMode.trigger) return;
        _emit(
          DesktopEvent(
            type: DesktopEventType.hotkeyTriggered,
            id: definition.id,
            data: shortcutData,
          ),
        );
      case HotkeySignalKind.pressed:
        if (definition.mode != HotkeyMode.hold) return;
        if (!_heldHotkeys.add(definition.id)) return;
        _emit(
          DesktopEvent(
            type: DesktopEventType.hotkeyPressed,
            id: definition.id,
            data: shortcutData,
          ),
        );
      case HotkeySignalKind.released:
        if (definition.mode != HotkeyMode.hold) return;
        if (!_heldHotkeys.remove(definition.id)) return;
        _emit(
          DesktopEvent(
            type: DesktopEventType.hotkeyReleased,
            id: definition.id,
            data: shortcutData,
          ),
        );
    }
  }

  void _releaseHeldHotkey(String id, {required String reason}) {
    if (!_heldHotkeys.remove(id)) return;
    final definition = _registeredHotkeys[id] ?? _desiredHotkeys[id];
    _emit(
      DesktopEvent(
        type: DesktopEventType.hotkeyReleased,
        id: id,
        data: {
          if (definition != null)
            'shortcut': definition.shortcut.toAcceleratorString(),
          'cancelled': true,
          'reason': reason,
        },
      ),
    );
  }

  void _releaseAllHeldHotkeys({required String reason}) {
    for (final id in List<String>.of(_heldHotkeys)) {
      _releaseHeldHotkey(id, reason: reason);
    }
  }

  void _activate(DesktopEvent event, {required String key}) {
    final now = _now();
    _seen.removeWhere(
      (_, at) => now.difference(at) > config.deduplicationWindow,
    );
    if (_seen.containsKey(key)) return;
    _seen[key] = now;
    _emit(event);
  }

  void _emit(DesktopEvent event) {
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
