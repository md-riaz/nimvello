import 'dart:math' as math;
import 'dart:ui';

import 'package:nativeapi/nativeapi.dart' as nativeapi;

import 'overlay_hud.dart';

/// Platform window surface abstraction used by [OverlayHudAdapter].
abstract interface class OverlayWindowSurface {
  /// Whether the underlying native window has been created and attached.
  bool get isAttached;

  /// Creates and attaches the native overlay window and subviews.
  Future<bool> attach();

  /// Returns usable logical display work areas, or empty if unavailable.
  List<Rect> getWorkAreas();

  /// Updates the overlay window bounds in logical screen coordinates.
  void setBounds(Rect bounds);

  /// Applies OS-specific non-activating floating panel/window behavior.
  void applyPlatformBehavior(OverlayHudState state);

  /// Renders [state] inside [bounds] on the overlay surface.
  void renderState(OverlayHudState state, Rect bounds);

  /// Shows the overlay window without activating it or stealing focus.
  void showInactive();

  /// Hides the overlay window without affecting foreground focus.
  void hide();

  /// Releases all native window and subview handles.
  void dispose();
}

/// Callback that applies OS-specific non-activating overlay properties to a
/// [nativeapi.Window].
typedef NativeOverlayPlatformStyler = void Function(
  nativeapi.Window window,
  OverlayHudState state,
);

/// [OverlayWindowSurface] backed by `nativeapi` [nativeapi.Window],
/// [nativeapi.View], and [nativeapi.Label].
class NativeApiOverlaySurface implements OverlayWindowSurface {
  NativeApiOverlaySurface({required this.styleWindow});

  final NativeOverlayPlatformStyler styleWindow;

  nativeapi.Window? _window;
  nativeapi.View? _contentView;
  nativeapi.View? _accentView;
  nativeapi.Label? _statusLabel;
  nativeapi.Label? _detailLabel;
  nativeapi.View? _meterTrackView;
  nativeapi.View? _meterFillView;
  bool _disposed = false;

  @override
  bool get isAttached => _window != null && !_disposed;

  @override
  Future<bool> attach() async {
    if (_disposed) return false;
    if (_window != null) return true;

    final window = nativeapi.Window.create();
    if (window == null) return false;

    final contentView = window.contentView;
    if (contentView == null) {
      window.dispose();
      return false;
    }

    final accentView = nativeapi.View.create();
    final statusLabel = nativeapi.Label.create('');
    final detailLabel = nativeapi.Label.create('');
    final meterTrackView = nativeapi.View.create();
    final meterFillView = nativeapi.View.create();

    if (accentView != null) contentView.addSubview(accentView);
    if (statusLabel != null) contentView.addSubview(statusLabel);
    if (detailLabel != null) contentView.addSubview(detailLabel);
    if (meterTrackView != null) contentView.addSubview(meterTrackView);
    if (meterFillView != null) contentView.addSubview(meterFillView);

    _window = window;
    _contentView = contentView;
    _accentView = accentView;
    _statusLabel = statusLabel;
    _detailLabel = detailLabel;
    _meterTrackView = meterTrackView;
    _meterFillView = meterFillView;
    return true;
  }

