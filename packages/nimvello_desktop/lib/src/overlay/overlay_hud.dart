import 'dart:math' as math;
import 'dart:ui';

/// Screen anchor where a floating overlay HUD is placed when no explicit
/// [OverlayHudState.position] is given.
enum OverlayHudAnchor {
  topLeft,
  topCenter,
  topRight,
  centerLeft,
  center,
  centerRight,
  bottomLeft,
  bottomCenter,
  bottomRight,
}

/// Visual/semantic presentation mode for a floating overlay HUD.
enum OverlayHudMode {
  /// Neutral status indicator.
  status,

  /// Live/active state (for example, paired with a changing [OverlayHudState.level]).
  active,

  /// Indeterminate background activity.
  busy,

  /// Determinate progress display.
  progress,

  /// Positive / completed state.
  success,

  /// Caution / attention state.
  warning,

  /// Error / failure state.
  error,
}

/// Visual palette and opacity for a floating overlay HUD.
final class OverlayHudTheme {
  const OverlayHudTheme({
    this.background,
    this.foreground,
    this.accent,
    this.trackColor,
    this.opacity = 0.94,
  });

  final Color? background;
  final Color? foreground;
  final Color? accent;
  final Color? trackColor;

  /// Window opacity in `0.0..1.0`.
  final double opacity;

  double get clampedOpacity => clampOverlayUnit(opacity) ?? 0.94;

  OverlayHudTheme copyWith({
    Color? background,
    bool clearBackground = false,
    Color? foreground,
    bool clearForeground = false,
    Color? accent,
    bool clearAccent = false,
    Color? trackColor,
    bool clearTrackColor = false,
    double? opacity,
  }) {
    return OverlayHudTheme(
      background: clearBackground ? null : (background ?? this.background),
      foreground: clearForeground ? null : (foreground ?? this.foreground),
      accent: clearAccent ? null : (accent ?? this.accent),
      trackColor: clearTrackColor ? null : (trackColor ?? this.trackColor),
      opacity: opacity ?? this.opacity,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is OverlayHudTheme &&
          other.background == background &&
          other.foreground == foreground &&
          other.accent == accent &&
          other.trackColor == trackColor &&
          other.opacity == opacity);

  @override
  int get hashCode =>
      Object.hash(background, foreground, accent, trackColor, opacity);
}

/// Optional default layout and theme configuration for [OverlayHudPort].
final class OverlayHudConfig {
  const OverlayHudConfig({
    this.defaultAnchor = OverlayHudAnchor.bottomCenter,
    this.defaultMargin = const Offset(24, 24),
    this.defaultSize = const Size(240, 48),
    this.defaultClickThrough = true,
    this.defaultTheme,
  });

  final OverlayHudAnchor defaultAnchor;
  final Offset defaultMargin;
  final Size defaultSize;
  final bool defaultClickThrough;
  final OverlayHudTheme? defaultTheme;

  /// Creates an [OverlayHudState] seeded with these defaults.
  OverlayHudState createState({
    String status = '',
    String? detail,
    OverlayHudMode mode = OverlayHudMode.status,
    double? level,
    double? progress,
    OverlayHudAnchor? anchor,
    Offset? margin,
    Offset? position,
    Size? size,
    bool? clickThrough,
    OverlayHudTheme? theme,
  }) {
    return OverlayHudState(
      status: status,
      detail: detail,
      mode: mode,
      level: level,
      progress: progress,
      anchor: anchor ?? defaultAnchor,
      margin: margin ?? defaultMargin,
      position: position,
      size: size ?? defaultSize,
      clickThrough: clickThrough ?? defaultClickThrough,
      theme: theme ?? defaultTheme,
    );
  }
}

/// Domain-agnostic state rendered by a non-activating floating overlay / HUD.
final class OverlayHudState {
  const OverlayHudState({
    this.status = '',
    this.detail,
    this.mode = OverlayHudMode.status,
    this.level,
    this.progress,
    this.anchor = OverlayHudAnchor.bottomCenter,
    this.margin = const Offset(24, 24),
    this.position,
    this.size = const Size(240, 48),
    this.clickThrough = true,
    this.theme,
  });

