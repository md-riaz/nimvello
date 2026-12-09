import 'clipboard_paste.dart';
import 'foreground_window.dart';
import 'secure_field_guard.dart';

/// Synthetic keyboard input and modifier-key release primitives.
abstract interface class TextInjectionPort {
  /// Waits until held modifier keys (Shift, Ctrl, Alt/Option, Win/Command) are
  /// released, returning `false` if [timeout] expires while still held.
  Future<bool> waitForModifiersRelease({
    Duration timeout = const Duration(seconds: 2),
    Duration pollInterval = const Duration(milliseconds: 15),
  });

  /// Dispatches the platform paste shortcut (`Ctrl+V` on Windows, `Cmd+V` on
  /// macOS).
  Future<bool> sendPasteShortcut();

  /// Types Unicode [text] directly into the currently focused input.
  Future<bool> typeText(String text);
}

/// How [TextInjector.injectText] delivers text to the focused foreground input.
enum TextInjectionMode {
  /// Snapshots the clipboard, writes text, dispatches the platform paste
  /// shortcut (`Ctrl+V` / `Cmd+V`), waits briefly, and restores the snapshot.
  clipboardPaste,

  /// Sends synthetic Unicode keyboard events directly without touching the
  /// clipboard.
  unicodeTyping,
}

/// Terminal outcome of a text injection or paste attempt.
enum TextInjectionOutcome {
  /// Text was pasted or typed into the foreground target.
  injected,

  /// Aborted because the focused control is a password / secure field.
  blockedSecureField,

  /// Aborted because the current app itself owns the foreground window.
  blockedForegroundApp,

  /// Aborted because held modifier keys did not release before timeout.
  modifiersStillHeld,

  /// Underlying clipboard or input port failed or is unavailable.
  failed,
}

/// Result returned by [TextInjector] operations.
final class TextInjectionResult {
  const TextInjectionResult({
    required this.outcome,
    this.clipboardRestored = false,
    this.secureFieldCheck,
    this.foregroundTarget,
    this.error,
  });

  /// Final outcome of the operation.
  final TextInjectionOutcome outcome;

  /// Whether the prior clipboard contents were successfully restored (for
  /// clipboard-preserving paste).
  final bool clipboardRestored;

  /// Focused-field check performed before injecting, when enabled.
  final SecureFieldCheck? secureFieldCheck;

  /// Foreground target captured during preflight, when available.
  final ForegroundTarget? foregroundTarget;

  /// Diagnostic error or failure detail, if any.
  final String? error;

  /// Whether the text was delivered.
  bool get succeeded => outcome == TextInjectionOutcome.injected;

  /// Whether delivery was intentionally prevented by a safety guard.
  bool get blocked =>
      outcome == TextInjectionOutcome.blockedSecureField ||
      outcome == TextInjectionOutcome.blockedForegroundApp;

  @override
  String toString() =>
      'TextInjectionResult(outcome: ${outcome.name}, '
      'clipboardRestored: $clipboardRestored, error: $error)';
}

/// Pure-Dart policy layer coordinating foreground app inspection, secure-field
/// guarding, modifier-key release waiting, clipboard-preserving paste, and
/// direct Unicode text injection over platform ports.
class TextInjector {
  TextInjector({
    this._foreground,
    this._clipboard,
    this._textInjection,
    this._secureField,
    Future<void> Function(Duration duration)? delay,
  }) : _delay = delay ?? Future<void>.delayed;

  /// Inert instance with no ports attached; all queries safely return
  /// unavailable / failed outcomes.
  const TextInjector.inert()
    : _foreground = null,
      _clipboard = null,
      _textInjection = null,
      _secureField = null,
      _delay = _noDelay;

  static Future<void> _noDelay(Duration _) async {}

  final ForegroundAppPort? _foreground;
  final ClipboardPastePort? _clipboard;
  final TextInjectionPort? _textInjection;
  final SecureFieldGuardPort? _secureField;
  final Future<void> Function(Duration duration) _delay;

  /// Returns `true` if this application owns the foreground window / active
  /// application. Returns `false` when unavailable.
  Future<bool> isAppForeground() async {
    final port = _foreground;
    if (port == null) return false;
    return port.isAppForeground();
  }

