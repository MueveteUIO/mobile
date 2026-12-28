// Material 3 theme for MuéveteUIO, built only from app_tokens.dart.
// See DESIGN.md for rationale, contrast table and component specs.
import 'package:flutter/material.dart';

import '../widgets/num_text.dart';
import 'app_tokens.dart';

abstract final class AppTheme {
  static ThemeData light() => _build(_lightScheme, AppSemanticColors.light);

  static ThemeData dark() => _build(_darkScheme, AppSemanticColors.dark);

  /// Over the blue of the mark: the welcome. The sun is what one touches.
  static ThemeData brand() => _build(_brandScheme, AppSemanticColors.dark);

  static final ColorScheme _brandScheme = _darkScheme.copyWith(
    primary: AppBrandColors.sun,
    onPrimary: AppBrandColors.onSun,
    primaryContainer: AppBrandColors.sun,
    onPrimaryContainer: AppBrandColors.onSun,
    surface: AppBrandColors.blue,
    onSurface: AppBrandColors.route,
    onSurfaceVariant: AppBrandColors.soft,
    surfaceContainerHighest: AppBrandColors.deep,
    outline: AppBrandColors.soft,
    surfaceTint: AppBrandColors.blue,
  );

  static const ColorScheme _lightScheme = ColorScheme(
    brightness: Brightness.light,
    primary: AppColorsLight.primary,
    onPrimary: AppColorsLight.onPrimary,
    primaryContainer: AppColorsLight.primaryContainer,
    onPrimaryContainer: AppColorsLight.onPrimaryContainer,
    secondary: AppColorsLight.secondary,
    onSecondary: AppColorsLight.onSecondary,
    secondaryContainer: AppColorsLight.secondaryContainer,
    onSecondaryContainer: AppColorsLight.onSecondaryContainer,
    tertiary: AppColorsLight.tertiary,
    onTertiary: AppColorsLight.onTertiary,
    tertiaryContainer: AppColorsLight.tertiaryContainer,
    onTertiaryContainer: AppColorsLight.onTertiaryContainer,
    error: AppColorsLight.error,
    onError: AppColorsLight.onError,
    errorContainer: AppColorsLight.errorContainer,
    onErrorContainer: AppColorsLight.onErrorContainer,
    surface: AppColorsLight.surface,
    onSurface: AppColorsLight.onSurface,
    onSurfaceVariant: AppColorsLight.onSurfaceVariant,
    surfaceDim: AppColorsLight.surfaceDim,
    surfaceBright: AppColorsLight.surfaceBright,
    surfaceContainerLowest: AppColorsLight.surfaceContainerLowest,
    surfaceContainerLow: AppColorsLight.surfaceContainerLow,
    surfaceContainer: AppColorsLight.surfaceContainer,
    surfaceContainerHigh: AppColorsLight.surfaceContainerHigh,
    surfaceContainerHighest: AppColorsLight.surfaceContainerHighest,
    outline: AppColorsLight.outline,
    outlineVariant: AppColorsLight.outlineVariant,
    inverseSurface: AppColorsLight.inverseSurface,
    onInverseSurface: AppColorsLight.onInverseSurface,
    inversePrimary: AppColorsLight.inversePrimary,
    shadow: AppColorsLight.shadow,
    scrim: AppColorsLight.scrim,
    surfaceTint: AppColorsLight.primary,
  );