  /// Primary status text shown in the overlay.
  final String status;

  /// Optional secondary text line.
  final String? detail;

  /// Presentation mode for status styling and meter rendering.
  final OverlayHudMode mode;

  /// Normalized live signal/activity level in `0.0..1.0`.
  final double? level;

  /// Normalized determinate progress in `0.0..1.0`.
  final double? progress;

  /// Screen edge/corner anchor when [position] is `null`.
  final OverlayHudAnchor anchor;

  /// Logical inset from display edges when positioned via [anchor].
  final Offset margin;

  /// Explicit top-left position in logical screen coordinates. Overrides
  /// [anchor] and [margin] when non-null.
  final Offset? position;

  /// Logical overlay dimensions.
  final Size size;

  /// Whether mouse events pass through the overlay to windows beneath it.
  final bool clickThrough;

  /// Optional colors and opacity override.
  final OverlayHudTheme? theme;

  /// [level] clamped to `0.0..1.0`, or `null` when unset.
  double? get clampedLevel => clampOverlayUnit(level);

  /// [progress] clamped to `0.0..1.0`, or `null` when unset.
  double? get clampedProgress => clampOverlayUnit(progress);

  /// Normalized `0.0..1.0` meter value (`clampedLevel ?? clampedProgress`).
  double? get effectiveMeterValue => clampedLevel ?? clampedProgress;

  /// Returns a copy whose [level] and [progress] values are clamped to
  /// `0.0..1.0` and whose [size] is non-negative.
  OverlayHudState normalized() {
    final safeWidth = size.width.isFinite ? math.max(0.0, size.width) : 240.0;
    final safeHeight = size.height.isFinite ? math.max(0.0, size.height) : 48.0;
    return OverlayHudState(
      status: status,
      detail: detail,
      mode: mode,
      level: clampedLevel,
      progress: clampedProgress,
      anchor: anchor,
      margin: margin,
      position: position,
      size: Size(safeWidth, safeHeight),
      clickThrough: clickThrough,
      theme: theme,
    );
  }

