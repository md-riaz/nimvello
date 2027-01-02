import 'package:flutter/foundation.dart';

import '../ports.dart';
import '../service.dart';
import 'async.dart';
import 'contracts.dart';
import 'startup_report.dart';

/// Owns the title bar: its style, its caption colors, and which implementation
/// draws them.
final class TitleBarController {
  TitleBarController({
    required this._config,
    required this._window,
    required this._updates,
    required this._disposal,
    required this._startup,
    required this._capabilities,
  });

  final DesktopConfig _config;
  final WindowPort _window;

  /// Shared with the window, which rewrites the same reported problems.
  final SerialQueue _updates;
  final DisposalState _disposal;
  final StartupReadiness _startup;
  final CapabilityReporter _capabilities;

  late TitleBarStyle _style = _config.titleBarStyle;
  TitleBarTheme? _theme;
  TitleBarCaptionMode _captionMode = TitleBarCaptionMode.system;
  final ValueNotifier<int> _notifier = ValueNotifier<int>(0);

  TitleBarTheme? get theme => _theme;

  TitleBarCaptionMode get captionMode => _captionMode;

  Listenable get listenable => _notifier;

  /// Applies the configured style and button visibility to the window.
  Future<void> applyStartupStyle(StartupReport report) async {
    if (_config.titleBarStyle != TitleBarStyle.normal) {
      await report.attempt('titleBarStyle', () async {
        await _window.setTitleBarStyle(_config.titleBarStyle);
        return true;
      });
    }
    if (_config.titleBarStyle != TitleBarStyle.normal ||
        !_config.windowButtonVisibility) {
      await report.attempt('windowButtonVisibility', () async {
        await _window.setWindowButtonVisibility(_config.windowButtonVisibility);
        return true;
      });
    }
  }

  /// Applies the configured theme, which is reported even without a window.
  Future<void> applyStartupTheme(
    StartupReport report, {
    required bool windowAttached,
  }) async {
    final theme = _config.titleBarTheme;
    if (theme == null) return;
    await _resolveTheme(
      theme,
      windowAttached: windowAttached,
      problems: report.problems,
    );
  }

  void notifyListeners() {
    if (_disposal.isDisposed) return;
    _notifier.value++;
  }

  void dispose() => _notifier.dispose();

  Future<void> setStyle(TitleBarStyle style) => _updates.add(() async {
    await _startup.windowReady();
    if (_disposal.isDisposed) return;
    try {
      await _window.setTitleBarStyle(style);
    } catch (_) {
      if (_captionMode == TitleBarCaptionMode.flutterFallback) {
        try {
          await _window.setTitleBarStyle(TitleBarStyle.hidden);
        } catch (_) {}
      }
      rethrow;
    }
    _style = style;
    if (_captionMode == TitleBarCaptionMode.flutterFallback &&
        style != TitleBarStyle.hidden) {
      _captionMode = TitleBarCaptionMode.system;
      _publish(Map.of(_capabilities.capabilities.problems));
    }
  });

  Future<void> setTheme(TitleBarTheme? theme) =>
      _updates.add(() => _applyTheme(theme));

  Future<void> _applyTheme(TitleBarTheme? theme) async {
    await _startup.windowReady();
    if (_disposal.isDisposed) return;
    final current = _capabilities.capabilities;
    final problems = Map.of(current.problems);
    await _resolveTheme(
      theme,
      windowAttached: current.window,
      problems: problems,
    );
    _publish(problems);
  }

  void _publish(Map<String, String> problems) {
    _capabilities.refresh(problems: problems);
    notifyListeners();
  }

  Future<void> _resolveTheme(
    TitleBarTheme? theme, {
    required bool windowAttached,
    required Map<String, String> problems,
  }) async {
    if (!windowAttached) {
      problems['titleBarTheme'] = 'No desktop window is attached.';
      _captionMode = TitleBarCaptionMode.system;
      return;
    }

    if (theme == null) {
      if (_captionMode == TitleBarCaptionMode.flutterFallback) {
        try {
          if (_style != TitleBarStyle.hidden) {
            await _window.setTitleBarStyle(_style);
          }
          _theme = null;
          _captionMode = TitleBarCaptionMode.system;
          problems.remove('titleBarTheme');
        } on Object catch (error) {
          problems['titleBarTheme'] = '$error';
        }
        return;
      }
      try {
        await _window.setTitleBarTheme(null);
        _theme = null;
        _captionMode = TitleBarCaptionMode.system;
        problems.remove('titleBarTheme');
      } on Object catch (error) {
        problems['titleBarTheme'] = '$error';
      }
      return;
    }

    try {
      await _window.setTitleBarTheme(theme);
      if (_captionMode == TitleBarCaptionMode.flutterFallback &&
          _style != TitleBarStyle.hidden) {
        await _window.setTitleBarStyle(_style);
      }
      _theme = theme;
      _captionMode = TitleBarCaptionMode.native;
      problems.remove('titleBarTheme');
    } on Object catch (error) {
      if (!_config.titleBarFallback) {
        problems['titleBarTheme'] = '$error';
        _captionMode = TitleBarCaptionMode.system;
        return;
      }
      try {
        if (_captionMode != TitleBarCaptionMode.flutterFallback &&
            _style != TitleBarStyle.hidden) {
          await _window.setTitleBarStyle(TitleBarStyle.hidden);
        }
        _theme = theme;
        _captionMode = TitleBarCaptionMode.flutterFallback;
        problems.remove('titleBarTheme');
      } on Object catch (fallbackError) {
        problems['titleBarTheme'] = '$fallbackError';
        _captionMode = TitleBarCaptionMode.system;
      }
    }
  }
}
