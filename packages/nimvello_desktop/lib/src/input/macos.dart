import 'dart:ffi';
import 'dart:io';

import 'clipboard_paste.dart';
import 'foreground_window.dart';
import 'macos/bindings.dart';
import 'secure_field_guard.dart';
import 'text_injection.dart';

/// macOS AppKit / ApplicationServices implementation of [ForegroundAppPort].
///
/// Uses `NSWorkspace.sharedWorkspace.frontmostApplication` and (when
/// Accessibility permission is granted) `AXUIElement` for the active window
/// title.
class MacosForegroundAppAdapter implements ForegroundAppPort {
  const MacosForegroundAppAdapter();

  @override
  Future<bool> isAppForeground() async {
    if (!Platform.isMacOS) return false;
    final ffi = MacosInputBindings.instance;
    return ffi.withAutoreleasePool(() {
      final app = _frontmostApplication(ffi);
      if (app == nullptr) return false;
      final frontPid = ffi.msgSendInt32(app, 'processIdentifier');
      return frontPid == pid;
    });
  }

  @override
  Future<ForegroundTarget?> captureTarget() async {
    if (!Platform.isMacOS) return null;
    final ffi = MacosInputBindings.instance;
    return ffi.withAutoreleasePool(() {
      final app = _frontmostApplication(ffi);
      if (app == nullptr) return null;

      final frontPid = ffi.msgSendInt32(app, 'processIdentifier');
      final bundleId = ffi.dartStringFromNsString(
        ffi.msgSend0(app, 'bundleIdentifier'),
      );
      final appName = ffi.dartStringFromNsString(
        ffi.msgSend0(app, 'localizedName'),
      );
      var url = ffi.msgSend0(app, 'executableURL');
      if (url == nullptr) {
        url = ffi.msgSend0(app, 'bundleURL');
      }
      final processPath = url == nullptr
          ? null
          : ffi.dartStringFromNsString(ffi.msgSend0(url, 'path'));

      final windowTitle = _readFocusedWindowTitle(ffi, frontPid);

      return ForegroundTarget(
        processId: frontPid <= 0 ? null : frontPid,
        appName: appName,
        bundleId: bundleId,
        processPath: processPath,
        windowTitle: windowTitle,
        isCurrentApp: frontPid == pid,
      );
    });
  }

  static Pointer<Void> _frontmostApplication(MacosInputBindings ffi) {
    final workspaceClass = ffi.getClass('NSWorkspace');
    if (workspaceClass == nullptr) return nullptr;
    final shared = ffi.msgSend0(workspaceClass, 'sharedWorkspace');
    if (shared == nullptr) return nullptr;
    return ffi.msgSend0(shared, 'frontmostApplication');
  }

  static String? _readFocusedWindowTitle(
    MacosInputBindings ffi,
    int targetPid,
  ) {
    if (targetPid <= 0 || !ffi.isAccessibilityTrusted()) return null;
    final appAx = ffi.createApplicationAxElement(targetPid);
    if (appAx == nullptr) return null;
    try {
      final focusedWindow = ffi.copyAxAttribute(appAx, 'AXFocusedWindow');
      if (focusedWindow == nullptr) return null;
      try {
        final title = ffi.copyAxAttribute(focusedWindow, 'AXTitle');
        if (title == nullptr) return null;
        try {
          return ffi.dartStringFromCfString(title);
        } finally {
          ffi.cfRelease(title);
        }
      } finally {
        ffi.cfRelease(focusedWindow);
      }
    } finally {
      ffi.cfRelease(appAx);
    }
  }
}

/// macOS AppKit `NSPasteboard.generalPasteboard` implementation of
/// [ClipboardPastePort].
class MacosClipboardPasteAdapter implements ClipboardPastePort {
  const MacosClipboardPasteAdapter();

  static const _utf8PlainTextType = 'public.utf8-plain-text';
  static const _legacyStringType = 'NSStringPboardType';

  @override
  Future<String?> readText() async {
    if (!Platform.isMacOS) return null;
    final ffi = MacosInputBindings.instance;
    return ffi.withAutoreleasePool(() => _readPlainText(ffi));
  }

