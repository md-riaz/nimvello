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
  }) : _delay = delay ?? Future<void>.delayed,
       _queue = _InjectionQueue();

  /// Inert instance with no ports attached; all queries safely return
  /// unavailable / failed outcomes.
  const TextInjector.inert()
    : _foreground = null,
      _clipboard = null,
      _textInjection = null,
      _secureField = null,
      _delay = _noDelay,
      _queue = null;

  static Future<void> _noDelay(Duration _) async {}

  final ForegroundAppPort? _foreground;
  final ClipboardPastePort? _clipboard;
  final TextInjectionPort? _textInjection;
  final SecureFieldGuardPort? _secureField;
  final Future<void> Function(Duration duration) _delay;
  final _InjectionQueue? _queue;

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
    bool blockUnverifiedField = false,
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
          blockUnverifiedField: blockUnverifiedField,
        );
      case TextInjectionMode.unicodeTyping:
        return typeText(
          text,
          blockSecureField: blockSecureField,
          blockIfAppForeground: blockIfAppForeground,
          waitForModifiers: waitForModifiers,
          modifierTimeout: modifierTimeout,
          blockUnverifiedField: blockUnverifiedField,
        );
    }
  }

  /// Snapshots the clipboard, writes [text], dispatches the platform paste
  /// shortcut (`Ctrl+V` / `Cmd+V`), waits [clipboardRestoreDelay], and
  /// restores the prior clipboard snapshot safely.
  ///
  /// Calls on one [TextInjector] run one at a time, so that a second paste
  /// cannot snapshot the first one's temporary text as the user's clipboard.
  ///
  /// With [blockSecureField], the focused field is checked after modifier keys
  /// are released and again right before the shortcut. A check that returns
  /// [SecureFieldStatus.unavailable] allows the injection unless
  /// [blockUnverifiedField] is `true`.
  Future<TextInjectionResult> pastePreservingClipboard(
    String text, {
    bool blockSecureField = true,
    bool blockIfAppForeground = false,
    bool waitForModifiers = true,
    Duration modifierTimeout = const Duration(seconds: 2),
    Duration clipboardRestoreDelay = const Duration(milliseconds: 150),
    bool restoreClipboardOnlyIfUnchanged = true,
    bool blockUnverifiedField = false,
  }) => _serialized(() async {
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
      blockUnverifiedField: blockUnverifiedField,
    );
    if (preflight.blocked != null) return preflight.blocked!;

    final ClipboardSnapshot snapshot;
    try {
      snapshot = await clipboard.snapshot();
    } on Object catch (error) {
      // Writing now would lose whatever the clipboard holds.
      return TextInjectionResult(
        outcome: TextInjectionOutcome.failed,
        secureFieldCheck: preflight.secureCheck,
        foregroundTarget: preflight.foregroundTarget,
        error: '$error',
      );
    }
    var secureCheck = preflight.secureCheck;
    TextInjectionResult? blocked;
    int? writtenSequence;
    var pasted = false;
    Object? failure;
    var restored = false;

    try {
      writtenSequence = await clipboard.writeText(text);
      // The snapshot and write take time, and focus can move meanwhile.
      if (blockSecureField) {
        secureCheck = await _checkSecureField(blockUnverifiedField);
        blocked = _blockedBySecureField(
          secureCheck,
          blockUnverifiedField,
          preflight.foregroundTarget,
        );
      }
      if (blocked == null) {
        pasted = await textInjection.sendPasteShortcut();
        if (pasted && clipboardRestoreDelay > Duration.zero) {
          await _delay(clipboardRestoreDelay);
        }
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

    if (blocked != null) {
      return TextInjectionResult(
        outcome: blocked.outcome,
        clipboardRestored: restored,
        secureFieldCheck: blocked.secureFieldCheck,
        foregroundTarget: blocked.foregroundTarget,
        error: blocked.error,
      );
    }

    if (failure != null || !pasted) {
      return TextInjectionResult(
        outcome: TextInjectionOutcome.failed,
        clipboardRestored: restored,
        secureFieldCheck: secureCheck,
        foregroundTarget: preflight.foregroundTarget,
        error: failure?.toString() ?? 'Paste shortcut dispatch failed.',
      );
    }

    return TextInjectionResult(
      outcome: TextInjectionOutcome.injected,
      clipboardRestored: restored,
      secureFieldCheck: secureCheck,
      foregroundTarget: preflight.foregroundTarget,
    );
  });

  /// Types Unicode [text] directly via synthetic keyboard input after running
  /// foreground, secure-field, and modifier-release guards.
  Future<TextInjectionResult> typeText(
    String text, {
    bool blockSecureField = true,
    bool blockIfAppForeground = false,
    bool waitForModifiers = true,
    Duration modifierTimeout = const Duration(seconds: 2),
    bool blockUnverifiedField = false,
  }) => _serialized(() async {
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
      blockUnverifiedField: blockUnverifiedField,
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
  });

  Future<TextInjectionResult> _serialized(
    Future<TextInjectionResult> Function() operation,
  ) => _queue?.run(operation) ?? operation();

  Future<SecureFieldCheck?> _checkSecureField(bool required) async {
    if (_secureField == null && !required) return null;
    return checkFocusedField();
  }

  TextInjectionResult? _blockedBySecureField(
    SecureFieldCheck? check,
    bool blockUnverifiedField,
    ForegroundTarget? target,
  ) {
    if (check == null) return null;
    final unverified = blockUnverifiedField && !check.isAvailable;
    if (!check.isSecure && !unverified) return null;
    return TextInjectionResult(
      outcome: TextInjectionOutcome.blockedSecureField,
      secureFieldCheck: check,
      foregroundTarget: target,
      error: check.isSecure
          ? 'Focused input is a password or secure field.'
          : 'Could not verify that the focused input is not a password field.',
    );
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
    required bool blockUnverifiedField,
  }) async {
    ForegroundTarget? target;
    // First, so that the checks below see the focus as it is after the wait.
    if (waitForModifiers) {
      final released = await textInjection.waitForModifiersRelease(
        timeout: modifierTimeout,
      );
      if (!released) {
        return (
          blocked: const TextInjectionResult(
            outcome: TextInjectionOutcome.modifiersStillHeld,
            error: 'Modifier keys remained held past timeout.',
          ),
          secureCheck: null,
          foregroundTarget: null,
        );
      }
    }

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
    if (blockSecureField) {
      secureCheck = await _checkSecureField(blockUnverifiedField);
      final blocked = _blockedBySecureField(
        secureCheck,
        blockUnverifiedField,
        target,
      );
      if (blocked != null) {
        return (
          blocked: blocked,
          secureCheck: secureCheck,
          foregroundTarget: target,
        );
      }
    }

    return (blocked: null, secureCheck: secureCheck, foregroundTarget: target);
  }
}

/// Runs injections one at a time.
final class _InjectionQueue {
  Future<void> _tail = Future<void>.value();

  Future<T> run<T>(Future<T> Function() operation) {
    final result = _tail.then((_) => operation());
    _tail = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }
}