  static const ColorScheme _darkScheme = ColorScheme(
    brightness: Brightness.dark,
    primary: AppColorsDark.primary,
    onPrimary: AppColorsDark.onPrimary,
    primaryContainer: AppColorsDark.primaryContainer,
    onPrimaryContainer: AppColorsDark.onPrimaryContainer,
    secondary: AppColorsDark.secondary,
    onSecondary: AppColorsDark.onSecondary,
    secondaryContainer: AppColorsDark.secondaryContainer,
    onSecondaryContainer: AppColorsDark.onSecondaryContainer,
    tertiary: AppColorsDark.tertiary,
    onTertiary: AppColorsDark.onTertiary,
    tertiaryContainer: AppColorsDark.tertiaryContainer,
    onTertiaryContainer: AppColorsDark.onTertiaryContainer,
    error: AppColorsDark.error,
    onError: AppColorsDark.onError,
    errorContainer: AppColorsDark.errorContainer,
    onErrorContainer: AppColorsDark.onErrorContainer,
    surface: AppColorsDark.surface,
    onSurface: AppColorsDark.onSurface,
    onSurfaceVariant: AppColorsDark.onSurfaceVariant,
    surfaceDim: AppColorsDark.surfaceDim,
    surfaceBright: AppColorsDark.surfaceBright,
    surfaceContainerLowest: AppColorsDark.surfaceContainerLowest,
    surfaceContainerLow: AppColorsDark.surfaceContainerLow,
    surfaceContainer: AppColorsDark.surfaceContainer,
    surfaceContainerHigh: AppColorsDark.surfaceContainerHigh,
    surfaceContainerHighest: AppColorsDark.surfaceContainerHighest,
    outline: AppColorsDark.outline,
    outlineVariant: AppColorsDark.outlineVariant,
    inverseSurface: AppColorsDark.inverseSurface,
    onInverseSurface: AppColorsDark.onInverseSurface,
    inversePrimary: AppColorsDark.inversePrimary,
    shadow: AppColorsDark.shadow,
    scrim: AppColorsDark.scrim,
    surfaceTint: AppColorsDark.primary,
  );

  static TextTheme _textTheme(ColorScheme cs) {
    TextStyle display(double size, double height, FontWeight weight) =>
        TextStyle(
          fontFamily: AppTypography.displayFamily,
          fontFamilyFallback: AppTypography.fallback,
          fontSize: size,
          height: height / size,
          fontWeight: weight,
          letterSpacing: 0,
          color: cs.onSurface,
        );
    TextStyle body(
      double size,
      double height,
      FontWeight weight, {
      double letterSpacing = 0,
      Color? color,
    }) => TextStyle(
      fontFamily: AppTypography.bodyFamily,
      fontFamilyFallback: AppTypography.fallback,
      fontSize: size,
      height: height / size,
      fontWeight: weight,
      letterSpacing: letterSpacing,
      color: color ?? cs.onSurface,
    );

    return TextTheme(
      // Barlow Condensed is narrow, so display sizes run a step larger.
      displayLarge: display(56, 60, FontWeight.w800),
      displayMedium: display(46, 50, FontWeight.w800),
      displaySmall: display(36, 40, FontWeight.w700),
      headlineLarge: display(32, 36, FontWeight.w700),
      headlineMedium: display(28, 32, FontWeight.w700),
      headlineSmall: display(24, 28, FontWeight.w700),
      titleLarge: display(23, 28, FontWeight.w700),
      // List titles stay in the hyperlegible body face for small sizes.
      titleMedium: body(16, 22, FontWeight.w700),
      titleSmall: body(14, 20, FontWeight.w700),
      bodyLarge: body(16, 24, FontWeight.w400),
      bodyMedium: body(14, 20, FontWeight.w400),
      bodySmall: body(12, 16, FontWeight.w400, color: cs.onSurfaceVariant),
      labelLarge: body(15, 20, FontWeight.w600, letterSpacing: 0.1),
      labelMedium: body(13, 16, FontWeight.w600, letterSpacing: 0.2),
      labelSmall: body(12, 16, FontWeight.w600, letterSpacing: 0.2),
    );
  }

