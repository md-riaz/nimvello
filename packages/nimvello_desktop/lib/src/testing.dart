/// In-memory fakes of every port, for unit-testing the coordinator without
/// any desktop package.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui';

import 'ports.dart';
import 'session/session_ledger.dart';
import 'service.dart';
import 'hotkey/hotkey.dart';
import 'input/clipboard_paste.dart';
import 'input/foreground_window.dart';
import 'input/secure_field_guard.dart';
import 'input/text_injection.dart';
import 'overlay/overlay_hud.dart';
import 'permissions/permissions.dart';

/// In-memory [WindowPort].
class FakeWindowPort implements WindowPort, DisplayPort, ForcedClosePort {
  bool attached = false;
  bool visible = true;
  bool focused = true;
  bool minimized = false;
  bool skipTaskbar = false;
  bool closed = false;
  bool Function()? onCloseRequested;
  @override
  void Function()? onForcedClose;
  WindowBounds? currentBounds;
  List<Rect> workAreas = const [];
  Size? minimumSize;
  Size? size;
  TitleBarStyle titleBarStyle = TitleBarStyle.normal;
  TitleBarTheme? titleBarTheme;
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
  Future<void> setTitleBarStyle(TitleBarStyle style) async {
    titleBarStyle = style;
  }

  @override
  Future<void> setTitleBarTheme(TitleBarTheme? theme) async {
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

/// In-memory [DesktopStoragePort].
class FakeDesktopStoragePort implements DesktopStoragePort {
  final Map<String, String> values = {};

  @override
  Future<String?> get(String key) async => values[key];

  @override
  Future<void> set(String key, String value) async => values[key] = value;
}

/// In-memory [SessionMarkerPort].
class FakeSessionMarkerPort implements SessionMarkerPort {
  FakeSessionMarkerPort([this.marker]);

  String? marker;

  /// Set to make reads or writes fail.
  bool failReads = false;
  bool failWrites = false;

  /// When set, a write waits for this future.
  Future<void>? gate;

  /// Every marker written, oldest first.
  final List<String> writes = [];

  @override
  Future<String?> read() async {
    if (failReads) throw StateError('Session marker is not readable');
    return marker;
  }

  @override
  Future<void> write(String marker) async {
    await gate;
    if (failWrites) throw StateError('Session marker is not writable');
    writes.add(marker);
    this.marker = marker;
  }
}

/// In-memory [SessionEndPort]. Like the native side, [end] writes the armed
/// marker to [marker] before it reports the event.
class FakeSessionEndPort implements SessionEndPort {
  FakeSessionEndPort({this.marker});

  final FakeSessionMarkerPort? marker;
  final _ending = StreamController<ExitIntent>.broadcast(sync: true);

  /// The armed markers, or `null` while disarmed.
  String? shutdownMarker;
  String? closeAppMarker;

  @override
  Future<void> arm({
    required String shutdownMarker,
    required String closeAppMarker,
  }) async {
    this.shutdownMarker = shutdownMarker;
    this.closeAppMarker = closeAppMarker;
  }

  @override
  Future<void> disarm() async {
    shutdownMarker = null;
    closeAppMarker = null;
  }

  @override
  Stream<ExitIntent> get ending => _ending.stream;

  /// Ends the session, as a shutdown does, or an installer with [closeApp].
  void end({bool closeApp = false}) {
    final armed = closeApp ? closeAppMarker : shutdownMarker;
    if (armed != null) marker?.marker = armed;
    _ending.add(
      closeApp ? ExitIntent.updateRestart : ExitIntent.systemShutdown,
    );
  }
}

/// In-memory [TrayPort].
class FakeTrayPort implements TrayPort {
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
  List<TrayMenuItem> menuItems = [];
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
    required List<TrayMenuItem> items,
    required void Function() onShow,
    required void Function() onQuit,
  }) async {
    menuItems = items;
    menuOnShow = onShow;
    menuOnQuit = onQuit;
  }