  /// Captures metadata about the active foreground window / application, or
  /// `null` when unavailable.
  Future<ForegroundTarget?> captureTarget() async {
    final port = _foreground;
    if (port == null) return null;
    return port.captureTarget();
  }

  /// Inspects the currently focused input in the foreground application.
  Future<SecureFieldCheck> checkFocusedField() async {
    final port = _secureField;
    if (port == null) {
      return const SecureFieldCheck(
        status: SecureFieldStatus.unavailable,
        reason: 'Secure field port is unavailable.',
      );
    }
    return port.checkFocusedField();
  }

  /// Convenience wrapper returning `true` when [checkFocusedField] confirms a
  /// password or secure input field is focused.
  Future<bool> isSecureFieldFocused() async =>
      (await checkFocusedField()).isSecure;

  /// Injects [text] using [mode] (defaulting to clipboard-preserving paste).
  Future<TextInjectionResult> injectText(
    String text, {
    TextInjectionMode mode = TextInjectionMode.clipboardPaste,
    bool blockSecureField = true,
    bool blockIfAppForeground = false,
    bool waitForModifiers = true,
    Duration modifierTimeout = const Duration(seconds: 2),
    Duration clipboardRestoreDelay = const Duration(milliseconds: 150),
    bool restoreClipboardOnlyIfUnchanged = true,
  }) {
    switch (mode) {
      case TextInjectionMode.clipboardPaste:
        return pastePreservingClipboard(
          text,
          blockSecureField: blockSecureField,
          blockIfAppForeground: blockIfAppForeground,
          waitForModifiers: waitForModifiers,
          modifierTimeout: modifierTimeout,
          clipboardRestoreDelay: clipboardRestoreDelay,
          restoreClipboardOnlyIfUnchanged: restoreClipboardOnlyIfUnchanged,
        );
      case TextInjectionMode.unicodeTyping:
        return typeText(
          text,
          blockSecureField: blockSecureField,
          blockIfAppForeground: blockIfAppForeground,
          waitForModifiers: waitForModifiers,
          modifierTimeout: modifierTimeout,
        );
    }
  }

  /// Snapshots the clipboard, writes [text], dispatches the platform paste
  /// shortcut (`Ctrl+V` / `Cmd+V`), waits [clipboardRestoreDelay], and
  /// restores the prior clipboard snapshot safely.
  Future<TextInjectionResult> pastePreservingClipboard(
    String text, {
    bool blockSecureField = true,
    bool blockIfAppForeground = false,
    bool waitForModifiers = true,
    Duration modifierTimeout = const Duration(seconds: 2),
    Duration clipboardRestoreDelay = const Duration(milliseconds: 150),
    bool restoreClipboardOnlyIfUnchanged = true,
  }) async {
    final clipboard = _clipboard;
    final textInjection = _textInjection;
    if (clipboard == null || textInjection == null) {
      return const TextInjectionResult(
        outcome: TextInjectionOutcome.failed,
        error: 'Clipboard or text injection port is unavailable.',
      );
    }

    final preflight = await _runPreflight(
      textInjection: textInjection,
      blockSecureField: blockSecureField,
      blockIfAppForeground: blockIfAppForeground,
      waitForModifiers: waitForModifiers,
      modifierTimeout: modifierTimeout,
    );
    if (preflight.blocked != null) return preflight.blocked!;

    final snapshot = await clipboard.snapshot();
    int? writtenSequence;
    var pasted = false;
    Object? failure;
    var restored = false;

    try {
      writtenSequence = await clipboard.writeText(text);
      pasted = await textInjection.sendPasteShortcut();
      if (pasted && clipboardRestoreDelay > Duration.zero) {
        await _delay(clipboardRestoreDelay);
      }
    } on Object catch (error) {
      failure = error;
    } finally {
      try {
        restored = await clipboard.restore(
          snapshot,
          expectedSequenceNumber: restoreClipboardOnlyIfUnchanged
              ? writtenSequence
              : null,
        );
      } on Object catch (restoreError) {
        failure ??= restoreError;
      }
    }

    if (failure != null || !pasted) {
      return TextInjectionResult(
        outcome: TextInjectionOutcome.failed,
        clipboardRestored: restored,
        secureFieldCheck: preflight.secureCheck,
        foregroundTarget: preflight.foregroundTarget,
        error: failure?.toString() ?? 'Paste shortcut dispatch failed.',
      );
    }

    return TextInjectionResult(
      outcome: TextInjectionOutcome.injected,
      clipboardRestored: restored,
      secureFieldCheck: preflight.secureCheck,
      foregroundTarget: preflight.foregroundTarget,
    );
  }

