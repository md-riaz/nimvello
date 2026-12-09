/// In-memory fakes of every port, for unit-testing the coordinator without
/// any desktop package.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui';

import 'desktop_ports.dart';
import 'desktop_service.dart';
import 'input/clipboard_paste.dart';
import 'input/foreground_window.dart';
import 'input/secure_field_guard.dart';
import 'input/text_injection.dart';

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