  @override
  Future<bool> setup({
    required TrayConfig config,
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

/// In-memory [AutoStartPort].
class FakeAutoStartPort implements AutoStartPort {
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

/// In-memory [SingleInstancePort].
class FakeSingleInstancePort implements SingleInstancePort {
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

/// In-memory [StartupPort].
class FakeStartupPort implements StartupPort {
  FakeStartupPort({this.hidden = false, this.autoStart = false});

  /// The runner's `start_hidden` option, until [setStartHidden] replaces it.
  bool hidden;

  /// Set to `true` to simulate a launch at login.
  bool autoStart;

  /// Every value given to [setStartHidden], oldest first.
  final List<bool> startHidden = [];

  @override
  Future<void> setStartHidden(bool hidden) async {
    startHidden.add(hidden);
    this.hidden = hidden;
  }

  @override
  Future<bool> isHidden() async => hidden || autoStart;
}

/// In-memory [LinkPort].
class FakeLinkPort implements LinkPort {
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

/// In-memory [PowerPort].
class FakePowerPort implements PowerPort {
  bool started = false;
  bool supported = true;
  final StreamController<PowerSignal> _controller =
      StreamController<PowerSignal>.broadcast();

  @override
  Future<bool> start() async {
    if (!supported) return false;
    started = true;
    return true;
  }

  @override
  Stream<PowerSignal> get signals => _controller.stream;

  void add(PowerSignal signal) => _controller.add(signal);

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

  void trigger(String id) =>
      _controller.add(HotkeySignal(id: id, kind: HotkeySignalKind.triggered));

  void press(String id) =>
      _controller.add(HotkeySignal(id: id, kind: HotkeySignalKind.pressed));

  void release(String id) =>
      _controller.add(HotkeySignal(id: id, kind: HotkeySignalKind.released));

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

/// In-memory [ForegroundAppPort].
class FakeForegroundAppPort implements ForegroundAppPort {
  bool appForeground = false;
  bool supported = true;
  ForegroundTarget? target;
  int isAppForegroundCalls = 0;
  int captureTargetCalls = 0;

  @override
  Future<bool> isAppForeground() async {
    isAppForegroundCalls++;
    if (!supported) return false;
    return appForeground;
  }

  @override
  Future<ForegroundTarget?> captureTarget() async {
    captureTargetCalls++;
    if (!supported) return null;
    return target;
  }
}

/// In-memory [ClipboardPastePort].
class FakeClipboardPastePort implements ClipboardPastePort {
  FakeClipboardPastePort({
    this.plainText,
    List<ClipboardEntry> entries = const [],
    this.sequenceNumber = 0,
  }) : entries = List<ClipboardEntry>.of(entries);

  String? plainText;
  List<ClipboardEntry> entries;
  int sequenceNumber;
  bool failOnWrite = false;
  bool failOnRestore = false;
  int readCalls = 0;
  int writeCalls = 0;
  int snapshotCalls = 0;
  int restoreCalls = 0;

  /// Simulates another application overwriting the clipboard concurrently.
  void simulateExternalWrite(
    String text, {
    List<ClipboardEntry>? customEntries,
  }) {
    sequenceNumber++;
    plainText = text;
    entries =
        customEntries ??
        [
          ClipboardEntry(
            formatName: 'text/plain',
            bytes: Uint8List.fromList(utf8.encode(text)),
          ),
        ];
  }

  @override
  Future<String?> readText() async {
    readCalls++;
    return plainText;
  }

  @override
  Future<int?> writeText(String text) async {
    writeCalls++;
    if (failOnWrite) {
      throw StateError('Simulated clipboard write failure.');
    }
    sequenceNumber++;
    plainText = text;
    entries = [
      ClipboardEntry(
        formatName: 'text/plain',
        bytes: Uint8List.fromList(utf8.encode(text)),
      ),
    ];
    return sequenceNumber;
  }

  @override
  Future<ClipboardSnapshot> snapshot() async {
    snapshotCalls++;
    return ClipboardSnapshot(
      plainText: plainText,
      entries: [
        for (final entry in entries)
          ClipboardEntry(
            formatId: entry.formatId,
            formatName: entry.formatName,
            bytes: Uint8List.fromList(entry.bytes),
          ),
      ],
      sequenceNumber: sequenceNumber,
    );
  }

  @override
  Future<bool> restore(
    ClipboardSnapshot snapshot, {
    int? expectedSequenceNumber,
  }) async {
    restoreCalls++;
    if (failOnRestore) {
      throw StateError('Simulated clipboard restore failure.');
    }
    if (expectedSequenceNumber != null &&
        sequenceNumber != expectedSequenceNumber) {
      return false;
    }
    sequenceNumber++;
    plainText = snapshot.plainText;
    entries = [
      for (final entry in snapshot.entries)
        ClipboardEntry(
          formatId: entry.formatId,
          formatName: entry.formatName,
          bytes: Uint8List.fromList(entry.bytes),
        ),
    ];
    return true;
  }
}

/// In-memory [TextInjectionPort].
class FakeTextInjectionPort implements TextInjectionPort {
  bool modifiersReleased = true;
  bool pasteSuccess = true;
  bool typeSuccess = true;
  bool throwOnPaste = false;
  bool throwOnType = false;
  int waitForModifiersCalls = 0;
  int pasteShortcutCalls = 0;
  final List<String> typedTexts = [];
  final List<String> operations = [];
  void Function()? onPasteShortcut;

  @override
  Future<bool> waitForModifiersRelease({
    Duration timeout = const Duration(seconds: 2),
    Duration pollInterval = const Duration(milliseconds: 15),
  }) async {
    waitForModifiersCalls++;
    operations.add('waitForModifiers');
    return modifiersReleased;
  }

  @override
  Future<bool> sendPasteShortcut() async {
    pasteShortcutCalls++;
    operations.add('pasteShortcut');
    onPasteShortcut?.call();
    if (throwOnPaste) {
      throw StateError('Simulated paste shortcut failure.');
    }
    return pasteSuccess;
  }

  @override
  Future<bool> typeText(String text) async {
    operations.add('typeText:$text');
    if (throwOnType) {
      throw StateError('Simulated Unicode typing failure.');
    }
    typedTexts.add(text);
    return typeSuccess;
  }
}

/// In-memory [SecureFieldGuardPort].
class FakeSecureFieldGuardPort implements SecureFieldGuardPort {
  SecureFieldStatus status = SecureFieldStatus.standard;
  String? reason;
  String? controlType;
  int checkCalls = 0;

  @override
  Future<SecureFieldCheck> checkFocusedField() async {
    checkCalls++;
    return SecureFieldCheck(
      status: status,
      reason: reason,
      controlType: controlType,
    );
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