  @override
  List<Rect> getWorkAreas() {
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
  void setBounds(Rect bounds) {
    final window = _window;
    if (window == null) return;
    window.bounds = nativeapi.Rectangle(
      x: bounds.left,
      y: bounds.top,
      width: bounds.width,
      height: bounds.height,
    );
  }

  @override
  void applyPlatformBehavior(OverlayHudState state) {
    final window = _window;
    if (window == null) return;
    styleWindow(window, state);
  }

  @override
  void renderState(OverlayHudState state, Rect bounds) {
    final window = _window;
    if (window == null) return;

    final theme = state.theme;
    final background = theme?.background ?? const Color(0xFF1A1D21);
    final foreground = theme?.foreground ?? const Color(0xFFF3F4F6);
    final secondary = foreground.withValues(alpha: 0.75);
    final accent = theme?.accent ?? defaultAccentForMode(state.mode);
    final trackColor = theme?.trackColor ?? const Color(0xFF2D323A);

    final nativeBg = _toNativeColor(background);
    window.backgroundColor = nativeBg;
    _contentView?.backgroundColor = nativeBg;

    final width = math.max(80.0, bounds.width);
    final height = math.max(32.0, bounds.height);
    final meterValue = state.effectiveMeterValue;
    final showMeter =
        meterValue != null ||
        state.mode == OverlayHudMode.progress ||
        state.mode == OverlayHudMode.active;
    final hasDetail = state.detail != null && state.detail!.isNotEmpty;

    final accentView = _accentView;
    if (accentView != null) {
      const dotSize = 8.0;
      accentView.backgroundColor = _toNativeColor(accent);
      accentView.frame = nativeapi.Rectangle(
        x: 12,
        y: (height - (showMeter ? 8 : 0) - dotSize) / 2,
        width: dotSize,
        height: dotSize,
      );
    }

    const textLeft = 28.0;
    final textWidth = math.max(32.0, width - textLeft - 12.0);
    final statusLabel = _statusLabel;
    if (statusLabel != null) {
      statusLabel.text = state.status;
      statusLabel.textColor = _toNativeColor(foreground);
      statusLabel.fontSize = 13;
      statusLabel.fontWeight = 600;
      statusLabel.textAlignment = nativeapi.TextAlignment.start;
      statusLabel.frame = nativeapi.Rectangle(
        x: textLeft,
        y: hasDetail ? 6 : (showMeter ? 8 : (height - 20) / 2),
        width: textWidth,
        height: 18,
      );
    }

    final detailLabel = _detailLabel;
    if (detailLabel != null) {
      detailLabel.isVisible = hasDetail;
      if (hasDetail) {
        detailLabel.text = state.detail!;
        detailLabel.textColor = _toNativeColor(secondary);
        detailLabel.fontSize = 11;
        detailLabel.fontWeight = 400;
        detailLabel.textAlignment = nativeapi.TextAlignment.start;
        detailLabel.frame = nativeapi.Rectangle(
          x: textLeft,
          y: 24,
          width: textWidth,
          height: 14,
        );
      }
    }

    final track = _meterTrackView;
    final fill = _meterFillView;
    if (track != null && fill != null) {
      track.isVisible = showMeter;
      if (showMeter) {
        final trackWidth = math.max(24.0, width - 24.0);
        final trackY = height - 9.0;
        track.backgroundColor = _toNativeColor(trackColor);
        track.frame = nativeapi.Rectangle(
          x: 12,
          y: trackY,
          width: trackWidth,
          height: 4,
        );

        final fraction = clampOverlayUnit(meterValue) ?? 0.0;
        fill.isVisible = fraction > 0;
        fill.backgroundColor = _toNativeColor(accent);
        fill.frame = nativeapi.Rectangle(
          x: 12,
          y: trackY,
          width: trackWidth * fraction,
          height: 4,
        );
      } else {
        fill.isVisible = false;
      }
    }
  }

  @override
  void showInactive() {
    _window?.showInactive();
  }

  @override
  void hide() {
    _window?.hide();
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _meterFillView?.dispose();
    _meterTrackView?.dispose();
    _detailLabel?.dispose();
    _statusLabel?.dispose();
    _accentView?.dispose();
    _contentView?.dispose();
    _window?.dispose();
    _meterFillView = null;
    _meterTrackView = null;
    _detailLabel = null;
    _statusLabel = null;
    _accentView = null;
    _contentView = null;
    _window = null;
  }

  /// Default accent color for [mode] when no custom theme accent is supplied.
  static Color defaultAccentForMode(OverlayHudMode mode) => switch (mode) {
    OverlayHudMode.status => const Color(0xFF9CA3AF),
    OverlayHudMode.active => const Color(0xFF3B82F6),
    OverlayHudMode.busy => const Color(0xFF6366F1),
    OverlayHudMode.progress => const Color(0xFF0EA5E9),
    OverlayHudMode.success => const Color(0xFF22C55E),
    OverlayHudMode.warning => const Color(0xFFF59E0B),
    OverlayHudMode.error => const Color(0xFFEF4444),
  };

  static nativeapi.Color _toNativeColor(Color color) {
    final argb = color.withValues(colorSpace: ColorSpace.sRGB).toARGB32();
    return nativeapi.Color(
      r: (argb >> 16) & 0xFF,
      g: (argb >> 8) & 0xFF,
      b: argb & 0xFF,
      a: (argb >> 24) & 0xFF,
    );
  }
}
