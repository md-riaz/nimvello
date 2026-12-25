import 'package:material_ui/material_ui.dart';

import '../tokens/tokens.dart';
import '../components/status.dart';

/// Applies density based on available width: compact below 600, standard up to 839,
/// and comfortable from 840 logical pixels. An override opts out of this behavior.
class ResponsiveDensity extends StatelessWidget {
  const ResponsiveDensity({super.key, required this.child, this.visualDensity});

  final Widget child;
  final VisualDensity? visualDensity;

  static VisualDensity densityForWidth(double width) {
    if (width < 600) return VisualDensity.compact;
    if (width < 840) return VisualDensity.standard;
    return VisualDensity.comfortable;
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => Theme(
      data: Theme.of(context).copyWith(
        visualDensity: visualDensity ?? densityForWidth(constraints.maxWidth),
      ),
      child: child,
    ),
  );
}

/// Optional neutral/surface color overrides applied on top of a [ColorScheme].
///
/// Use this with [ThemePreset.light], [ThemePreset.dark], or
/// [ThemePreset.copyWith] to achieve a clean slate/neutral surface hierarchy
/// without manually calling `ColorScheme.copyWith` across all 17 surface and
/// neutral fields.
@immutable
class SurfacePalette {
  final Color? surface;
  final Color? surfaceDim;
  final Color? surfaceBright;
  final Color? surfaceContainerLowest;
  final Color? surfaceContainerLow;
  final Color? surfaceContainer;
  final Color? surfaceContainerHigh;
  final Color? surfaceContainerHighest;
  final Color? onSurface;
  final Color? onSurfaceVariant;
  final Color? outline;
  final Color? outlineVariant;
  final Color? inverseSurface;
  final Color? onInverseSurface;
  final Color? shadow;
  final Color? scrim;
  final Color? surfaceTint;

  const SurfacePalette({
    this.surface,
    this.surfaceDim,
    this.surfaceBright,
    this.surfaceContainerLowest,
    this.surfaceContainerLow,
    this.surfaceContainer,
    this.surfaceContainerHigh,
    this.surfaceContainerHighest,
    this.onSurface,
    this.onSurfaceVariant,
    this.outline,
    this.outlineVariant,
    this.inverseSurface,
    this.onInverseSurface,
    this.shadow,
    this.scrim,
    this.surfaceTint,
  });

  /// Extracts the 17 surface and neutral colors from [scheme].
  factory SurfacePalette.fromColorScheme(ColorScheme scheme) => SurfacePalette(
    surface: scheme.surface,
    surfaceDim: scheme.surfaceDim,
    surfaceBright: scheme.surfaceBright,
    surfaceContainerLowest: scheme.surfaceContainerLowest,
    surfaceContainerLow: scheme.surfaceContainerLow,
    surfaceContainer: scheme.surfaceContainer,
    surfaceContainerHigh: scheme.surfaceContainerHigh,
    surfaceContainerHighest: scheme.surfaceContainerHighest,
    onSurface: scheme.onSurface,
    onSurfaceVariant: scheme.onSurfaceVariant,
    outline: scheme.outline,
    outlineVariant: scheme.outlineVariant,
    inverseSurface: scheme.inverseSurface,
    onInverseSurface: scheme.onInverseSurface,
    shadow: scheme.shadow,
    scrim: scheme.scrim,
    surfaceTint: scheme.surfaceTint,
  );

  /// Derives a surface palette from [seedColor] using Material's [variant]
  /// (defaulting to [DynamicSchemeVariant.neutral]).
  factory SurfacePalette.fromSeed(
    Color seedColor, {
    Brightness brightness = Brightness.light,
    DynamicSchemeVariant variant = DynamicSchemeVariant.neutral,
  }) => SurfacePalette.fromColorScheme(
    ColorScheme.fromSeed(
      seedColor: seedColor,
      brightness: brightness,
      dynamicSchemeVariant: variant,
    ),
  );

  /// Crisp cool-slate light surface palette suited for desktop and settings UIs.
  static const slateLight = SurfacePalette(
    surface: Color(0xFFF8FAFC),
    surfaceDim: Color(0xFFE2E8F0),
    surfaceBright: Color(0xFFFFFFFF),
    surfaceContainerLowest: Color(0xFFFFFFFF),
    surfaceContainerLow: Color(0xFFF1F5F9),
    surfaceContainer: Color(0xFFE2E8F0),
    surfaceContainerHigh: Color(0xFFD8E0EA),
    surfaceContainerHighest: Color(0xFFCBD5E1),
    onSurface: Color(0xFF0F172A),
    onSurfaceVariant: Color(0xFF475569),
    outline: Color(0xFF64748B),
    outlineVariant: Color(0xFFCBD5E1),
    inverseSurface: Color(0xFF1E293B),
    onInverseSurface: Color(0xFFF8FAFC),
    shadow: Color(0xFF000000),
    scrim: Color(0xFF000000),
    surfaceTint: Colors.transparent,
  );