  /// Types Unicode [text] directly via synthetic keyboard input after running
  /// foreground, secure-field, and modifier-release guards.
  Future<TextInjectionResult> typeText(
    String text, {
    bool blockSecureField = true,
    bool blockIfAppForeground = false,
    bool waitForModifiers = true,
    Duration modifierTimeout = const Duration(seconds: 2),
  }) async {
    final textInjection = _textInjection;
    if (textInjection == null) {
      return const TextInjectionResult(
        outcome: TextInjectionOutcome.failed,
        error: 'Text injection port is unavailable.',
      );
    }

    final preflight = await _runPreflight(
      textInjection: textInjection,
      blockSecureField: blockSecureField,
      blockIfAppForeground: blockIfAppForeground,
      waitForModifiers: waitForModifiers,
      modifierTimeout: modifierTimeout,
    );
    if (preflight.blocked != null) return preflight.blocked!;

    try {
      final typed = await textInjection.typeText(text);
      if (!typed) {
        return TextInjectionResult(
          outcome: TextInjectionOutcome.failed,
          secureFieldCheck: preflight.secureCheck,
          foregroundTarget: preflight.foregroundTarget,
          error: 'Synthetic Unicode text injection failed.',
        );
      }
      return TextInjectionResult(
        outcome: TextInjectionOutcome.injected,
        secureFieldCheck: preflight.secureCheck,
        foregroundTarget: preflight.foregroundTarget,
      );
    } on Object catch (error) {
      return TextInjectionResult(
        outcome: TextInjectionOutcome.failed,
        secureFieldCheck: preflight.secureCheck,
        foregroundTarget: preflight.foregroundTarget,
        error: '$error',
      );
    }
  }

  Future<
    ({
      TextInjectionResult? blocked,
      SecureFieldCheck? secureCheck,
      ForegroundTarget? foregroundTarget,
    })
  >
  _runPreflight({
    required TextInjectionPort textInjection,
    required bool blockSecureField,
    required bool blockIfAppForeground,
    required bool waitForModifiers,
    required Duration modifierTimeout,
  }) async {
    ForegroundTarget? target;
    if (blockIfAppForeground && _foreground != null) {
      final isForeground = await _foreground.isAppForeground();
      if (isForeground) {
        target = await _foreground.captureTarget();
        return (
          blocked: TextInjectionResult(
            outcome: TextInjectionOutcome.blockedForegroundApp,
            foregroundTarget: target,
            error: 'Current application owns the foreground window.',
          ),
          secureCheck: null,
          foregroundTarget: target,
        );
      }
    }

    SecureFieldCheck? secureCheck;
    if (blockSecureField && _secureField != null) {
      secureCheck = await _secureField.checkFocusedField();
      if (secureCheck.isSecure) {
        return (
          blocked: TextInjectionResult(
            outcome: TextInjectionOutcome.blockedSecureField,
            secureFieldCheck: secureCheck,
            foregroundTarget: target,
            error: 'Focused input is a password or secure field.',
          ),
          secureCheck: secureCheck,
          foregroundTarget: target,
        );
      }
    }

    if (waitForModifiers) {
      final released = await textInjection.waitForModifiersRelease(
        timeout: modifierTimeout,
      );
      if (!released) {
        return (
          blocked: TextInjectionResult(
            outcome: TextInjectionOutcome.modifiersStillHeld,
            secureFieldCheck: secureCheck,
            foregroundTarget: target,
            error: 'Modifier keys remained held past timeout.',
          ),
          secureCheck: secureCheck,
          foregroundTarget: target,
        );
      }
    }

    return (
      blocked: null,
      secureCheck: secureCheck,
      foregroundTarget: target,
    );
  }
}