  static ThemeData _build(ColorScheme cs, AppSemanticColors semantic) {
    final TextTheme text = _textTheme(cs);

    OutlineInputBorder fieldBorder(Color color, [double width = 1]) =>
        OutlineInputBorder(
          borderRadius: AppRadii.field,
          borderSide: BorderSide(color: color, width: width),
        );

    return ThemeData(
      useMaterial3: true,
      colorScheme: cs,
      brightness: cs.brightness,
      textTheme: text,
      fontFamily: AppTypography.bodyFamily,
      fontFamilyFallback: AppTypography.fallback,
      scaffoldBackgroundColor: cs.surface,
      canvasColor: cs.surface,
      visualDensity: VisualDensity.standard,
      materialTapTargetSize: MaterialTapTargetSize.padded,
      splashFactory: InkSparkle.splashFactory,
      extensions: <ThemeExtension<dynamic>>[semantic],
      appBarTheme: AppBarThemeData(
        backgroundColor: cs.surface,
        foregroundColor: cs.onSurface,
        surfaceTintColor: Colors.transparent,
        elevation: AppElevation.level0,
        scrolledUnderElevation: AppElevation.level2,
        centerTitle: false,
        titleTextStyle: text.titleLarge,
      ),
      navigationBarTheme: NavigationBarThemeData(
        height: AppSizes.navBarHeight,
        backgroundColor: cs.surfaceContainer,
        surfaceTintColor: Colors.transparent,
        elevation: AppElevation.level2,
        indicatorColor: cs.primaryContainer,
        indicatorShape: const StadiumBorder(),
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        iconTheme: WidgetStateProperty.resolveWith(
          (Set<WidgetState> s) => IconThemeData(
            size: AppSizes.iconMd,
            color: s.contains(WidgetState.selected)
                ? cs.onPrimaryContainer
                : cs.onSurfaceVariant,
          ),
        ),
        labelTextStyle: WidgetStateProperty.resolveWith(
          (Set<WidgetState> s) => text.labelMedium!.copyWith(
            color: s.contains(WidgetState.selected)
                ? cs.onSurface
                : cs.onSurfaceVariant,
            fontWeight: s.contains(WidgetState.selected)
                ? FontWeight.w700
                : FontWeight.w600,
          ),
        ),
      ),
      cardTheme: CardThemeData(
        color: cs.surfaceContainerLowest,
        surfaceTintColor: Colors.transparent,
        elevation: AppElevation.level0,
        margin: EdgeInsets.zero,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: AppRadii.card,
          side: BorderSide(color: cs.outlineVariant),
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: cs.surfaceContainerLow,
        selectedColor: cs.primaryContainer,
        disabledColor: cs.onSurface.withValues(alpha: 0.12),
        checkmarkColor: cs.onPrimaryContainer,
        labelStyle: text.labelLarge!.copyWith(color: cs.onSurface),
        secondaryLabelStyle: text.labelLarge!.copyWith(
          color: cs.onPrimaryContainer,
        ),
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: AppSpacing.sm,
        ),
        labelPadding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
        side: WidgetStateBorderSide.resolveWith(
          (Set<WidgetState> s) => s.contains(WidgetState.selected)
              ? BorderSide(color: cs.primary, width: 1.5)
              : BorderSide(color: cs.outline),
        ),
        shape: const RoundedRectangleBorder(borderRadius: AppRadii.chip),
        iconTheme: IconThemeData(size: 18, color: cs.onSurfaceVariant),
        showCheckmark: true,
      ),
      // Selection is always primary (chips, switches, segments): the
      // default secondaryContainer read as an unrelated pink here.
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: SegmentedButton.styleFrom(
          selectedBackgroundColor: cs.primaryContainer,
          selectedForegroundColor: cs.onPrimaryContainer,
          side: BorderSide(color: cs.outline),
          textStyle: text.labelLarge,
          minimumSize: const Size(0, AppSizes.minTouchTarget),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: cs.primary,
          foregroundColor: cs.onPrimary,
          disabledBackgroundColor: cs.onSurface.withValues(alpha: 0.12),
          disabledForegroundColor: cs.onSurface.withValues(alpha: 0.50),
          minimumSize: const Size(64, AppSizes.buttonHeight),
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.xl,
            vertical: AppSpacing.sm,
          ),
          textStyle: text.labelLarge,
          shape: const StadiumBorder(),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: cs.primary,
          minimumSize: const Size(64, AppSizes.buttonHeight),
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.xl,
            vertical: AppSpacing.sm,
          ),
          textStyle: text.labelLarge,
          side: BorderSide(color: cs.outline),
          shape: const StadiumBorder(),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: cs.primary,
          minimumSize: const Size(
            AppSizes.minTouchTarget,
            AppSizes.minTouchTarget,
          ),
          textStyle: text.labelLarge,
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(
          minimumSize: const Size(
            AppSizes.minTouchTarget,
            AppSizes.minTouchTarget,
          ),
          iconSize: AppSizes.iconMd,
        ),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: cs.primary,
        foregroundColor: cs.onPrimary,
        elevation: AppElevation.level3,
        focusElevation: AppElevation.level3,
        hoverElevation: AppElevation.level4,
        highlightElevation: AppElevation.level2,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(AppRadii.lg)),
        ),
        extendedTextStyle: text.labelLarge,
        extendedPadding: const EdgeInsets.symmetric(horizontal: AppSpacing.xl),
      ),
      inputDecorationTheme: InputDecorationThemeData(
        filled: true,
        fillColor: cs.surfaceContainerLowest,
        isDense: false,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.lg,
          vertical: AppSpacing.lg,
        ),
        hintStyle: text.bodyLarge!.copyWith(color: cs.onSurfaceVariant),
        labelStyle: text.bodyLarge!.copyWith(color: cs.onSurfaceVariant),
        floatingLabelStyle: text.bodyMedium!.copyWith(color: cs.primary),
        helperStyle: text.bodySmall,
        counterStyle: Numerals.style(text.bodySmall!),
        errorStyle: text.bodySmall!.copyWith(color: cs.error),
        prefixIconColor: cs.onSurfaceVariant,
        suffixIconColor: cs.onSurfaceVariant,
        border: fieldBorder(cs.outline),
        enabledBorder: fieldBorder(cs.outline),
        focusedBorder: fieldBorder(cs.primary, 2),
        errorBorder: fieldBorder(cs.error),
        focusedErrorBorder: fieldBorder(cs.error, 2),
        disabledBorder: fieldBorder(cs.onSurface.withValues(alpha: 0.12)),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: cs.surfaceContainerLow,
        modalBackgroundColor: cs.surfaceContainerLow,
        surfaceTintColor: Colors.transparent,
        elevation: AppElevation.level1,
        modalElevation: AppElevation.level1,
        modalBarrierColor: cs.scrim.withValues(alpha: 0.40),
        shape: const RoundedRectangleBorder(borderRadius: AppRadii.sheet),
        showDragHandle: true,
        dragHandleColor: cs.onSurfaceVariant,
        dragHandleSize: const Size(32, 4),
        clipBehavior: Clip.antiAlias,
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: cs.inverseSurface,
        contentTextStyle: text.bodyMedium!.copyWith(color: cs.onInverseSurface),
        actionTextColor: cs.inversePrimary,
        closeIconColor: cs.onInverseSurface,
        elevation: AppElevation.level3,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(AppRadii.md)),
        ),
        insetPadding: const EdgeInsets.fromLTRB(
          AppSpacing.gutter,
          0,
          AppSpacing.gutter,
          AppSpacing.lg,
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: cs.surfaceContainerHigh,
        surfaceTintColor: Colors.transparent,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(AppRadii.xl)),
        ),
        titleTextStyle: text.headlineSmall,
        contentTextStyle: text.bodyMedium!.copyWith(color: cs.onSurfaceVariant),
      ),
      listTileTheme: ListTileThemeData(
        minVerticalPadding: AppSpacing.md,
        minTileHeight: 56,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.gutter,
        ),
        iconColor: cs.onSurfaceVariant,
        titleTextStyle: text.bodyLarge,
        subtitleTextStyle: text.bodyMedium!.copyWith(
          color: cs.onSurfaceVariant,
        ),
      ),
      switchTheme: SwitchThemeData(
        thumbIcon: WidgetStateProperty.resolveWith(
          (Set<WidgetState> s) => s.contains(WidgetState.selected)
              ? const Icon(Icons.check, size: 16)
              : const Icon(Icons.close, size: 16),
        ),
      ),
      dividerTheme: DividerThemeData(
        color: cs.outlineVariant,
        thickness: 1,
        space: 1,
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: cs.primary,
        linearTrackColor: cs.primaryContainer,
        circularTrackColor: cs.primaryContainer,
      ),
      badgeTheme: BadgeThemeData(
        backgroundColor: cs.secondary,
        textColor: cs.onSecondary,
      ),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(
          color: cs.inverseSurface,
          borderRadius: const BorderRadius.all(Radius.circular(AppRadii.sm)),
        ),
        textStyle: text.bodySmall!.copyWith(color: cs.onInverseSurface),
      ),
    );
  }
}