  /// Crisp cool-slate dark surface palette suited for desktop and settings UIs.
  static const slateDark = SurfacePalette(
    surface: Color(0xFF0F172A),
    surfaceDim: Color(0xFF090E1A),
    surfaceBright: Color(0xFF1E293B),
    surfaceContainerLowest: Color(0xFF090E1A),
    surfaceContainerLow: Color(0xFF131C2E),
    surfaceContainer: Color(0xFF1E293B),
    surfaceContainerHigh: Color(0xFF283548),
    surfaceContainerHighest: Color(0xFF334155),
    onSurface: Color(0xFFF8FAFC),
    onSurfaceVariant: Color(0xFFCBD5E1),
    outline: Color(0xFF64748B),
    outlineVariant: Color(0xFF334155),
    inverseSurface: Color(0xFFF1F5F9),
    onInverseSurface: Color(0xFF0F172A),
    shadow: Color(0xFF000000),
    scrim: Color(0xFF000000),
    surfaceTint: Colors.transparent,
  );

  /// Achromatic neutral light surface palette.
  static const neutralLight = SurfacePalette(
    surface: Color(0xFFFAFAFA),
    surfaceDim: Color(0xFFE4E4E7),
    surfaceBright: Color(0xFFFFFFFF),
    surfaceContainerLowest: Color(0xFFFFFFFF),
    surfaceContainerLow: Color(0xFFF4F4F5),
    surfaceContainer: Color(0xFFEAEAEF),
    surfaceContainerHigh: Color(0xFFE4E4E7),
    surfaceContainerHighest: Color(0xFFD4D4D8),
    onSurface: Color(0xFF18181B),
    onSurfaceVariant: Color(0xFF52525B),
    outline: Color(0xFF71717A),
    outlineVariant: Color(0xFFD4D4D8),
    inverseSurface: Color(0xFF27272A),
    onInverseSurface: Color(0xFFFAFAFA),
    shadow: Color(0xFF000000),
    scrim: Color(0xFF000000),
    surfaceTint: Colors.transparent,
  );

  /// Achromatic neutral dark surface palette.
  static const neutralDark = SurfacePalette(
    surface: Color(0xFF09090B),
    surfaceDim: Color(0xFF050507),
    surfaceBright: Color(0xFF18181B),
    surfaceContainerLowest: Color(0xFF050507),
    surfaceContainerLow: Color(0xFF111114),
    surfaceContainer: Color(0xFF18181B),
    surfaceContainerHigh: Color(0xFF27272A),
    surfaceContainerHighest: Color(0xFF3F3F46),
    onSurface: Color(0xFFFAFAFA),
    onSurfaceVariant: Color(0xFFD4D4D8),
    outline: Color(0xFF71717A),
    outlineVariant: Color(0xFF27272A),
    inverseSurface: Color(0xFFF4F4F5),
    onInverseSurface: Color(0xFF18181B),
    shadow: Color(0xFF000000),
    scrim: Color(0xFF000000),
    surfaceTint: Colors.transparent,
  );