  @override
  Future<int?> writeText(String text) async {
    if (!Platform.isMacOS) return null;
    final ffi = MacosInputBindings.instance;
    return ffi.withAutoreleasePool(() {
      final pasteboard = _generalPasteboard(ffi);
      if (pasteboard == nullptr) return null;
      ffi.msgSendIntPtr(pasteboard, 'clearContents');

      final nsText = ffi.createCfString(text);
      final nsType = ffi.createCfString(_utf8PlainTextType);
      try {
        final ok = ffi.msgSendSet2PtrBool(
          pasteboard,
          'setString:forType:',
          nsText,
          nsType,
        );
        if (!ok) {
          throw StateError('Failed to write text to macOS pasteboard.');
        }
      } finally {
        ffi.cfRelease(nsText);
        ffi.cfRelease(nsType);
      }
      return ffi.msgSendIntPtr(pasteboard, 'changeCount');
    });
  }

  @override
  Future<ClipboardSnapshot> snapshot() async {
    if (!Platform.isMacOS) return ClipboardSnapshot();
    final ffi = MacosInputBindings.instance;
    return ffi.withAutoreleasePool(() {
      final pasteboard = _generalPasteboard(ffi);
      if (pasteboard == nullptr) return ClipboardSnapshot();

      final changeCount = ffi.msgSendIntPtr(pasteboard, 'changeCount');
      final plainText = _readPlainText(ffi);
      final entries = <ClipboardEntry>[];

      final types = ffi.msgSend0(pasteboard, 'types');
      if (types != nullptr) {
        final count = ffi.msgSendIntPtr(types, 'count');
        for (var i = 0; i < count; i++) {
          final nsType = ffi.msgSendPtrAtIndex(types, 'objectAtIndex:', i);
          if (nsType == nullptr) continue;
          final typeName = ffi.dartStringFromNsString(nsType);
          if (typeName == null || typeName.isEmpty) continue;
          final nsData = ffi.msgSend1Ptr(pasteboard, 'dataForType:', nsType);
          final bytes = ffi.dartBytesFromNsData(nsData);
          if (bytes != null) {
            entries.add(ClipboardEntry(formatName: typeName, bytes: bytes));
          }
        }
      }

      return ClipboardSnapshot(
        plainText: plainText,
        entries: entries,
        sequenceNumber: changeCount,
      );
    });
  }

  @override
  Future<bool> restore(
    ClipboardSnapshot snapshot, {
    int? expectedSequenceNumber,
  }) async {
    if (!Platform.isMacOS) return false;
    final ffi = MacosInputBindings.instance;
    return ffi.withAutoreleasePool(() {
      final pasteboard = _generalPasteboard(ffi);
      if (pasteboard == nullptr) return false;

      if (expectedSequenceNumber != null) {
        final current = ffi.msgSendIntPtr(pasteboard, 'changeCount');
        if (current != expectedSequenceNumber) return false;
      }

      ffi.msgSendIntPtr(pasteboard, 'clearContents');
      if (snapshot.isEmpty) return true;

      var restoredAny = false;
      for (final entry in snapshot.entries) {
        final typeName = entry.formatName;
        if (typeName == null || typeName.isEmpty) continue;
        final nsType = ffi.createCfString(typeName);
        final nsData = ffi.createNsData(entry.bytes);
        try {
          if (nsData != nullptr &&
              ffi.msgSendSet2PtrBool(
                pasteboard,
                'setData:forType:',
                nsData,
                nsType,
              )) {
            restoredAny = true;
          }
        } finally {
          ffi.cfRelease(nsType);
        }
      }

      if (!restoredAny && snapshot.plainText != null) {
        final nsText = ffi.createCfString(snapshot.plainText!);
        final nsType = ffi.createCfString(_utf8PlainTextType);
        try {
          restoredAny = ffi.msgSendSet2PtrBool(
            pasteboard,
            'setString:forType:',
            nsText,
            nsType,
          );
        } finally {
          ffi.cfRelease(nsText);
          ffi.cfRelease(nsType);
        }
      }

      return restoredAny;
    });
  }

  static Pointer<Void> _generalPasteboard(MacosInputBindings ffi) {
    final cls = ffi.getClass('NSPasteboard');
    if (cls == nullptr) return nullptr;
    return ffi.msgSend0(cls, 'generalPasteboard');
  }