  OverlayHudState copyWith({
    String? status,
    String? detail,
    bool clearDetail = false,
    OverlayHudMode? mode,
    double? level,
    bool clearLevel = false,
    double? progress,
    bool clearProgress = false,
    OverlayHudAnchor? anchor,
    Offset? margin,
    Offset? position,
    bool clearPosition = false,
    Size? size,
    bool? clickThrough,
    OverlayHudTheme? theme,
    bool clearTheme = false,
  }) {
    return OverlayHudState(
      status: status ?? this.status,
      detail: clearDetail ? null : (detail ?? this.detail),
      mode: mode ?? this.mode,
      level: clearLevel ? null : (level ?? this.level),
      progress: clearProgress ? null : (progress ?? this.progress),
      anchor: anchor ?? this.anchor,
      margin: margin ?? this.margin,
      position: clearPosition ? null : (position ?? this.position),
      size: size ?? this.size,
      clickThrough: clickThrough ?? this.clickThrough,
      theme: clearTheme ? null : (theme ?? this.theme),
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is OverlayHudState &&
          other.status == status &&
          other.detail == detail &&
          other.mode == mode &&
          other.level == level &&
          other.progress == progress &&
          other.anchor == anchor &&
          other.margin == margin &&
          other.position == position &&
          other.size == size &&
          other.clickThrough == clickThrough &&
          other.theme == theme);

  @override
  int get hashCode => Object.hash(
    status,
    detail,
    mode,
    level,
    progress,
    anchor,
    margin,
    position,
    size,
    clickThrough,
    theme,
  );

  @override
  String toString() =>
      'OverlayHudState(status: "$status", mode: ${mode.name}, '
      'level: $level, progress: $progress, anchor: ${anchor.name}, '
      'size: $size, clickThrough: $clickThrough)';
}

/// Clamps [value] into `0.0..1.0`, mapping `NaN` to `0.0`.
double? clampOverlayUnit(double? value) {
  if (value == null) return null;
  if (value.isNaN) return 0.0;
  return value.clamp(0.0, 1.0).toDouble();
}

/// Computes logical screen bounds for [state] within [workArea] (if known).
Rect computeOverlayBounds({required OverlayHudState state, Rect? workArea}) {
  final width = state.size.width.isFinite && state.size.width > 0
      ? state.size.width
      : 240.0;
  final height = state.size.height.isFinite && state.size.height > 0
      ? state.size.height
      : 48.0;

  final explicit = state.position;
  if (explicit != null) {
    if (workArea == null || !workArea.isFinite || workArea.isEmpty) {
      return Rect.fromLTWH(explicit.dx, explicit.dy, width, height);
    }
    final clampedWidth = math.min(width, workArea.width);
    final clampedHeight = math.min(height, workArea.height);
    final maxX = math.max(workArea.left, workArea.right - clampedWidth);
    final maxY = math.max(workArea.top, workArea.bottom - clampedHeight);
    return Rect.fromLTWH(
      explicit.dx.clamp(workArea.left, maxX).toDouble(),
      explicit.dy.clamp(workArea.top, maxY).toDouble(),
      clampedWidth,
      clampedHeight,
    );
  }

  final area = (workArea != null && workArea.isFinite && !workArea.isEmpty)
      ? workArea
      : const Rect.fromLTWH(0, 0, 1280, 720);

  final clampedWidth = math.min(width, area.width);
  final clampedHeight = math.min(height, area.height);
  final marginX = state.margin.dx.isFinite ? state.margin.dx : 0.0;
  final marginY = state.margin.dy.isFinite ? state.margin.dy : 0.0;

  final double rawX = switch (state.anchor) {
    OverlayHudAnchor.topLeft ||
    OverlayHudAnchor.centerLeft ||
    OverlayHudAnchor.bottomLeft => area.left + marginX,
    OverlayHudAnchor.topCenter ||
    OverlayHudAnchor.center ||
    OverlayHudAnchor.bottomCenter =>
      area.left + (area.width - clampedWidth) / 2,
    OverlayHudAnchor.topRight ||
    OverlayHudAnchor.centerRight ||
    OverlayHudAnchor.bottomRight => area.right - clampedWidth - marginX,
  };

  final double rawY = switch (state.anchor) {
    OverlayHudAnchor.topLeft ||
    OverlayHudAnchor.topCenter ||
    OverlayHudAnchor.topRight => area.top + marginY,
    OverlayHudAnchor.centerLeft ||
    OverlayHudAnchor.center ||
    OverlayHudAnchor.centerRight =>
      area.top + (area.height - clampedHeight) / 2,
    OverlayHudAnchor.bottomLeft ||
    OverlayHudAnchor.bottomCenter ||
    OverlayHudAnchor.bottomRight => area.bottom - clampedHeight - marginY,
  };

  final maxX = math.max(area.left, area.right - clampedWidth);
  final maxY = math.max(area.top, area.bottom - clampedHeight);

  return Rect.fromLTWH(
    rawX.clamp(area.left, maxX).toDouble(),
    rawY.clamp(area.top, maxY).toDouble(),
    clampedWidth,
    clampedHeight,
  );
}

/// Port for a lightweight, non-activating floating overlay / HUD window.
///
/// Implementations must show and update the overlay without activating the
/// application or stealing keyboard focus from the user's active foreground
/// window.
abstract interface class OverlayHudPort {
  /// Prepares the overlay capability. Returns `false` when floating overlays
  /// are unsupported on this platform.
  Future<bool> setup();

  /// Whether the overlay is currently visible.
  bool get isVisible;

  /// Current overlay state, or `null` before [show] or after [hide].
  OverlayHudState? get currentState;

  /// Shows (or updates while visible) the floating overlay with [state]
  /// without stealing foreground focus.
  Future<void> show(OverlayHudState state);

  /// Updates the overlay with [state] without stealing foreground focus. If
  /// currently hidden, stores the updated state without showing the window.
  Future<void> update(OverlayHudState state);

  /// Updates the normalized `0..1` meter/progress level without stealing focus.
  Future<void> setLevel(double? level);

  /// Hides the floating overlay.
  Future<void> hide();

  /// Releases native overlay resources.
  Future<void> dispose();
}