  /// Returns a copy of this palette with the specified colors replaced.
  SurfacePalette copyWith({
    Color? surface,
    Color? surfaceDim,
    Color? surfaceBright,
    Color? surfaceContainerLowest,
    Color? surfaceContainerLow,
    Color? surfaceContainer,
    Color? surfaceContainerHigh,
    Color? surfaceContainerHighest,
    Color? onSurface,
    Color? onSurfaceVariant,
    Color? outline,
    Color? outlineVariant,
    Color? inverseSurface,
    Color? onInverseSurface,
    Color? shadow,
    Color? scrim,
    Color? surfaceTint,
  }) => SurfacePalette(
    surface: surface ?? this.surface,
    surfaceDim: surfaceDim ?? this.surfaceDim,
    surfaceBright: surfaceBright ?? this.surfaceBright,
    surfaceContainerLowest:
        surfaceContainerLowest ?? this.surfaceContainerLowest,
    surfaceContainerLow: surfaceContainerLow ?? this.surfaceContainerLow,
    surfaceContainer: surfaceContainer ?? this.surfaceContainer,
    surfaceContainerHigh: surfaceContainerHigh ?? this.surfaceContainerHigh,
    surfaceContainerHighest:
        surfaceContainerHighest ?? this.surfaceContainerHighest,
    onSurface: onSurface ?? this.onSurface,
    onSurfaceVariant: onSurfaceVariant ?? this.onSurfaceVariant,
    outline: outline ?? this.outline,
    outlineVariant: outlineVariant ?? this.outlineVariant,
    inverseSurface: inverseSurface ?? this.inverseSurface,
    onInverseSurface: onInverseSurface ?? this.onInverseSurface,
    shadow: shadow ?? this.shadow,
    scrim: scrim ?? this.scrim,
    surfaceTint: surfaceTint ?? this.surfaceTint,
  );

  /// Applies any non-null colors in this palette onto [scheme].
  ColorScheme applyTo(ColorScheme scheme) => scheme.copyWith(
    surface: surface,
    surfaceDim: surfaceDim,
    surfaceBright: surfaceBright,
    surfaceContainerLowest: surfaceContainerLowest,
    surfaceContainerLow: surfaceContainerLow,
    surfaceContainer: surfaceContainer,
    surfaceContainerHigh: surfaceContainerHigh,
    surfaceContainerHighest: surfaceContainerHighest,
    onSurface: onSurface,
    onSurfaceVariant: onSurfaceVariant,
    outline: outline,
    outlineVariant: outlineVariant,
    inverseSurface: inverseSurface,
    onInverseSurface: onInverseSurface,
    shadow: shadow,
    scrim: scrim,
    surfaceTint: surfaceTint,
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SurfacePalette &&
          surface == other.surface &&
          surfaceDim == other.surfaceDim &&
          surfaceBright == other.surfaceBright &&
          surfaceContainerLowest == other.surfaceContainerLowest &&
          surfaceContainerLow == other.surfaceContainerLow &&
          surfaceContainer == other.surfaceContainer &&
          surfaceContainerHigh == other.surfaceContainerHigh &&
          surfaceContainerHighest == other.surfaceContainerHighest &&
          onSurface == other.onSurface &&
          onSurfaceVariant == other.onSurfaceVariant &&
          outline == other.outline &&
          outlineVariant == other.outlineVariant &&
          inverseSurface == other.inverseSurface &&
          onInverseSurface == other.onInverseSurface &&
          shadow == other.shadow &&
          scrim == other.scrim &&
          surfaceTint == other.surfaceTint;

  @override
  int get hashCode => Object.hashAll([
    surface,
    surfaceDim,
    surfaceBright,
    surfaceContainerLowest,
    surfaceContainerLow,
    surfaceContainer,
    surfaceContainerHigh,
    surfaceContainerHighest,
    onSurface,
    onSurfaceVariant,
    outline,
    outlineVariant,
    inverseSurface,
    onInverseSurface,
    shadow,
    scrim,
    surfaceTint,
  ]);
}

/// Customizes the [InputDecorationThemeData] built by [ThemePreset] without
/// repeating outline borders, fill colors, or padding for every state.
@immutable
class InputDecorationStyle {
  /// Whether inputs are filled. Defaults to `true`.
  final bool? filled;

  /// Explicit fill color. Takes precedence over [fillColorResolver].
  final Color? fillColor;

  /// Derives the fill color from the final [ColorScheme], e.g.
  /// [InputDecorationStyle.surfaceLowestFill].
  final Color? Function(ColorScheme scheme)? fillColorResolver;

  /// Inner padding for input fields.
  final EdgeInsetsGeometry? contentPadding;

  /// Corner radius in logical pixels for all border states. Defaults to
  /// `DesignTokens.radiusMd`.
  final double? borderRadius;

  /// Resting/enabled border color. Defaults to `colorScheme.outlineVariant`.
  final Color? borderColor;

  /// Focused border and floating label color. Defaults to `colorScheme.primary`.
  final Color? focusedBorderColor;

  /// Error border color. Defaults to `colorScheme.error`.
  final Color? errorBorderColor;

  /// Stroke width for resting/enabled/error borders. Defaults to `1`.
  final double? borderWidth;

  /// Stroke width for focused and focused-error borders. Defaults to `2`.
  final double? focusedBorderWidth;

