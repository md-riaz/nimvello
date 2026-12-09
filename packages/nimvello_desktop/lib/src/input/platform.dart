import 'dart:io';

import 'clipboard_paste.dart';
import 'foreground_window.dart';
import 'macos.dart';
import 'secure_field_guard.dart';
import 'text_injection.dart';
import 'windows.dart';

/// Platform-dispatching [ForegroundAppPort] selecting Windows or macOS at
/// runtime and degrading gracefully on unsupported platforms.
class PlatformForegroundAppAdapter implements ForegroundAppPort {
  const PlatformForegroundAppAdapter();

  static const _win32 = Win32ForegroundAppAdapter();
  static const _macos = MacosForegroundAppAdapter();

  @override
  Future<bool> isAppForeground() {
    if (Platform.isWindows) return _win32.isAppForeground();
    if (Platform.isMacOS) return _macos.isAppForeground();
    return Future<bool>.value(false);
  }

  @override
  Future<ForegroundTarget?> captureTarget() {
    if (Platform.isWindows) return _win32.captureTarget();
    if (Platform.isMacOS) return _macos.captureTarget();
    return Future<ForegroundTarget?>.value(null);
  }
}

/// Platform-dispatching [ClipboardPastePort] selecting Windows or macOS at
/// runtime and degrading gracefully on unsupported platforms.
class PlatformClipboardPasteAdapter implements ClipboardPastePort {
  const PlatformClipboardPasteAdapter();

  static const _win32 = Win32ClipboardPasteAdapter();
  static const _macos = MacosClipboardPasteAdapter();

  @override
  Future<String?> readText() {
    if (Platform.isWindows) return _win32.readText();
    if (Platform.isMacOS) return _macos.readText();
    return Future<String?>.value(null);
  }

  @override
  Future<int?> writeText(String text) {
    if (Platform.isWindows) return _win32.writeText(text);
    if (Platform.isMacOS) return _macos.writeText(text);
    return Future<int?>.value(null);
  }

  @override
  Future<ClipboardSnapshot> snapshot() {
    if (Platform.isWindows) return _win32.snapshot();
    if (Platform.isMacOS) return _macos.snapshot();
    return Future<ClipboardSnapshot>.value(ClipboardSnapshot());
  }

  @override
  Future<bool> restore(
    ClipboardSnapshot snapshot, {
    int? expectedSequenceNumber,
  }) {
    if (Platform.isWindows) {
      return _win32.restore(
        snapshot,
        expectedSequenceNumber: expectedSequenceNumber,
      );
    }
    if (Platform.isMacOS) {
      return _macos.restore(
        snapshot,
        expectedSequenceNumber: expectedSequenceNumber,
      );
    }
    return Future<bool>.value(false);
  }
}

/// Platform-dispatching [TextInjectionPort] selecting Windows or macOS at
/// runtime and degrading gracefully on unsupported platforms.
class PlatformTextInjectionAdapter implements TextInjectionPort {
  const PlatformTextInjectionAdapter();

  static const _win32 = Win32TextInjectionAdapter();
  static const _macos = MacosTextInjectionAdapter();

  @override
  Future<bool> waitForModifiersRelease({
    Duration timeout = const Duration(seconds: 2),
    Duration pollInterval = const Duration(milliseconds: 15),
  }) {
    if (Platform.isWindows) {
      return _win32.waitForModifiersRelease(
        timeout: timeout,
        pollInterval: pollInterval,
      );
    }
    if (Platform.isMacOS) {
      return _macos.waitForModifiersRelease(
        timeout: timeout,
        pollInterval: pollInterval,
      );
    }
    return Future<bool>.value(false);
  }

  @override
  Future<bool> sendPasteShortcut() {
    if (Platform.isWindows) return _win32.sendPasteShortcut();
    if (Platform.isMacOS) return _macos.sendPasteShortcut();
    return Future<bool>.value(false);
  }

  @override
  Future<bool> typeText(String text) {
    if (Platform.isWindows) return _win32.typeText(text);
    if (Platform.isMacOS) return _macos.typeText(text);
    return Future<bool>.value(false);
  }
}

/// Platform-dispatching [SecureFieldGuardPort] selecting Windows or macOS at
/// runtime and degrading gracefully on unsupported platforms.
class PlatformSecureFieldGuardAdapter implements SecureFieldGuardPort {
  const PlatformSecureFieldGuardAdapter();

  static const _win32 = Win32SecureFieldGuardAdapter();
  static const _macos = MacosSecureFieldGuardAdapter();

  @override
  Future<SecureFieldCheck> checkFocusedField() {
    if (Platform.isWindows) return _win32.checkFocusedField();
    if (Platform.isMacOS) return _macos.checkFocusedField();
    return Future<SecureFieldCheck>.value(
      const SecureFieldCheck(
        status: SecureFieldStatus.unavailable,
        reason: 'Secure field inspection is not supported on this platform.',
      ),
    );
  }
}