/// Extra semantic colors not covered by [ColorScheme]. Access with
/// `AppSemanticColors.of(context)`.
@immutable
class AppSemanticColors extends ThemeExtension<AppSemanticColors> {
  const AppSemanticColors({
    required this.success,
    required this.onSuccess,
    required this.successContainer,
    required this.onSuccessContainer,
    required this.warning,
    required this.onWarning,
    required this.warningContainer,
    required this.onWarningContainer,
    required this.mapCasing,
    required this.heat,
  });

  final Color success;
  final Color onSuccess;
  final Color successContainer;
  final Color onSuccessContainer;
  final Color warning;
  final Color onWarning;
  final Color warningContainer;
  final Color onWarningContainer;

  /// Halo color under polylines and markers on the map.
  final Color mapCasing;

  /// Base hue for the report heat layer (combine with AppHeatColors alphas).
  final Color heat;

  static const AppSemanticColors light = AppSemanticColors(
    success: AppColorsLight.success,
    onSuccess: AppColorsLight.onSuccess,
    successContainer: AppColorsLight.successContainer,
    onSuccessContainer: AppColorsLight.onSuccessContainer,
    warning: AppColorsLight.warning,
    onWarning: AppColorsLight.onWarning,
    warningContainer: AppColorsLight.warningContainer,
    onWarningContainer: AppColorsLight.onWarningContainer,
    mapCasing: AppColorsLight.mapCasing,
    heat: AppHeatColors.base,
  );