  /// When `true`, the base `border` uses the resting outline instead of
  /// [BorderSide.none].
  final bool outlined;

  /// Whether inputs use a dense vertical layout.
  final bool? isDense;

  /// Creates an input decoration style customization.
  const InputDecorationStyle({
    this.filled,
    this.fillColor,
    this.fillColorResolver,
    this.contentPadding,
    this.borderRadius,
    this.borderColor,
    this.focusedBorderColor,
    this.errorBorderColor,
    this.borderWidth,
    this.focusedBorderWidth,
    this.outlined = false,
    this.isDense,
  });

  /// Preset style for clean outlined inputs filled with
  /// [ColorScheme.surfaceContainerLowest] by default.
  const InputDecorationStyle.outlined({
    this.filled = true,
    this.fillColor,
    this.fillColorResolver = surfaceLowestFill,
    this.contentPadding = const EdgeInsets.symmetric(
      horizontal: 12,
      vertical: 12,
    ),
    this.borderRadius,
    this.borderColor,
    this.focusedBorderColor,
    this.errorBorderColor,
    this.borderWidth = 1,
    this.focusedBorderWidth = 2,
    this.isDense,
  }) : outlined = true;

  /// Fill resolver returning [ColorScheme.surfaceContainerLowest].
  static Color surfaceLowestFill(ColorScheme scheme) =>
      scheme.surfaceContainerLowest;

  /// Fill resolver returning [ColorScheme.surface].
  static Color surfaceFill(ColorScheme scheme) => scheme.surface;

  /// Returns a copy of this style with the specified fields replaced.
  InputDecorationStyle copyWith({
    bool? filled,
    Color? fillColor,
    Color? Function(ColorScheme scheme)? fillColorResolver,
    EdgeInsetsGeometry? contentPadding,
    double? borderRadius,
    Color? borderColor,
    Color? focusedBorderColor,
    Color? errorBorderColor,
    double? borderWidth,
    double? focusedBorderWidth,
    bool? outlined,
    bool? isDense,
  }) => InputDecorationStyle(
    filled: filled ?? this.filled,
    fillColor: fillColor ?? this.fillColor,
    fillColorResolver: fillColorResolver ?? this.fillColorResolver,
    contentPadding: contentPadding ?? this.contentPadding,
    borderRadius: borderRadius ?? this.borderRadius,
    borderColor: borderColor ?? this.borderColor,
    focusedBorderColor: focusedBorderColor ?? this.focusedBorderColor,
    errorBorderColor: errorBorderColor ?? this.errorBorderColor,
    borderWidth: borderWidth ?? this.borderWidth,
    focusedBorderWidth: focusedBorderWidth ?? this.focusedBorderWidth,
    outlined: outlined ?? this.outlined,
    isDense: isDense ?? this.isDense,
  );

