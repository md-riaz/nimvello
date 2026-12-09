import 'dart:ffi' hide Size;
import 'dart:io';
import 'dart:ui';

import 'package:ffi/ffi.dart';
import 'package:flutter/foundation.dart';
import 'package:nativeapi/nativeapi.dart' as nativeapi;
import 'package:win32/win32.dart' as win32;

import '../desktop_ports.dart';
import '../desktop_service.dart';

/// [NimvelloDesktopWindowPort] over nativeapi [nativeapi.Window].
///
/// window_manager 0.6 re-exports [nativeapi.WindowManager] — we go through
/// nativeapi directly so the adapter has no dependency on the legacy surface.
class WindowManagerAdapter
    implements NimvelloDesktopWindowPort, NimvelloDesktopDisplayPort {
  WindowManagerAdapter({
    @visibleForTesting this._isMacOS,
    @visibleForTesting this._setMacosDockIconVisible,
  });

  final bool Function()? _isMacOS;
  final bool Function(bool visible)? _setMacosDockIconVisible;
  nativeapi.Window? _window;
  bool Function()? _onCloseRequested;
  nativeapi.ListenerId? _listenerId;
  NimvelloTitleBarTheme? _titleBarTheme;

  @override
  Future<bool> attach({required bool Function() onCloseRequested}) async {
    _onCloseRequested = onCloseRequested;
    _window = nativeapi.WindowManager.instance.getCurrent();
    if (_window == null) return false;
    _listenerId = _window!.addListener((event) {
      if (event is nativeapi.WindowCloseRequestedEvent) {
        final mayClose = _onCloseRequested?.call() ?? true;
        if (!mayClose) event.request.cancel();
      }
    });
    return true;
  }

  @override
  Future<void> show({required bool focus}) async {
    final w = _window;
    if (w == null) return;
    if (focus) {
      w.show();
      w.focus();
    } else {
      w.showInactive();
    }
  }

  @override
  Future<void> hide() async => _window?.hide();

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
  Future<void> setTitleBarStyle(NimvelloTitleBarStyle style) async {
    final window = _window;
    if (window == null) return;
    if (style != NimvelloTitleBarStyle.customTitleBar) {
      window.setContentUnderTitleBar(false);
    }
    final previousStyle = window.titleBarStyle;
    window.titleBarStyle = style == NimvelloTitleBarStyle.hidden
        ? nativeapi.TitleBarStyle.hidden
        : nativeapi.TitleBarStyle.normal;
    if (style == NimvelloTitleBarStyle.customTitleBar &&
        !window.setContentUnderTitleBar(true)) {
      window.titleBarStyle = previousStyle;
      throw UnsupportedError('Custom title bar is not available');
    }
  }

  @override
  Future<void> setTitleBarTheme(NimvelloTitleBarTheme? theme) async {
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
  Future<void> close() async => _window?.close();

  @override
  Future<WindowBounds?> getBounds() async {
    final b = _window?.bounds;
    if (b == null) return null;
    return WindowBounds(x: b.x, y: b.y, width: b.width, height: b.height);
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
    _window?.bounds = nativeapi.Rectangle(
      x: bounds.x,
      y: bounds.y,
      width: bounds.width,
      height: bounds.height,
    );
  }

  @override
  Future<void> detach() async {
    final id = _listenerId;
    if (id != null) _window?.removeListener(id);
    _listenerId = null;
    _onCloseRequested = null;
    _window = null;
    _titleBarTheme = null;
  }
}