  static const AppSemanticColors dark = AppSemanticColors(
    success: AppColorsDark.success,
    onSuccess: AppColorsDark.onSuccess,
    successContainer: AppColorsDark.successContainer,
    onSuccessContainer: AppColorsDark.onSuccessContainer,
    warning: AppColorsDark.warning,
    onWarning: AppColorsDark.onWarning,
    warningContainer: AppColorsDark.warningContainer,
    onWarningContainer: AppColorsDark.onWarningContainer,
    mapCasing: AppColorsDark.mapCasing,
    heat: AppHeatColors.base,
  );

  static AppSemanticColors of(BuildContext context) =>
      Theme.of(context).extension<AppSemanticColors>() ??
      (Theme.of(context).brightness == Brightness.dark ? dark : light);

  @override
  AppSemanticColors copyWith({
    Color? success,
    Color? onSuccess,
    Color? successContainer,
    Color? onSuccessContainer,
    Color? warning,
    Color? onWarning,
    Color? warningContainer,
    Color? onWarningContainer,
    Color? mapCasing,
    Color? heat,
  }) => AppSemanticColors(
    success: success ?? this.success,
    onSuccess: onSuccess ?? this.onSuccess,
    successContainer: successContainer ?? this.successContainer,
    onSuccessContainer: onSuccessContainer ?? this.onSuccessContainer,
    warning: warning ?? this.warning,
    onWarning: onWarning ?? this.onWarning,
    warningContainer: warningContainer ?? this.warningContainer,
    onWarningContainer: onWarningContainer ?? this.onWarningContainer,
    mapCasing: mapCasing ?? this.mapCasing,
    heat: heat ?? this.heat,
  );

