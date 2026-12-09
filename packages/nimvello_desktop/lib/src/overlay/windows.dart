import 'dart:ffi' as ffi;

import 'package:nativeapi/nativeapi.dart' as nativeapi;
import 'package:win32/win32.dart' as win32;

import 'overlay_hud.dart';

/// Abstraction over Win32 extended window style and layered window calls,
/// enabling unit verification without live HWNDs.
abstract interface class Win32OverlayApi {
  int getExtendedStyle(int hwnd);
  void setExtendedStyle(int hwnd, int style);
  void setLayeredWindowAttributes(int hwnd, int alphaByte);
  void setTopmostNoActivate(int hwnd);
}

/// Live Win32 implementation backed by `package:win32`.
final class SystemWin32OverlayApi implements Win32OverlayApi {
  const SystemWin32OverlayApi();

  win32.HWND _hwnd(int address) =>
      win32.HWND(ffi.Pointer<ffi.Void>.fromAddress(address));

  @override
  int getExtendedStyle(int hwnd) =>
      win32.GetWindowLongPtr(_hwnd(hwnd), win32.GWL_EXSTYLE).value;

  @override
  void setExtendedStyle(int hwnd, int style) {
    win32.SetWindowLongPtr(_hwnd(hwnd), win32.GWL_EXSTYLE, style);
  }

  @override
  void setLayeredWindowAttributes(int hwnd, int alphaByte) {
    win32.SetLayeredWindowAttributes(
      _hwnd(hwnd),
      const win32.COLORREF(0),
      alphaByte,
      win32.LWA_ALPHA,
    );
  }

  @override
  void setTopmostNoActivate(int hwnd) {
    win32.SetWindowPos(
      _hwnd(hwnd),
      win32.HWND_TOPMOST,
      0,
      0,
      0,
      0,
      win32.SWP_NOMOVE |
          win32.SWP_NOSIZE |
          win32.SWP_NOACTIVATE |
          win32.SWP_FRAMECHANGED,
    );
  }
}

/// Computes the Windows `GWL_EXSTYLE` bitmask for a layered, topmost,
/// non-activating floating overlay window.
int computeWindowsOverlayExStyle(
  int currentStyle, {
  required bool clickThrough,
}) {
  var style = currentStyle;
  style |=
      win32.WS_EX_NOACTIVATE |
      win32.WS_EX_TOPMOST |
      win32.WS_EX_LAYERED |
      win32.WS_EX_TOOLWINDOW;
  style &= ~win32.WS_EX_APPWINDOW;
  if (clickThrough) {
    style |= win32.WS_EX_TRANSPARENT;
  } else {
    style &= ~win32.WS_EX_TRANSPARENT;
  }
  return style;
}

/// Applies Win32 layered / topmost / non-activating attributes to [hwnd].
void applyWindowsOverlayStyles({
  required int hwnd,
  required bool clickThrough,
  required double opacity,
  Win32OverlayApi api = const SystemWin32OverlayApi(),
}) {
  if (hwnd == 0) return;
  final currentStyle = api.getExtendedStyle(hwnd);
  final nextStyle = computeWindowsOverlayExStyle(
    currentStyle,
    clickThrough: clickThrough,
  );
  if (nextStyle != currentStyle) {
    api.setExtendedStyle(hwnd, nextStyle);
  }
  final alphaByte = ((clampOverlayUnit(opacity) ?? 1.0) * 255).round().clamp(
    0,
    255,
  );
  // WS_EX_LAYERED requires SetLayeredWindowAttributes at least once even at
  // full opacity (255), otherwise Windows skips painting the window.
  api.setLayeredWindowAttributes(hwnd, alphaByte);
  api.setTopmostNoActivate(hwnd);
}

/// Configures a [nativeapi.Window] as a Windows layered / topmost
/// non-activating floating overlay (`WS_EX_NOACTIVATE` | `WS_EX_TOPMOST`).
void configureWindowsOverlayWindow(
  nativeapi.Window window,
  OverlayHudState state, {
  Win32OverlayApi win32Api = const SystemWin32OverlayApi(),
}) {
  window.setFrameless(true);
  window.isVisibleInTaskbar = false;
  window.isFocusable = false;
  window.isNonActivating = true;
  window.isAlwaysOnTop = true;
  window.setCornerPreference(nativeapi.WindowCornerPreference.round);
  window.setIgnoreMouseEvents(state.clickThrough, false);

  final opacity = state.theme?.clampedOpacity ?? 0.94;
  final hwnd = window.nativeObject.address;
  applyWindowsOverlayStyles(
    hwnd: hwnd,
    clickThrough: state.clickThrough,
    opacity: opacity,
    api: win32Api,
  );
}