  static String? _readPlainText(MacosInputBindings ffi) {
    final pasteboard = _generalPasteboard(ffi);
    if (pasteboard == nullptr) return null;
    for (final type in const [_utf8PlainTextType, _legacyStringType]) {
      final nsType = ffi.createCfString(type);
      try {
        final nsStr = ffi.msgSend1Ptr(pasteboard, 'stringForType:', nsType);
        final value = ffi.dartStringFromNsString(nsStr);
        if (value != null) return value;
      } finally {
        ffi.cfRelease(nsType);
      }
    }
    return null;
  }
}

/// macOS CoreGraphics (`CGEventPost` / `CGEventSourceFlagsState`)
/// implementation of [TextInjectionPort].
class MacosTextInjectionAdapter implements TextInjectionPort {
  const MacosTextInjectionAdapter();

  @override
  Future<bool> waitForModifiersRelease({
    Duration timeout = const Duration(seconds: 2),
    Duration pollInterval = const Duration(milliseconds: 15),
  }) async {
    if (!Platform.isMacOS) return false;
    final ffi = MacosInputBindings.instance;
    final stopwatch = Stopwatch()..start();
    while (ffi.areModifiersHeld()) {
      if (stopwatch.elapsed >= timeout) return false;
      await Future<void>.delayed(pollInterval);
    }
    return true;
  }

  @override
  Future<bool> sendPasteShortcut() async {
    if (!Platform.isMacOS) return false;
    return MacosInputBindings.instance.postCommandV();
  }

  @override
  Future<bool> typeText(String text) async {
    if (!Platform.isMacOS) return false;
    return MacosInputBindings.instance.postUnicodeString(text);
  }
}

/// macOS Accessibility (`AXUIElement` / `kAXSecureTextFieldSubrole`)
/// implementation of [SecureFieldGuardPort].
class MacosSecureFieldGuardAdapter implements SecureFieldGuardPort {
  const MacosSecureFieldGuardAdapter();

  static const _axFocusedElementAttr = 'AXFocusedUIElement';
  static const _axSubroleAttr = 'AXSubrole';
  static const _axRoleAttr = 'AXRole';
  static const _axSecureTextFieldSubrole = 'AXSecureTextField';

  @override
  Future<SecureFieldCheck> checkFocusedField() async {
    if (!Platform.isMacOS) {
      return const SecureFieldCheck(
        status: SecureFieldStatus.unavailable,
        reason: 'macOS secure field inspection requires macOS.',
      );
    }

    final ffi = MacosInputBindings.instance;
    if (!ffi.isAccessibilityTrusted()) {
      return const SecureFieldCheck(
        status: SecureFieldStatus.unavailable,
        reason: 'macOS Accessibility permission is not granted.',
      );
    }

    final systemWide = ffi.createSystemWideAxElement();
    if (systemWide == nullptr) {
      return const SecureFieldCheck(
        status: SecureFieldStatus.unavailable,
        reason: 'Could not create system-wide AXUIElement.',
      );
    }

    try {
      final focused = ffi.copyAxAttribute(systemWide, _axFocusedElementAttr);
      if (focused == nullptr) {
        return const SecureFieldCheck(
          status: SecureFieldStatus.unavailable,
          reason: 'No focused AXUIElement available.',
        );
      }
      try {
        final subroleRef = ffi.copyAxAttribute(focused, _axSubroleAttr);
        String? subrole;
        if (subroleRef != nullptr) {
          try {
            subrole = ffi.dartStringFromCfString(subroleRef);
          } finally {
            ffi.cfRelease(subroleRef);
          }
        }

        final roleRef = ffi.copyAxAttribute(focused, _axRoleAttr);
        String? role;
        if (roleRef != nullptr) {
          try {
            role = ffi.dartStringFromCfString(roleRef);
          } finally {
            ffi.cfRelease(roleRef);
          }
        }

        if (subrole == _axSecureTextFieldSubrole) {
          return SecureFieldCheck(
            status: SecureFieldStatus.secure,
            controlType: subrole ?? role,
          );
        }

        return SecureFieldCheck(
          status: SecureFieldStatus.standard,
          controlType: subrole ?? role,
        );
      } finally {
        ffi.cfRelease(focused);
      }
    } finally {
      ffi.cfRelease(systemWide);
    }
  }
}