  /// Resolves this style into an [InputDecorationThemeData] using the final
  /// [colorScheme], [tokens], and [textTheme].
  InputDecorationThemeData resolve(
    ColorScheme colorScheme,
    DesignTokens tokens,
    TextTheme textTheme,
  ) {
    final effectiveFilled = filled ?? true;
    final effectiveFillColor = effectiveFilled
        ? (fillColor ??
              fillColorResolver?.call(colorScheme) ??
              colorScheme.surfaceContainerHighest.withValues(alpha: 0.5))
        : fillColor;
    final effectivePadding =
        contentPadding ??
        EdgeInsets.symmetric(
          horizontal: tokens.spacingMd,
          vertical: tokens.spacingSm + 4,
        );
    final effectiveRadius = BorderRadius.circular(
      borderRadius ?? tokens.radiusMd,
    );
    final effectiveBorderWidth = borderWidth ?? 1;
    final effectiveFocusedWidth = focusedBorderWidth ?? 2;
    final effectiveBorderColor = borderColor ?? colorScheme.outlineVariant;
    final effectiveFocusedColor = focusedBorderColor ?? colorScheme.primary;
    final effectiveErrorColor = errorBorderColor ?? colorScheme.error;

    return InputDecorationThemeData(
      filled: effectiveFilled,
      fillColor: effectiveFillColor,
      isDense: isDense ?? false,
      contentPadding: effectivePadding,
      border: OutlineInputBorder(
        borderRadius: effectiveRadius,
        borderSide: outlined
            ? BorderSide(
                color: effectiveBorderColor,
                width: effectiveBorderWidth,
              )
            : BorderSide.none,
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: effectiveRadius,
        borderSide: BorderSide(
          color: effectiveBorderColor,
          width: effectiveBorderWidth,
        ),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: effectiveRadius,
        borderSide: BorderSide(
          color: effectiveFocusedColor,
          width: effectiveFocusedWidth,
        ),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: effectiveRadius,
        borderSide: BorderSide(
          color: effectiveErrorColor,
          width: effectiveBorderWidth,
        ),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: effectiveRadius,
        borderSide: BorderSide(
          color: effectiveErrorColor,
          width: effectiveFocusedWidth,
        ),
      ),
      labelStyle: textTheme.bodyMedium,
      floatingLabelStyle: TextStyle(color: effectiveFocusedColor),
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is InputDecorationStyle &&
          filled == other.filled &&
          fillColor == other.fillColor &&
          fillColorResolver == other.fillColorResolver &&
          contentPadding == other.contentPadding &&
          borderRadius == other.borderRadius &&
          borderColor == other.borderColor &&
          focusedBorderColor == other.focusedBorderColor &&
          errorBorderColor == other.errorBorderColor &&
          borderWidth == other.borderWidth &&
          focusedBorderWidth == other.focusedBorderWidth &&
          outlined == other.outlined &&
          isDense == other.isDense;

  @override
  int get hashCode => Object.hash(
    filled,
    fillColor,
    fillColorResolver,
    contentPadding,
    borderRadius,
    borderColor,
    focusedBorderColor,
    errorBorderColor,
    borderWidth,
    focusedBorderWidth,
    outlined,
    isDense,
  );
}

@immutable
class ThemePreset {
  final String name;
  final Color seedColor;
  final double radius;
  final double? radiusSm;
  final double? radiusMd;
  final double? radiusLg;
  final double? spacingMd;
  final String? fontFamily;
  final DesignTokens? lightTokens;
  final DesignTokens? darkTokens;
  final SurfacePalette? lightSurfacePalette;
  final SurfacePalette? darkSurfacePalette;
  final StatusColors? lightStatusColors;
  final StatusColors? darkStatusColors;
  final InputDecorationStyle? inputStyle;

  /// How the color scheme is derived from [seedColor]. A seed color passed to
  /// [light], [dark], or [copyWith] replaces
  /// [DynamicSchemeVariant.monochrome] with `tonalSpot`, which would otherwise
  /// ignore its hue.
  final DynamicSchemeVariant dynamicSchemeVariant;

  /// Whether list tiles are dense.
  final bool denseListTiles;
  const ThemePreset({
    required this.name,
    required this.seedColor,
    this.radius = 8,
    this.radiusSm,
    this.radiusMd,
    this.radiusLg,
    this.spacingMd,
    this.fontFamily,
    this.lightTokens,
    this.darkTokens,
    this.lightSurfacePalette,
    this.darkSurfacePalette,
    this.lightStatusColors,
    this.darkStatusColors,
    this.inputStyle,
    this.dynamicSchemeVariant = DynamicSchemeVariant.tonalSpot,
    this.denseListTiles = false,
  });
  ThemePreset copyWith({
    String? name,
    Color? seedColor,
    double? radius,
    double? radiusSm,
    double? radiusMd,
    double? radiusLg,
    double? spacingMd,
    String? fontFamily,
    DesignTokens? lightTokens,
    DesignTokens? darkTokens,
    SurfacePalette? lightSurfacePalette,
    SurfacePalette? darkSurfacePalette,
    StatusColors? lightStatusColors,
    StatusColors? darkStatusColors,
    InputDecorationStyle? inputStyle,
    DynamicSchemeVariant? dynamicSchemeVariant,
    bool? denseListTiles,
  }) => ThemePreset(
    name: name ?? this.name,
    seedColor: seedColor ?? this.seedColor,
    radius: radius ?? this.radius,
    radiusSm: radiusSm ?? this.radiusSm,
    radiusMd: radiusMd ?? this.radiusMd,
    radiusLg: radiusLg ?? this.radiusLg,
    spacingMd: spacingMd ?? this.spacingMd,
    fontFamily: fontFamily ?? this.fontFamily,
    lightTokens: lightTokens ?? this.lightTokens,
    darkTokens: darkTokens ?? this.darkTokens,
    lightSurfacePalette: lightSurfacePalette ?? this.lightSurfacePalette,
    darkSurfacePalette: darkSurfacePalette ?? this.darkSurfacePalette,
    lightStatusColors: lightStatusColors ?? this.lightStatusColors,
    darkStatusColors: darkStatusColors ?? this.darkStatusColors,
    inputStyle: inputStyle ?? this.inputStyle,
    dynamicSchemeVariant:
        dynamicSchemeVariant ??
        (seedColor == null || seedColor == this.seedColor
            ? this.dynamicSchemeVariant
            : _variantForNewSeed),
    denseListTiles: denseListTiles ?? this.denseListTiles,
  );

  DynamicSchemeVariant get _variantForNewSeed =>
      dynamicSchemeVariant == DynamicSchemeVariant.monochrome
      ? DynamicSchemeVariant.tonalSpot
      : dynamicSchemeVariant;

  static const aurora = ThemePreset(
    name: 'aurora',
    seedColor: Color(0xFF5B4FE6),
  );
  static const meadow = ThemePreset(
    name: 'meadow',
    seedColor: Color(0xFF1E8A6E),
  );
  static const neutral = ThemePreset(
    name: 'neutral',
    seedColor: Color(0xFF71717A),
    radius: 4,
    dynamicSchemeVariant: DynamicSchemeVariant.monochrome,
  );
  static const corporate = ThemePreset(
    name: 'corporate',
    seedColor: Color(0xFF2563EB),
    radius: 6,
    spacingMd: 12,
    denseListTiles: true,
  );
  ThemeData light({
    ColorScheme? colorScheme,
    Color? seedColor,
    VisualDensity? visualDensity,
    TextTheme? textTheme,
    DesignTokens? tokens,
    StatusColors? statusColors,
    String? fontFamily,
    Iterable<ThemeExtension>? extensions,
    SurfacePalette? surfacePalette,
    double? radiusSm,
    double? radiusMd,
    double? radiusLg,
    InputDecorationStyle? inputStyle,
    InputDecorationThemeData? inputDecorationTheme,
  }) => _build(
    Brightness.light,
    colorScheme,
    seedColor,
    visualDensity,
    textTheme,
    tokens,
    statusColors,
    fontFamily,
    extensions,
    surfacePalette,
    radiusSm,
    radiusMd,
    radiusLg,
    inputStyle,
    inputDecorationTheme,
  );
  ThemeData dark({
    ColorScheme? colorScheme,
    Color? seedColor,
    VisualDensity? visualDensity,
    TextTheme? textTheme,
    DesignTokens? tokens,
    StatusColors? statusColors,
    String? fontFamily,
    Iterable<ThemeExtension>? extensions,
    SurfacePalette? surfacePalette,
    double? radiusSm,
    double? radiusMd,
    double? radiusLg,
    InputDecorationStyle? inputStyle,
    InputDecorationThemeData? inputDecorationTheme,
  }) => _build(
    Brightness.dark,
    colorScheme,
    seedColor,
    visualDensity,
    textTheme,
    tokens,
    statusColors,
    fontFamily,
    extensions,
    surfacePalette,
    radiusSm,
    radiusMd,
    radiusLg,
    inputStyle,
    inputDecorationTheme,
  );
  ThemeData _build(
    Brightness brightness,
    ColorScheme? overrideScheme,
    Color? overrideSeed,
    VisualDensity? visualDensity,
    TextTheme? overrideTextTheme,
    DesignTokens? overrideTokens,
    StatusColors? statusColors,
    String? overrideFontFamily,
    Iterable<ThemeExtension>? extensions,
    SurfacePalette? overrideSurfacePalette,
    double? overrideRadiusSm,
    double? overrideRadiusMd,
    double? overrideRadiusLg,
    InputDecorationStyle? overrideInputStyle,
    InputDecorationThemeData? overrideInputDecorationTheme,
  ) {
    final baseScheme =
        overrideScheme ??
        ColorScheme.fromSeed(
          seedColor: overrideSeed ?? seedColor,
          brightness: brightness,
          dynamicSchemeVariant: overrideSeed == null
              ? dynamicSchemeVariant
              : _variantForNewSeed,
        );
    final effectiveSurfacePalette =
        overrideSurfacePalette ??
        (overrideScheme == null
            ? (baseScheme.brightness == Brightness.dark
                  ? darkSurfacePalette
                  : lightSurfacePalette)
            : null);
    final colorScheme = effectiveSurfacePalette != null
        ? effectiveSurfacePalette.applyTo(baseScheme)
        : baseScheme;
    final explicitTokens =
        overrideTokens ??
        (colorScheme.brightness == Brightness.dark ? darkTokens : lightTokens);
    final effectiveRadiusMd = overrideRadiusMd ?? radiusMd ?? radius;
    final effectiveRadiusLg =
        overrideRadiusLg ?? radiusLg ?? (effectiveRadiusMd * 2);
    final effectiveRadiusSm = overrideRadiusSm ?? radiusSm;
    final tokens = explicitTokens != null
        ? explicitTokens.copyWith(
            radiusSm: effectiveRadiusSm,
            radiusMd: overrideRadiusMd ?? radiusMd,
            radiusLg: overrideRadiusLg ?? radiusLg,
          )
        : (colorScheme.brightness == Brightness.dark
                  ? DesignTokens.dark
                  : DesignTokens.light)
              .copyWith(
                radiusSm: effectiveRadiusSm,
                radiusMd: effectiveRadiusMd,
                radiusLg: effectiveRadiusLg,
                spacingMd: spacingMd ?? 16,
              );
    final effectiveFontFamily = overrideFontFamily ?? fontFamily;
    final textTheme =
        overrideTextTheme ??
        ThemeData(
          colorScheme: colorScheme,
          fontFamily: effectiveFontFamily,
        ).textTheme;
    final radiusMdBorder = BorderRadius.circular(tokens.radiusMd);
    final radiusLgBorder = BorderRadius.circular(tokens.radiusLg);

    // Shared button geometry: flat (no Material elevation), token-rounded,
    // comfortably tall, wearing Nimvello's semi-bold tracked label.
    ButtonStyle buttonStyle() => ButtonStyle(
      elevation: const WidgetStatePropertyAll(0),
      padding: WidgetStatePropertyAll(
        EdgeInsets.symmetric(horizontal: tokens.spacingLg),
      ),
      shape: WidgetStatePropertyAll(
        RoundedRectangleBorder(borderRadius: radiusMdBorder),
      ),
      textStyle: WidgetStatePropertyAll(textTheme.labelLarge),
    );

    final stateColor = WidgetStateProperty.resolveWith<Color?>((states) {
      if (states.contains(WidgetState.disabled)) {
        return colorScheme.onSurface.withValues(alpha: 0.38);
      }
      return states.contains(WidgetState.selected)
          ? colorScheme.primary
          : colorScheme.onSurfaceVariant;
    });
    final effectiveStatusColors =
        statusColors ??
        (colorScheme.brightness == Brightness.dark
            ? darkStatusColors
            : lightStatusColors) ??
        StatusColors.fromScheme(colorScheme, tokens);
    final mergedExtensions = <ThemeExtension>[
      tokens,
      effectiveStatusColors,
      ...?extensions,
    ];
    final effectiveInputTheme =
        overrideInputDecorationTheme ??
        (overrideInputStyle ?? inputStyle ?? const InputDecorationStyle())
            .resolve(colorScheme, tokens, textTheme);

    return ThemeData(
      useMaterial3: true,
      brightness: colorScheme.brightness,
      colorScheme: colorScheme,
      fontFamily: effectiveFontFamily,
      textTheme: textTheme,
      scaffoldBackgroundColor: colorScheme.surface,
      visualDensity: visualDensity ?? VisualDensity.adaptivePlatformDensity,
      extensions: mergedExtensions,

      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: colorScheme.surface,
        selectedIconTheme: IconThemeData(color: colorScheme.primary),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: colorScheme.surface,
        indicatorColor: colorScheme.secondaryContainer,
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith<Color?>((states) {
          if (states.contains(WidgetState.disabled)) {
            return states.contains(WidgetState.selected)
                ? colorScheme.surface
                : colorScheme.onSurface.withValues(alpha: 0.38);
          }
          return states.contains(WidgetState.selected)
              ? colorScheme.onPrimary
              : colorScheme.outline;
        }),
        trackColor: WidgetStateProperty.resolveWith<Color?>((states) {
          if (states.contains(WidgetState.disabled)) {
            return states.contains(WidgetState.selected)
                ? colorScheme.onSurface.withValues(alpha: 0.12)
                : colorScheme.surfaceContainerHighest.withValues(alpha: 0.12);
          }
          return states.contains(WidgetState.selected)
              ? colorScheme.primary
              : colorScheme.surfaceContainerHighest;
        }),
        trackOutlineColor: WidgetStateProperty.resolveWith<Color?>((states) {
          if (states.contains(WidgetState.selected)) return Colors.transparent;
          return states.contains(WidgetState.disabled)
              ? colorScheme.onSurface.withValues(alpha: 0.12)
              : colorScheme.outline;
        }),
      ),
      checkboxTheme: CheckboxThemeData(fillColor: stateColor),
      radioTheme: RadioThemeData(fillColor: stateColor),
      tabBarTheme: TabBarThemeData(
        labelColor: colorScheme.primary,
        unselectedLabelColor: colorScheme.onSurfaceVariant,
        indicatorColor: colorScheme.primary,
      ),
      listTileTheme: ListTileThemeData(
        dense: denseListTiles,
        iconColor: colorScheme.onSurfaceVariant,
        textColor: colorScheme.onSurface,
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: colorScheme.primary,
      ),
      dropdownMenuTheme: DropdownMenuThemeData(
        inputDecorationTheme: InputDecorationTheme(
          focusedBorder: OutlineInputBorder(
            borderSide: BorderSide(color: colorScheme.primary),
          ),
        ),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(foregroundColor: stateColor),
      ),
      badgeTheme: BadgeThemeData(
        backgroundColor: colorScheme.error,
        textColor: colorScheme.onError,
      ),
      dataTableTheme: DataTableThemeData(
        headingRowColor: WidgetStatePropertyAll(
          colorScheme.surfaceContainerHighest,
        ),
        dataRowColor: WidgetStatePropertyAll(colorScheme.surface),
      ),

      // Flat, surface-colored app bar with the bold title style.
      appBarTheme: AppBarTheme(
        elevation: 0,
        scrolledUnderElevation: tokens.elevation1,
        backgroundColor: colorScheme.surface,
        foregroundColor: colorScheme.onSurface,
        surfaceTintColor: Colors.transparent,
        centerTitle: false,
        titleTextStyle: textTheme.titleLarge,
      ),

      // Buttons: flat, token-rounded, tracked labels.
      filledButtonTheme: FilledButtonThemeData(style: buttonStyle()),
      elevatedButtonTheme: ElevatedButtonThemeData(style: buttonStyle()),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: buttonStyle().copyWith(
          side: WidgetStatePropertyAll(
            BorderSide(color: colorScheme.outlineVariant),
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: buttonStyle().copyWith(
          padding: WidgetStatePropertyAll(
            EdgeInsets.symmetric(horizontal: tokens.spacingMd),
          ),
        ),
      ),

      // Cards: flat with a hairline outline and a large token radius.
      cardTheme: CardThemeData(
        elevation: 0,
        margin: EdgeInsets.zero,
        color: colorScheme.surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: radiusLgBorder,
          side: BorderSide(color: colorScheme.outlineVariant),
        ),
      ),

      // Inputs: resolved from InputDecorationStyle or explicit override.
      inputDecorationTheme: effectiveInputTheme,

      // Chips: fully-pill, hairline outline.
      chipTheme: ChipThemeData(
        shape: const StadiumBorder(),
        side: BorderSide(color: colorScheme.outlineVariant),
        labelStyle: textTheme.labelMedium,
        padding: EdgeInsets.symmetric(
          horizontal: tokens.spacingSm,
          vertical: tokens.spacingXs,
        ),
      ),

      dividerTheme: DividerThemeData(
        color: colorScheme.outlineVariant,
        thickness: 1,
        space: tokens.spacingMd,
      ),

      dialogTheme: DialogThemeData(
        elevation: tokens.elevation3,
        backgroundColor: colorScheme.surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: radiusLgBorder),
      ),

      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: radiusMdBorder),
      ),

      floatingActionButtonTheme: FloatingActionButtonThemeData(
        shape: RoundedRectangleBorder(borderRadius: radiusLgBorder),
      ),

      // Tooltips: inverse-surface pill, small token radius/padding.
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(
          color: colorScheme.inverseSurface,
          borderRadius: BorderRadius.circular(tokens.radiusSm),
        ),
        textStyle: textTheme.bodySmall?.copyWith(
          color: colorScheme.onInverseSurface,
        ),
        padding: EdgeInsets.symmetric(
          horizontal: tokens.spacingSm,
          vertical: tokens.spacingXs,
        ),
      ),

      // Bottom sheets: surface-colored, rounded top corners at the large
      // token radius. `showDragHandle` is left to the bottom sheet's helper
      // rather than forced here, since a caller may opt out per sheet.
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: colorScheme.surface,
        modalBackgroundColor: colorScheme.surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(tokens.radiusLg),
          ),
        ),
        clipBehavior: Clip.antiAlias,
      ),
    );
  }
}