  @override
  AppSemanticColors lerp(AppSemanticColors? other, double t) {
    if (other == null) return this;
    return AppSemanticColors(
      success: Color.lerp(success, other.success, t)!,
      onSuccess: Color.lerp(onSuccess, other.onSuccess, t)!,
      successContainer: Color.lerp(
        successContainer,
        other.successContainer,
        t,
      )!,
      onSuccessContainer: Color.lerp(
        onSuccessContainer,
        other.onSuccessContainer,
        t,
      )!,
      warning: Color.lerp(warning, other.warning, t)!,
      onWarning: Color.lerp(onWarning, other.onWarning, t)!,
      warningContainer: Color.lerp(
        warningContainer,
        other.warningContainer,
        t,
      )!,
      onWarningContainer: Color.lerp(
        onWarningContainer,
        other.onWarningContainer,
        t,
      )!,
      mapCasing: Color.lerp(mapCasing, other.mapCasing, t)!,
      heat: Color.lerp(heat, other.heat, t)!,
    );
  }
}

/// Visual identity of a transit mode: color + icon + label + map pattern.
///
/// Mode keys follow docs/ARCHITECTURE.md: 'metro', 'trolebus', 'ecovia',
/// 'corredor', 'bus_urbano', 'alimentador', 'interparroquial', 'walk'.
/// Unknown keys fall back to 'bus_urbano'.
@immutable
class TransitModeStyle {
  const TransitModeStyle({
    required this.mode,
    required this.color,
    required this.onColor,
    required this.icon,
    required this.label,
    required this.shortCode,
    required this.strokeWidth,
    this.dashPattern,
    this.dotted = false,
  });

  /// Canonical mode key.
  final String mode;

  /// Line / badge color for the current brightness.
  final Color color;

  /// Text/icon color placed over [color] (>= 4.5:1).
  final Color onColor;

  final IconData icon;

  /// Human label in Spanish (Ecuador), also used for TalkBack.
  final String label;

  /// One-letter code shown inside map badges next to the icon.
  final String shortCode;

  /// Polyline width in logical pixels (casing adds 2 px on each side).
  final double strokeWidth;

  /// Dash/gap segments in logical pixels; null = solid line.
  final List<double>? dashPattern;

  /// Draw as dots (walking legs).
  final bool dotted;

  bool get isWalk => mode == 'walk';

  static const List<String> modes = <String>[
    'metro',
    'trolebus',
    'ecovia',
    'corredor',
    'bus_urbano',
    'alimentador',
    'interparroquial',
    'walk',
  ];

  /// Resolves the style using the ambient theme brightness.
  static TransitModeStyle resolve(BuildContext context, String mode) =>
      of(mode, brightness: Theme.of(context).brightness);

