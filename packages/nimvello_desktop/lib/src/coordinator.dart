import 'dart:async';
import 'dart:ui';

import 'package:flutter/foundation.dart';

import 'controllers/activation_controller.dart';
import 'controllers/async.dart';
import 'controllers/auto_start_controller.dart';
import 'controllers/capability_board.dart';
import 'controllers/contracts.dart';
import 'controllers/event_hub.dart';
import 'controllers/hotkey_controller.dart';
import 'controllers/overlay_controller.dart';
import 'controllers/session_controller.dart';
import 'controllers/startup_gate.dart';
import 'controllers/startup_report.dart';
import 'controllers/title_bar_controller.dart';
import 'controllers/tray_controller.dart';
import 'controllers/window_controller.dart';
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
///
/// Each part of that state belongs to one controller under `controllers/`.
/// This class composes them and orders startup, quitting, close requests, and
/// teardown, which span several of them.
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
  final DateTime Function() _now;

  /// Storage key under which the window bounds are saved.
  static const boundsKey = WindowController.boundsKey;

  /// Storage key under which the always-on-top choice is saved.
  static const alwaysOnTopKey = WindowController.alwaysOnTopKey;

  final Disposal _disposal = Disposal();
  late final DesktopEventHub _events = DesktopEventHub(_disposal);
  late final StartupGate _gate = StartupGate(
    window: _initializeWindow,
    services: _initializeServices,
  );
  late final CapabilityBoard _board = CapabilityBoard(
    captionMode: () => _titleBar.captionMode,
    hotkeysAvailable: () => _hotkeyController.isAvailable,
    hotkeyConflicts: () => _hotkeyController.conflicts,
  );

  /// Orders the title bar and always-on-top changes, which both rewrite
  /// [DesktopCapabilities.problems].
  final SerialQueue _windowUpdates = SerialQueue();

  late final WindowController _windowController = WindowController(
    config: config,
    window: _window,
    storage: _storage,
    updates: _windowUpdates,
    disposal: _disposal,
    startup: _gate,
    capabilities: _board,
  );
  late final TitleBarController _titleBar = TitleBarController(
    config: config,
    window: _window,
    updates: _windowUpdates,
    disposal: _disposal,
    startup: _gate,
    capabilities: _board,
  );
  late final TrayController _trayController = TrayController(
    config: config.tray,
    port: _tray,
    startup: _gate,
    onShow: show,
    onQuit: quit,
  );
  late final SessionController _session = SessionController(
    marker: config.sessionLedger ? _sessionMarker : null,
    end: _sessionEnd,
    power: _power,
    events: _events,
  );
  late final HotkeyController _hotkeyController = HotkeyController(
    port: _hotkeys,
    events: _events,
    disposal: _disposal,
    session: _session,
    startup: _gate,
    capabilities: _board,
  );
  late final ActivationController _activation = ActivationController(
    config: config,
    singleInstance: _singleInstance,
    links: _links,
    events: _events,
    onSecondaryShow: show,
    now: _now,
  );
  late final OverlayController _overlayController = OverlayController(
    port: _overlay,
    startup: _gate,
    capabilities: _board,
  );
  late final AutoStartController _autoStartController = AutoStartController(
    config: config,
    port: _autoStart,
    startup: _gate,
    capabilities: _board,
  );

  Future<void>? _quit;
  ExitIntent? _quitIntent;
  bool _closing = false;
  bool _closeAwaitsTray = false;

  @override
  Stream<DesktopEvent> get events => _events.stream;

  @override
  DesktopCapabilities get capabilities => _board.capabilities;

  @override
  late final TextInjector textInjector = TextInjector(
    foreground: _foreground,
    clipboard: _clipboard,
    textInjection: _textInjection,
    secureField: _secureField,
  );

  @override
  Future<void> initialize() => _gate.ready();

  /// The part of [initialize] that decides what the first frame looks like and
  /// whether there is one: the single instance, the window and its geometry,
  /// and starting hidden, which needs the tray. [initialize] does the rest.
  Future<void> initializeWindow() => _gate.windowReady();

  Future<void> _initializeWindow() async {
    if (_disposal.isDisposed) return;

    final report = StartupReport(_disposal);

    // First, so a second copy exits before it creates a tray icon or window
    // listeners of its own.
    final singleInstance = await _activation.claimInstance(report);

    _session.listenForSessionEnd();
    // After the claim, so a second copy never touches the record of the first.
    await _session.openLedger(report, ownsInstance: singleInstance);

    final window = await report.attempt(
      'window',
      () => _windowController.attach(
        onCloseRequested: _onCloseRequested,
        onForcedClose: _onForcedClose,
      ),
    );

    if (window) {
      await _windowController.applyStartupState(report);
      await _titleBar.applyStartupStyle(report);
    }
    await _titleBar.applyStartupTheme(report, windowAttached: window);

    // A hidden app is opened from the tray, so it cannot wait.
    final trayFirst = window && config.startHidden;
    if (trayFirst) await _trayController.setUp(report);

    var hidden = false;
    if (window && config.startHidden) {
      if (_trayController.isReady) {
        hidden = await report.attempt('startHidden', () async {
          await _windowController.hideAtStartup();
          return true;
        });
      } else if (config.tray == null) {
        report.problems['startHidden'] = 'Tray is not configured.';
      }
    }
    // The runner shows the window at the first frame, which comes later. It must
    // show it when there is no tray to open the app from.
    await ignoreErrors(() async => _startup?.setStartHidden(hidden));

    _board.publish(
      DesktopCapabilities(
        window: window,
        tray: _trayController.isReady,
        singleInstance: singleInstance,
        foregroundDetection: _foreground != null,
        clipboardPaste: _clipboard != null,
        textInjection: _textInjection != null,
        secureFieldGuard: _secureField != null,
        alwaysOnTop: window && _windowController.canPin,
        titleBarCaptionMode: _titleBar.captionMode,
        problems: Map.unmodifiable(report.problems),
      ),
    );
    _titleBar.notifyListeners();
    await _session.started(
      hidden || await _runnerKeepsHidden()
          ? SessionState.hidden
          : SessionState.visible,
    );
  }

  Future<void> _initializeServices() async {
    if (_disposal.isDisposed) return;

    final report = StartupReport(_disposal);

    if (!(capabilities.window && config.startHidden)) {
      await _trayController.setUp(report);
    }
    final autoStart = await _autoStartController.setUp(report);
    final power = await _session.startPower(
      report,
      onTransition: _onPowerTransition,
    );
    final links = await _activation.startLinks(report);
    await _hotkeyController.start(report, config.hotkeys);
    await _overlayController.setUp(report);

    final current = capabilities;
    _board.publish(
      DesktopCapabilities(
        window: current.window,
        tray: _trayController.isReady,
        autoStart: autoStart,
        singleInstance: current.singleInstance,
        protocolLinks: links,
        powerEvents: power,
        hotkeysAvailable: _hotkeyController.isAvailable,
        foregroundDetection: current.foregroundDetection,
        clipboardPaste: current.clipboardPaste,
        textInjection: current.textInjection,
        secureFieldGuard: current.secureFieldGuard,
        overlay: _overlayController.isReady,
        alwaysOnTop: current.alwaysOnTop,
        titleBarCaptionMode: _titleBar.captionMode,
        // The window phase and later title bar changes reported theirs already.
        problems: Map.unmodifiable({...current.problems, ...report.problems}),
        hotkeyConflicts: _hotkeyController.conflicts,
      ),
    );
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
    await _windowController.show(focus: focus);
    await _session.setState(SessionState.visible);
  }

  @override
  Future<void> hide() async {
    await _windowController.hide();
    await _session.setState(SessionState.hidden);
  }

  @override
  Future<void> setMinimumSize(Size size) =>
      _windowController.setMinimumSize(size);

  @override
  Future<void> setSize(Size size) => _windowController.setSize(size);

  @override
  bool get isCompactWindow => _windowController.isCompact;

  @override
  Future<void> toggleCompactWindow(Size compactSize) =>
      _windowController.toggleCompact(compactSize);

  @override
  ValueListenable<bool> get alwaysOnTop => _windowController.alwaysOnTop;

  @override
  Future<void> setAlwaysOnTop(bool value) =>
      _windowController.setAlwaysOnTop(value);

  @override
  Future<void> setTitleBarStyle(TitleBarStyle style) =>
      _titleBar.setStyle(style);

  @override
  TitleBarTheme? get titleBarTheme => _titleBar.theme;

  @override
  Listenable get titleBarListenable => _titleBar.listenable;

  @override
  Future<void> setTitleBarTheme(TitleBarTheme? theme) =>
      _titleBar.setTheme(theme);

  @override
  Future<void> setWindowButtonVisibility(bool visible) =>
      _windowController.setButtonVisibility(visible);

  @override
  Future<void> setDockIconVisible(bool visible) =>
      _windowController.setDockIconVisible(visible);

  @override
  PreviousSession get previousSession => _session.previousSession;

  @override
  Future<void> recordExitIntent(ExitIntent intent) =>
      _session.recordExitIntent(intent);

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
    await _windowController.saveBounds();
    await _hotkeyController.releaseForQuit();
    await _session.beginExit(_quitIntent);
    _closing = true;
    try {
      await _windowController.close();
    } on Object {
      _closing = false;
      await _session.cancelExit();
      rethrow;
    }
  }

  @override
  Future<void> setAutoStart(bool enabled) =>
      _autoStartController.setEnabled(enabled);

  @override
  Future<bool> isAutoStartEnabled() => _autoStartController.isEnabled();

  @override
  void reportNotificationActivation({
    required String id,
    Map<String, Object?> data = const {},
  }) => _activation.reportNotification(id: id, data: data);

  @override
  Future<void> setTrayIcon(String assetPath, {bool? isTemplate}) =>
      _trayController.setIcon(assetPath, isTemplate: isTemplate);

  @override
  Future<void> setTrayTooltip(String? tooltip) =>
      _trayController.setTooltip(tooltip);

  @override
  Future<void> setTrayMenuItems(List<TrayMenuItem> items) =>
      _trayController.setMenuItems(items);

  @override
  Map<String, HotkeyDefinition> get registeredHotkeys =>
      _hotkeyController.registered;

  @override
  Future<HotkeyRegistrationResult> registerHotkey(HotkeyDefinition hotkey) =>
      _hotkeyController.register(hotkey);

  @override
  Future<void> unregisterHotkey(String id) => _hotkeyController.unregister(id);

  @override
  Future<Map<String, HotkeyRegistrationResult>> setHotkeys(
    List<HotkeyDefinition> hotkeys,
  ) => _hotkeyController.setAll(hotkeys);

  @override
  Future<void> unregisterAllHotkeys() => _hotkeyController.unregisterAll();

  @override
  bool get isOverlayVisible => _overlayController.isVisible;

  @override
  OverlayHudState? get overlayState => _overlayController.state;

  @override
  Future<void> showOverlay(OverlayHudState state) =>
      _overlayController.show(state);

  @override
  Future<void> updateOverlay(OverlayHudState state) =>
      _overlayController.update(state);

  @override
  Future<void> setOverlayLevel(double? level) =>
      _overlayController.setLevel(level);

  @override
  Future<void> hideOverlay() => _overlayController.hide();

  @override
  Future<void> dispose() async {
    if (_disposal.isDisposed) return;
    _disposal.isDisposed = true;
    // Wait for any in-flight initialization to finish before tearing down.
    try {
      await _gate.settled();
      await _windowUpdates.idle;
      await _hotkeyController.idle;
    } on Object {
      // Initialization may have failed; still clean up whatever was set up.
    }
    // Every native callback source goes quiet before any port is torn down.
    await _session.cancelSubscriptions();
    await _activation.cancelSubscriptions();
    await _hotkeyController.cancelSubscriptions();
    await _hotkeyController.dispose();
    await _overlayController.dispose();
    await _session.dispose();
    await ignoreErrors(_trayController.dispose);
    await ignoreErrors(_windowController.detach);
    _titleBar.dispose();
    _windowController.dispose();
    await _events.close();
  }

  /// Decides a close request: `true` lets the window close.
  bool _onCloseRequested() {
    if (_closing) return true;
    // The close at the end of quit() follows once the exit is recorded.
    if (_session.isExiting) return false;
    // Once the app has recorded why it exits, a close comes from whatever ends
    // it, such as an installer. Hiding would keep it running.
    final exitIntent = _session.exitIntent;
    // Too early to know whether the app can hide: the tray comes after the
    // first frame.
    if (exitIntent == null && config.closeToTray && _trayController.isPending) {
      if (!_closeAwaitsTray) {
        _closeAwaitsTray = true;
        unawaited(_closeAfterTray());
      }
      return false;
    }
    final hideInstead =
        config.closeToTray && _trayController.isReady && exitIntent == null;
    _events.emit(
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
    unawaited(ignoreErrors(initialize));
    await _trayController.settled;
    _closeAwaitsTray = false;
    if (!_disposal.isDisposed) _onCloseRequested();
  }

  /// A close that would end the app without asking. Quitting in order saves
  /// the bounds and records why, and hiding would only be undone by the next
  /// one.
  void _onForcedClose() {
    if (_closing || _session.isExiting) return;
    _events.emit(
      const DesktopEvent(
        type: DesktopEventType.closeRequested,
        data: {'hidden': false},
      ),
    );
    unawaited(quit());
  }

  Future<void> _hideToTray() async {
    await _windowController.saveBounds();
    await hide();
  }

  void _onPowerTransition(PowerSignal signal) {
    switch (signal) {
      case PowerSignal.suspending:
        unawaited(_hotkeyController.suspend());
      case PowerSignal.resumed:
        unawaited(_hotkeyController.resume());
    }
  }
}
