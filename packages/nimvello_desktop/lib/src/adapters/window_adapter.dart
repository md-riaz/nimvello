import 'dart:async';
import 'dart:ffi' hide Size;
import 'dart:io';
import 'dart:ui';

import 'package:ffi/ffi.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:nativeapi/nativeapi.dart' as nativeapi;
import 'package:win32/win32.dart' as win32;

import '../ports.dart';
import '../service.dart';
import '../startup.dart';

/// [WindowPort] over nativeapi [nativeapi.Window].
///
/// window_manager 0.6 re-exports [nativeapi.WindowManager] — we go through
/// nativeapi directly so the adapter has no dependency on the legacy surface.
class WindowManagerAdapter
    implements WindowPort, DisplayPort, ForcedClosePort, AlwaysOnTopPort {
  WindowManagerAdapter({
    @visibleForTesting nativeapi.Window? Function()? getCurrentWindow,
    @visibleForTesting int attachMaxAttempts = 10,
    @visibleForTesting
    Duration attachRetryDelay = const Duration(milliseconds: 50),
    @visibleForTesting this._isMacOS,
    @visibleForTesting this._isWindows = _defaultIsWindows,
    @visibleForTesting this._setMacosDockIconVisible,
    @visibleForTesting this._isLinux = _defaultIsLinux,
    @visibleForTesting Map<String, String>? environment,
    @visibleForTesting this._setGtkKeepAbove = _defaultSetGtkKeepAbove,
  }) : assert(attachMaxAttempts >= 1),
       assert(!attachRetryDelay.isNegative),
       _getCurrentWindow = getCurrentWindow ?? _findMainWindow,
       _attachMaxAttempts = attachMaxAttempts,
       _attachRetryDelay = attachRetryDelay,
       _environment = environment ?? Platform.environment;

  static const _channel = MethodChannel(DesktopStartup.channelName);
  static const _closes = MethodChannel('${DesktopStartup.channelName}/close');

  final FutureOr<nativeapi.Window?> Function() _getCurrentWindow;
  final int _attachMaxAttempts;
  final Duration _attachRetryDelay;

  final bool Function()? _isMacOS;
  final bool Function() _isWindows;
  final bool Function(bool visible)? _setMacosDockIconVisible;
  final bool Function() _isLinux;
  final Map<String, String> _environment;
  final void Function(nativeapi.Window window, bool above) _setGtkKeepAbove;

  /// An X11 window manager applies the state after the call returns.
  static const _readBackAttempts = 10;
  static const _readBackDelay = Duration(milliseconds: 20);
  bool _pinned = false;

  /// Whether this adapter has set the state on the GtkWindow.
  bool _setOnGtk = false;
  nativeapi.Window? _window;
  bool Function()? _onCloseRequested;
  @override
  void Function()? onForcedClose;
  @override
  void Function()? onAlwaysOnTopLost;
  nativeapi.ListenerId? _listenerId;
  TitleBarTheme? _titleBarTheme;
  bool _skippedTaskbar = false;
  int _attachGeneration = 0;

  static bool _defaultIsWindows() => Platform.isWindows;

  static bool _defaultIsLinux() => Platform.isLinux;

  /// nativeapi sets the state on the GDK window, which GTK clears again each
  /// time it maps the window, the first time included. GTK keeps a state set on
  /// the GtkWindow and applies it on every map.
  static void _defaultSetGtkKeepAbove(nativeapi.Window window, bool above) {
    final handle = window.nativeObject;
    if (handle == nullptr) return;
    DynamicLibrary.process().lookupFunction<
      Void Function(Pointer<Void>, Int32),
      void Function(Pointer<Void>, int)
    >('gtk_window_set_keep_above')(handle, above ? 1 : 0);
  }

  /// On Windows, `getCurrent` answers with the foreground window of the
  /// process, which is the native startup window until the first frame. So this
  /// asks the plugin for the window that holds the Flutter view.
  static Future<nativeapi.Window?> _findMainWindow() async {
    if (Platform.isWindows) {
      try {
        final address = await _channel.invokeMethod<int>('mainWindow');
        if (address != null && address != 0) {
          return nativeapi.Window.createWithNativeWindow(
            Pointer.fromAddress(address),
          );
        }
      } on MissingPluginException {
        // No native plugin, as in a test.
      }
    }
    return nativeapi.WindowManager.instance.getCurrent();
  }

  @override
  Future<bool> attach({required bool Function() onCloseRequested}) async {
    _onCloseRequested = onCloseRequested;
    if (_window != null) return true;

    final generation = ++_attachGeneration;
    nativeapi.Window? resolved;
    for (var attempt = 0; attempt < _attachMaxAttempts; attempt++) {
      if (generation != _attachGeneration) return false;
      resolved = await _getCurrentWindow();
      if (resolved != null) break;
      if (attempt + 1 < _attachMaxAttempts &&
          _attachRetryDelay > Duration.zero) {
        await Future<void>.delayed(_attachRetryDelay);
      }
    }
    if (resolved == null || generation != _attachGeneration) {
      _onCloseRequested = null;
      return false;
    }

    _window = resolved;
    _listenerId = resolved.addListener((event) {
      if (event is nativeapi.WindowPropertyChangedEvent) {
        if (event.property == nativeapi.WindowProperty.alwaysOnTop) {
          unawaited(_onAlwaysOnTopChanged());
        }
      } else if (event is nativeapi.WindowCloseRequestedEvent) {
        // Windows also reports a session end as a close that cannot be
        // refused, even while another app can still cancel the shutdown. The
        // app must neither quit nor hide then. A forced close arrives through
        // [onForcedClose] instead, because this event is delivered too late.
        if (_isWindows() && !event.request.isCancelable) return;
        final mayClose = _onCloseRequested?.call() ?? true;
        if (!mayClose) event.request.cancel();
      }
    });
    if (_isWindows() && onForcedClose != null) {
      _closes.setMethodCallHandler((call) async {
        if (call.method == 'closeRequested') onForcedClose?.call();
      });
      await _holdClose(true);
    }
    return true;
  }

  /// Somebody else changed the state of a pinned window.
  ///
  /// On Windows that is code which brings the window to the front, such as
  /// `windows_single_instance` and some runners, so the window is pinned again.
  /// On Linux it is the user, in the window manager's menu, so the pin is given
  /// up and reported to [onAlwaysOnTopLost].
  Future<void> _onAlwaysOnTopChanged() async {
    final w = _window;
    if (w == null || !_pinned) return;
    if (_isWindows()) {
      if (!w.isAlwaysOnTop) w.isAlwaysOnTop = true;
      return;
    }
    if (!_isLinux()) return;
    // The window manager also drops the state of a hidden window, and answers
    // late after it is shown again. Only a state that stays off counts.
    for (var attempt = 0; attempt < _readBackAttempts; attempt++) {
      if (!identical(w, _window) || !_pinned) return;
      if (!w.isVisible || w.isAlwaysOnTop) return;
      await Future<void>.delayed(_readBackDelay);
    }
    if (!identical(w, _window) || !_pinned) return;
    if (!w.isVisible || w.isAlwaysOnTop) return;
    _pinned = false;
    // Or GTK pins the window again the next time it maps it.
    _apply(w, false);
    onAlwaysOnTopLost?.call();
  }

  void _apply(nativeapi.Window w, bool value) {
    if (_isLinux()) {
      _setGtkKeepAbove(w, value);
      _setOnGtk = true;
    }
    w.isAlwaysOnTop = value;
  }

  /// GTK takes the state of a window it unmaps from GDK, which does not forget
  /// an earlier pin when a shown window is unpinned. Only a call on the hidden
  /// window corrects both.
  void _keepGtkState(nativeapi.Window w) {
    if (_setOnGtk && !w.isVisible) _setGtkKeepAbove(w, _pinned);
  }

  // Wayland has no way for a window to ask to be above the others.
  @override
  bool get supportsAlwaysOnTop =>
      !_isLinux() ||
      (_environment['WAYLAND_DISPLAY'] ?? '').isEmpty ||
      (_environment['GDK_BACKEND'] ?? '').startsWith('x11');

  @override
  Future<void> setAlwaysOnTop(bool value) async {
    final w = _window;
    if (w == null || !supportsAlwaysOnTop) {
      throw UnsupportedError('Always on top is not available.');
    }
    final previous = w.isAlwaysOnTop;
    final wasPinned = _pinned;
    _pinned = value;
    _apply(w, value);
    // A hidden GTK window takes the state when it is mapped, so there is
    // nothing to read back yet, as before the first frame.
    if (_isLinux() && !w.isVisible) return;
    for (var attempt = 1; w.isAlwaysOnTop != value; attempt++) {
      if (attempt == _readBackAttempts) {
        _pinned = wasPinned;
        _apply(w, previous);
        throw UnsupportedError('The platform ignored always on top.');
      }
      await Future<void>.delayed(_readBackDelay);
      if (!identical(w, _window)) return;
    }
  }

  /// While held, the native plugin reports a `WM_CLOSE` instead of letting it
  /// destroy the window.
  Future<void> _holdClose(bool hold) async {
    try {
      await _channel.invokeMethod<void>('holdClose', hold);
    } on MissingPluginException {
      // No native plugin, as in a test.
    }
  }

  @override
  Future<void> show({required bool focus}) async {
    final w = _window;
    if (w == null) return;
    if (w.isMinimized) {
      w.restore();
    }
    if (_skippedTaskbar || !w.isVisibleInTaskbar) {
      w.isVisibleInTaskbar = true;
      _skippedTaskbar = false;
    }
    _keepGtkState(w);
    if (focus) {
      w.show();
      w.focus();
    } else {
      w.showInactive();
    }
    // A platform can lose the state while the window is hidden.
    if (_pinned) _apply(w, true);
  }

  @override
  Future<void> hide({bool skipTaskbar = false}) async {
    final w = _window;
    if (w == null) return;
    if (skipTaskbar) {
      w.isVisibleInTaskbar = false;
      _skippedTaskbar = true;
    }
    w.hide();
    _keepGtkState(w);
  }

  @override
  Future<void> setMinimumSize(Size size) async {
    _window?.minimumSize = nativeapi.Size(
      width: size.width,
      height: size.height,
    );
  }

  @override
  Future<void> setSize(Size size) async {
    _window?.setSize(
      nativeapi.Size(width: size.width, height: size.height),
      false,
    );
  }

  @override
  Future<void> setTitleBarStyle(TitleBarStyle style) async {
    final window = _window;
    if (window == null) return;
    if (style != TitleBarStyle.customTitleBar) {
      window.setContentUnderTitleBar(false);
    }
    final previousStyle = window.titleBarStyle;
    window.titleBarStyle = style == TitleBarStyle.hidden
        ? nativeapi.TitleBarStyle.hidden
        : nativeapi.TitleBarStyle.normal;
    if (style == TitleBarStyle.customTitleBar &&
        !window.setContentUnderTitleBar(true)) {
      window.titleBarStyle = previousStyle;
      throw UnsupportedError('Custom title bar is not available');
    }
  }

  @override
  Future<void> setTitleBarTheme(TitleBarTheme? theme) async {
    if (!Platform.isWindows) {
      throw UnsupportedError('Native caption colors require Windows 11.');
    }
    final handle = _window?.nativeObject;
    if (handle == null || handle == nullptr) {
      throw UnsupportedError('No native Windows window is attached.');
    }
    final window = win32.HWND(handle);
    final previous = _titleBarTheme;
    final attributes = [
      (win32.DWMWA_CAPTION_COLOR, theme?.background, previous?.background),
      (win32.DWMWA_TEXT_COLOR, theme?.foreground, previous?.foreground),
      (win32.DWMWA_BORDER_COLOR, theme?.border, previous?.border),
    ];
    using((arena) {
      final value = arena<Uint32>();
      void setColor(win32.DWMWINDOWATTRIBUTE attribute, Color? color) {
        if (color == null) {
          value.value = 0xFFFFFFFF; // DWMWA_COLOR_DEFAULT
        } else {
          final argb = color.withValues(colorSpace: ColorSpace.sRGB).toARGB32();
          value.value = win32.RGB(
            (argb >> 16) & 0xFF,
            (argb >> 8) & 0xFF,
            argb & 0xFF,
          );
        }
        win32.DwmSetWindowAttribute(window, attribute, value, sizeOf<Uint32>());
      }

      var applied = 0;
      try {
        for (final (attribute, color, _) in attributes) {
          setColor(attribute, color);
          applied++;
        }
      } on win32.WindowsException catch (error) {
        for (final (attribute, _, original) in attributes.take(applied)) {
          try {
            setColor(attribute, original);
          } on win32.WindowsException {
            // Preserve the original DWM failure if the window disappeared.
          }
        }
        throw UnsupportedError(
          'Windows could not apply caption colors: $error',
        );
      }
    });
    _titleBarTheme = theme;
  }

  @override
  Future<void> setWindowButtonVisibility(bool visible) async {
    _window?.isWindowControlButtonsVisible = visible;
  }

  @override
  Future<void> setDockIconVisible(bool visible) async {
    final isMacOS = _isMacOS?.call() ?? Platform.isMacOS;
    if (!isMacOS) return;
    final apply =
        _setMacosDockIconVisible ??
        nativeapi.Application.instance.setDockIconVisible;
    if (!apply(visible)) {
      throw UnsupportedError('Dock icon visibility could not be updated.');
    }
  }

  @override
  Future<void> close() async {
    // The close below ends in a WM_CLOSE, which must get through.
    if (_isWindows() && onForcedClose != null) await _holdClose(false);
    _window?.close();
  }

  @override
  Future<WindowBounds?> getBounds() async {
    final w = _window;
    if (w == null || w.isMinimized) return null;
    final b = w.bounds;
    final bounds = WindowBounds(
      x: b.x,
      y: b.y,
      width: b.width,
      height: b.height,
    );
    if (!bounds.isValid) return null;
    return bounds;
  }

  @override
  Future<List<Rect>> getWorkAreas() async {
    final displays = nativeapi.DisplayManager.instance.getAll();
    try {
      return displays.map((display) {
        final area = display.workArea;
        return Rect.fromLTWH(area.x, area.y, area.width, area.height);
      }).toList();
    } finally {
      for (final display in displays) {
        display.dispose();
      }
    }
  }

  @override
  Future<void> setBounds(WindowBounds bounds) async {
    final w = _window;
    if (w == null || w.isMinimized || !bounds.isValid) return;
    w.bounds = nativeapi.Rectangle(
      x: bounds.x,
      y: bounds.y,
      width: bounds.width,
      height: bounds.height,
    );
  }

  @override
  Future<void> detach() async {
    _attachGeneration++;
    if (_window != null && _isWindows() && onForcedClose != null) {
      _closes.setMethodCallHandler(null);
      await _holdClose(false);
    }
    final id = _listenerId;
    if (id != null) _window?.removeListener(id);
    _listenerId = null;
    _onCloseRequested = null;
    _window = null;
    _titleBarTheme = null;
    _skippedTaskbar = false;
    _pinned = false;
    _setOnGtk = false;
  }
}