  static TransitModeStyle of(
    String mode, {
    Brightness brightness = Brightness.light,
  }) {
    final bool dark = brightness == Brightness.dark;
    final Color on = dark
        ? AppModeColors.onModeDark
        : AppModeColors.onModeLight;
    switch (_normalize(mode)) {
      case 'metro':
        return TransitModeStyle(
          mode: 'metro',
          color: dark ? AppModeColors.metroDark : AppModeColors.metro,
          onColor: on,
          icon: Icons.subway,
          label: 'Metro',
          shortCode: 'M',
          strokeWidth: 7,
        );
      case 'trolebus':
        return TransitModeStyle(
          mode: 'trolebus',
          color: dark ? AppModeColors.trolebusDark : AppModeColors.trolebus,
          onColor: on,
          icon: Icons.tram,
          label: 'Trolebús',
          shortCode: 'T',
          strokeWidth: 6,
        );
      case 'ecovia':
        return TransitModeStyle(
          mode: 'ecovia',
          color: dark ? AppModeColors.ecoviaDark : AppModeColors.ecovia,
          onColor: on,
          icon: Icons.eco,
          label: 'Ecovía',
          shortCode: 'E',
          strokeWidth: 6,
        );
      case 'corredor':
        return TransitModeStyle(
          mode: 'corredor',
          color: dark ? AppModeColors.corredorDark : AppModeColors.corredor,
          onColor: on,
          icon: Icons.alt_route,
          label: 'Corredor',
          shortCode: 'C',
          strokeWidth: 6,
          dashPattern: const <double>[14, 6],
        );
      case 'alimentador':
        return TransitModeStyle(
          mode: 'alimentador',
          color: dark
              ? AppModeColors.alimentadorDark
              : AppModeColors.alimentador,
          onColor: on,
          icon: Icons.airport_shuttle,
          label: 'Alimentador',
          shortCode: 'A',
          strokeWidth: 5,
          dashPattern: const <double>[8, 6],
        );
      case 'interparroquial':
        return TransitModeStyle(
          mode: 'interparroquial',
          color: dark
              ? AppModeColors.interparroquialDark
              : AppModeColors.interparroquial,
          onColor: on,
          icon: Icons.landscape,
          label: 'Interparroquial',
          shortCode: 'I',
          strokeWidth: 5,
          dashPattern: const <double>[14, 4, 3, 4],
        );
      case 'walk':
        return TransitModeStyle(
          mode: 'walk',
          color: dark ? AppModeColors.walkDark : AppModeColors.walk,
          onColor: on,
          icon: Icons.directions_walk,
          label: 'A pie',
          shortCode: '',
          strokeWidth: 4,
          dotted: true,
        );
      case 'bus_urbano':
      default:
        return TransitModeStyle(
          mode: 'bus_urbano',
          color: dark ? AppModeColors.busUrbanoDark : AppModeColors.busUrbano,
          onColor: on,
          icon: Icons.directions_bus,
          label: 'Bus urbano',
          shortCode: 'B',
          strokeWidth: 5,
        );
    }
  }

  static String _normalize(String raw) {
    final String m = raw
        .trim()
        .toLowerCase()
        .replaceAll('é', 'e')
        .replaceAll('í', 'i')
        .replaceAll('ú', 'u')
        .replaceAll(' ', '_')
        .replaceAll('-', '_');
    switch (m) {
      case 'trole':
      case 'trolebus':
        return 'trolebus';
      case 'bus':
      case 'urbano':
      case 'bus_urbano':
        return 'bus_urbano';
      case 'walking':
      case 'pie':
      case 'a_pie':
      case 'walk':
        return 'walk';
      default:
        return m;
    }
  }
}

/// Visual identity of a community report type (1-tap chips, map markers).
///
/// Keys: 'bus_lleno', 'demora', 'desvio', 'inseguridad', 'bus_paso'.
/// Aliases such as 'lleno', 'crowded', 'delay', 'detour', 'unsafe',
/// 'passed' are accepted.
@immutable
class ReportTypeStyle {
  const ReportTypeStyle({
    required this.type,
    required this.label,
    required this.icon,
    required this.color,
    required this.container,
    required this.onContainer,
  });

  final String type;
  final String label;
  final IconData icon;

  /// Accent for icons / map markers (>= 3:1 on surface).
  final Color color;

  /// Chip background and its text color (>= 4.5:1).
  final Color container;
  final Color onContainer;

  static const List<String> types = <String>[
    'bus_lleno',
    'demora',
    'desvio',
    'inseguridad',
    'bus_paso',
    'no_pasa',
    'trafico',
    'accidente',
    'via_cerrada',
  ];

  static ReportTypeStyle resolve(BuildContext context, String type) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    final AppSemanticColors sem = AppSemanticColors.of(context);
    switch (_normalize(type)) {
      case 'bus_lleno':
        return ReportTypeStyle(
          type: 'bus_lleno',
          label: 'Bus lleno',
          icon: Icons.groups,
          color: sem.warning,
          container: sem.warningContainer,
          onContainer: sem.onWarningContainer,
        );
      case 'demora':
        return ReportTypeStyle(
          type: 'demora',
          label: 'Demora',
          icon: Icons.hourglass_bottom,
          color: cs.secondary,
          container: cs.secondaryContainer,
          onContainer: cs.onSecondaryContainer,
        );
      case 'desvio':
        return ReportTypeStyle(
          type: 'desvio',
          label: 'Desvío',
          icon: Icons.fork_right,
          color: cs.primary,
          container: cs.primaryContainer,
          onContainer: cs.onPrimaryContainer,
        );
      case 'inseguridad':
        return ReportTypeStyle(
          type: 'inseguridad',
          label: 'Inseguridad',
          icon: Icons.shield_outlined,
          color: cs.error,
          container: cs.errorContainer,
          onContainer: cs.onErrorContainer,
        );
      case 'no_pasa':
        return ReportTypeStyle(
          type: 'no_pasa',
          label: 'No pasa',
          icon: Icons.departure_board,
          color: cs.error,
          container: cs.errorContainer,
          onContainer: cs.onErrorContainer,
        );
      case 'trafico':
        return ReportTypeStyle(
          type: 'trafico',
          label: 'Tráfico pesado',
          icon: Icons.traffic,
          color: sem.warning,
          container: sem.warningContainer,
          onContainer: sem.onWarningContainer,
        );
      case 'accidente':
        return ReportTypeStyle(
          type: 'accidente',
          label: 'Accidente',
          icon: Icons.car_crash,
          color: cs.error,
          container: cs.errorContainer,
          onContainer: cs.onErrorContainer,
        );
      case 'via_cerrada':
        return ReportTypeStyle(
          type: 'via_cerrada',
          label: 'Vía cerrada',
          icon: Icons.do_not_disturb_on,
          color: cs.secondary,
          container: cs.secondaryContainer,
          onContainer: cs.onSecondaryContainer,
        );
      case 'bus_paso':
      default:
        return ReportTypeStyle(
          type: 'bus_paso',
          label: 'Bus pasó',
          icon: Icons.where_to_vote,
          color: sem.success,
          container: sem.successContainer,
          onContainer: sem.onSuccessContainer,
        );
    }
  }

  static String _normalize(String raw) {
    final String m = raw
        .trim()
        .toLowerCase()
        .replaceAll('í', 'i')
        .replaceAll('ó', 'o')
        .replaceAll(' ', '_');
    switch (m) {
      case 'lleno':
      case 'crowded':
      case 'full':
      case 'bus_lleno':
        return 'bus_lleno';
      case 'delay':
      case 'demora':
        return 'demora';
      case 'detour':
      case 'desvio':
        return 'desvio';
      case 'unsafe':
      case 'insecurity':
      case 'inseguro':
      case 'inseguridad':
        return 'inseguridad';
      case 'passed':
      case 'paso':
      case 'bus_passed':
      case 'bus_paso':
        return 'bus_paso';
      case 'traffic':
      case 'trafico_pesado':
      case 'trafico':
        return 'trafico';
      case 'crash':
      case 'accident':
      case 'accidente':
        return 'accidente';
      case 'closed':
      case 'cierre':
      case 'via_cerrada':
        return 'via_cerrada';
      default:
        return m;
    }
  }
}
