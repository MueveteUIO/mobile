// Design tokens for MuéveteUIO.
//
// Source of truth: DESIGN.md. Every text/background pair below was
// checked for WCAG 2.2 contrast (>= 4.5:1 for text, >= 3:1 for non-text UI
// and map polylines). Do not hardcode hex values in widgets: read them from
// `Theme.of(context).colorScheme`, `AppSemanticColors` (theme extension in
// app_theme.dart) or `TransitModeStyle`.
import 'package:flutter/material.dart';

/// Brand + Material 3 role colors, light theme.
///
/// Concept "Quito 2026": the city brand (2025) keeps the flag colors, so
/// azul bandera (primary) and rojo bandera (secondary, used for reports and
/// alerts), with sol equinoccial (tertiary, the brand's sun) over cool "cal"
/// neutrals; the dark theme is andesita, the volcanic stone of the
/// Centro Histórico.
abstract final class AppColorsLight {
  // Primary: Azul bandera de Quito
  static const Color primary = Color(0xFF1C4396); // 9.16:1 vs onPrimary
  static const Color onPrimary = Color(0xFFFFFFFF); // 9.16:1
  static const Color primaryContainer = Color(0xFFDCE4FA);
  static const Color onPrimaryContainer = Color(0xFF0A1E4F); // 12.60:1

  // Secondary: Rojo bandera (CTA "Reportar", alerts of the community)
  static const Color secondary = Color(0xFFB5141B); // 6.82:1
  static const Color onSecondary = Color(0xFFFFFFFF); // 6.82:1
  static const Color secondaryContainer = Color(0xFFFFDAD5);
  static const Color onSecondaryContainer = Color(0xFF410003); // 13.25:1

  // Tertiary: Sol equinoccial (reduced fare, highlights, badges)
  static const Color tertiary = Color(0xFF7A5800); // 6.51:1
  static const Color onTertiary = Color(0xFFFFFFFF); // 6.51:1
  static const Color tertiaryContainer = Color(0xFFFFD66B);
  static const Color onTertiaryContainer = Color(0xFF261A00); // 12.26:1

  static const Color error = Color(0xFFB3261E); // 6.54:1
  static const Color onError = Color(0xFFFFFFFF); // 6.54:1
  static const Color errorContainer = Color(0xFFF9DEDC);
  static const Color onErrorContainer = Color(0xFF410E0B); // 12.77:1

  // Neutrals: Cal y andesita
  static const Color surface = Color(0xFFF7F8FB);
  static const Color onSurface = Color(0xFF191C22); // 16.07:1
  static const Color onSurfaceVariant = Color(0xFF434750); // 8.77:1
  static const Color surfaceContainerLowest = Color(0xFFFFFFFF);
  static const Color surfaceContainerLow = Color(0xFFF1F3F7);
  static const Color surfaceContainer = Color(0xFFEBEEF3);
  static const Color surfaceContainerHigh = Color(0xFFE5E8EE);
  static const Color surfaceContainerHighest = Color(0xFFDFE2E9);
  static const Color surfaceDim = Color(0xFFD8DCE3);
  static const Color surfaceBright = Color(0xFFF7F8FB);
  static const Color outline = Color(0xFF73767E); // 4.28:1 (non-text)
  static const Color outlineVariant = Color(0xFFC5C6CC); // decorative only
  static const Color inverseSurface = Color(0xFF2B2F38);
  static const Color onInverseSurface = Color(0xFFF2F0F4); // 11.84:1
  static const Color inversePrimary = Color(0xFFB3C5FF); // 7.88:1 on inverse
  static const Color shadow = Color(0xFF000000);
  static const Color scrim = Color(0xFF000000);

  // Extended semantic roles
  static const Color success = Color(0xFF1D7A36); // 5.40:1
  static const Color onSuccess = Color(0xFFFFFFFF); // 5.40:1
  static const Color successContainer = Color(0xFFC8EFCF);
  static const Color onSuccessContainer = Color(0xFF00210B); // 13.66:1
  static const Color warning = Color(0xFF7D5300); // 6.75:1
  static const Color onWarning = Color(0xFFFFFFFF); // 6.75:1
  static const Color warningContainer = Color(0xFFFFDEA6);
  static const Color onWarningContainer = Color(0xFF281800); // 13.31:1

  /// Halo drawn under polylines/markers on the light map (OSM).
  static const Color mapCasing = Color(0xFFFFFFFF);

  /// Approximate light basemap color used for contrast checks.
  static const Color mapBackground = Color(0xFFF2EFE9);
}

/// Brand + Material 3 role colors, dark theme ("noche andina").
abstract final class AppColorsDark {
  static const Color primary = Color(0xFFB3C5FF); // 7.87:1
  static const Color onPrimary = Color(0xFF0A2A6E); // 7.87:1
  static const Color primaryContainer = Color(0xFF1F3F8F);
  static const Color onPrimaryContainer = Color(0xFFDCE4FA); // 7.63:1

  static const Color secondary = Color(0xFFFFB3AC); // 7.72:1
  static const Color onSecondary = Color(0xFF680008); // 7.72:1
  static const Color secondaryContainer = Color(0xFF93000F);
  static const Color onSecondaryContainer = Color(0xFFFFDAD6); // 7.23:1

  static const Color tertiary = Color(0xFFF7C548); // 8.14:1
  static const Color onTertiary = Color(0xFF3F2E00); // 8.14:1
  static const Color tertiaryContainer = Color(0xFF5B4300);
  static const Color onTertiaryContainer = Color(0xFFFFDF93); // 7.22:1

  static const Color error = Color(0xFFFFB4AB); // 7.72:1
  static const Color onError = Color(0xFF690005); // 7.72:1
  static const Color errorContainer = Color(0xFF93000A);
  static const Color onErrorContainer = Color(0xFFFFDAD6); // 7.24:1

  static const Color surface = Color(0xFF12151C);
  static const Color onSurface = Color(0xFFE2E4EC); // 14.39:1
  static const Color onSurfaceVariant = Color(0xFFC5C6CD); // 10.73:1
  static const Color surfaceContainerLowest = Color(0xFF0D1016);
  static const Color surfaceContainerLow = Color(0xFF1A1D25);
  static const Color surfaceContainer = Color(0xFF1E222A);
  static const Color surfaceContainerHigh = Color(0xFF282C35);
  static const Color surfaceContainerHighest = Color(0xFF333740);
  static const Color surfaceDim = Color(0xFF12151C);
  static const Color surfaceBright = Color(0xFF383C46);
  static const Color outline = Color(0xFF8F9098); // 5.75:1 (non-text)
  static const Color outlineVariant = Color(0xFF45474D);
  static const Color inverseSurface = Color(0xFFE3E2E6);
  static const Color onInverseSurface = Color(0xFF2F3033); // 10.23:1
  static const Color inversePrimary = Color(0xFF1C4396); // 7.10:1 on inverse
  static const Color shadow = Color(0xFF000000);
  static const Color scrim = Color(0xFF000000);

  static const Color success = Color(0xFF8DD89C); // 7.79:1
  static const Color onSuccess = Color(0xFF003916); // 7.79:1
  static const Color successContainer = Color(0xFF005322);
  static const Color onSuccessContainer = Color(0xFFC8EFCF); // 7.39:1
  static const Color warning = Color(0xFFF5BD5C); // 7.70:1
  static const Color onWarning = Color(0xFF432C00); // 7.70:1
  static const Color warningContainer = Color(0xFF5F4100);
  static const Color onWarningContainer = Color(0xFFFFDEA6); // 7.25:1

  static const Color mapCasing = Color(0xFF0C0F12);

  /// Approximate dark basemap color (OSM with dark filter) for contrast checks.
  static const Color mapBackground = Color(0xFF262626);
}

/// Transit mode colors. Every color has >= 3:1 against the basemap and the
/// app surface, and its `on*` label color has >= 4.5:1. Never rely on the
/// color alone: always pair it with `TransitModeStyle.icon`, the short code
/// and the polyline pattern.
/// The mark and what is drawn around it: the same by day and by night
/// (docs/brand/README.md).
abstract final class AppBrandColors {
  static const Color blue = AppColorsLight.primary;
  static const Color route = Color(0xFFFFFFFF);
  static const Color stop = AppColorsLight.secondary;
  static const Color sun = AppColorsLight.tertiaryContainer;
  static const Color onSun = AppColorsLight.onTertiaryContainer;

  /// Second voice over [blue]: 7.2:1.
  static const Color soft = AppColorsLight.primaryContainer;

  /// Quieter than [blue], for what is off.
  static const Color deep = Color(0xFF12306F);
}

/// One colour for each kind of transport, by day and by night.
///
/// Chosen together, not one by one: of the 21 pairs, the closest still differ
/// by 7 (ΔE OKLab) for whoever does not see red, green or blue, and a sign's
/// text reads over all of them (4.7:1 or more). Even so no line is told apart
/// by its colour alone: it carries its sign, and what moves the city is wider.
abstract final class AppModeColors {
  // Light
  static const Color metro = Color(0xFFB30338);
  static const Color trolebus = Color(0xFF0D52B3);
  static const Color ecovia = Color(0xFF085C19);
  static const Color corredor = Color(0xFF6B015F);
  static const Color busUrbano = Color(0xFFAC6122);
  static const Color alimentador = Color(0xFF087F8B);
  static const Color interparroquial = Color(0xFF432B1D);
  static const Color walk = Color(0xFF5B6470);

  /// The ways not chosen, behind the one that is: 3.2:1 on the map by day and
  /// 3.5:1 over its streets by night, so one gray serves both.
  static const Color notChosen = Color(0xFF7C8592);

  /// Label color over every light mode color (white).
  static const Color onModeLight = Color(0xFFFFFFFF);

  // Dark
  static const Color metroDark = Color(0xFFF4666F);
  static const Color trolebusDark = Color(0xFF5792F2);
  static const Color ecoviaDark = Color(0xFF57EC93);
  static const Color corredorDark = Color(0xFFF7A0F2);
  static const Color busUrbanoDark = Color(0xFFEDA126);
  static const Color alimentadorDark = Color(0xFF46BABD);
  static const Color interparroquialDark = Color(0xFFF1E1D2);
  static const Color walkDark = Color(0xFFAEB6C2);

  /// Label color over every dark mode color.
  static const Color onModeDark = Color(0xFF111417);
}

/// Community report heat layer: a single hue (teja) whose opacity and radius
/// grow with density, so it reads without hue discrimination.
abstract final class AppHeatColors {
  static const Color base = Color(0xFFE4572E);
  static const double alphaLow = 0.22;
  static const double alphaMid = 0.40;
  static const double alphaHigh = 0.60;
}

/// 4 dp base grid.
abstract final class AppSpacing {
  static const double xxs = 2;
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 24;
  static const double xxl = 32;
  static const double xxxl = 48;

  /// Horizontal screen gutter on phones (360 dp baseline).
  static const double gutter = 16;

  /// Gutter for widths >= 600 dp.
  static const double gutterWide = 24;

  /// Minimum gap between adjacent touch targets.
  static const double touchGap = 8;
}

abstract final class AppRadii {
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 28;
  static const double full = 999;

  static const BorderRadius chip = BorderRadius.all(Radius.circular(sm));
  static const BorderRadius card = BorderRadius.all(Radius.circular(lg));
  static const BorderRadius field = BorderRadius.all(Radius.circular(md));
  static const BorderRadius pill = BorderRadius.all(Radius.circular(full));
  static const BorderRadius sheet = BorderRadius.vertical(
    top: Radius.circular(xl),
  );
}

/// Material 3 elevation levels in dp. Flat-first: prefer tonal surfaces.
abstract final class AppElevation {
  static const double level0 = 0;
  static const double level1 = 1;
  static const double level2 = 3;
  static const double level3 = 6;
  static const double level4 = 8;
}

abstract final class AppSizes {
  /// Minimum touch target (Android): 48 x 48 dp.
  static const double minTouchTarget = 48;
  static const double iconSm = 16;
  static const double iconMd = 24;
  static const double iconLg = 32;
  static const double searchBarHeight = 56;
  static const double buttonHeight = 52;
  static const double navBarHeight = 72;
  static const double reportChipHeight = 48;
  static const double modeBadgeHeight = 24;
  static const double stopMarker = 14;
  static const double userMarker = 20;
  static const double fab = 56;

  /// Sheet snap points (fraction of available height).
  static const double sheetPeek = 0.27;
  static const double sheetHalf = 0.50;
  static const double sheetFull = 0.92;
}

/// Motion tokens. Always resolve through [AppMotion.of] so that the
/// system "remove animations" setting turns motion into instant changes.
abstract final class AppDurations {
  static const Duration tap = Duration(milliseconds: 100);
  static const Duration fast = Duration(milliseconds: 150);
  static const Duration medium = Duration(milliseconds: 250);
  static const Duration sheet = Duration(milliseconds: 300);
  static const Duration slow = Duration(milliseconds: 400);
  static const Duration routeDraw = Duration(milliseconds: 1200);
  static const Duration routeStagger = Duration(milliseconds: 150);
  static const Duration markerPulse = Duration(milliseconds: 1600);
  static const Duration snackBar = Duration(seconds: 4);
  static const Duration undoWindow = Duration(seconds: 5);
}

abstract final class AppCurves {
  static const Curve standard = Curves.easeInOutCubicEmphasized;
  static const Curve enter = Curves.easeOutCubic;
  static const Curve exit = Curves.easeInCubic;
  static const Curve routeDraw = Curves.easeInOutCubic;
}

abstract final class AppMotion {
  /// True when the user asked the OS to remove/reduce animations.
  static bool reduced(BuildContext context) =>
      MediaQuery.maybeDisableAnimationsOf(context) ?? false;

  /// Returns [Duration.zero] when motion is reduced, else [duration].
  static Duration of(BuildContext context, Duration duration) =>
      reduced(context) ? Duration.zero : duration;
}

abstract final class AppTypography {
  /// Display/heading family: Barlow Condensed (OFL, bundled in
  /// assets/fonts). Narrow like the placards on Quito buses; used for
  /// headlines, times, prices and line badges.
  static const String displayFamily = 'BarlowCondensed';

  /// Body family: Atkinson Hyperlegible (OFL, bundled). Designed by the
  /// Braille Institute so similar letters (I/l/1, O/0) never get confused,
  /// which matters when reading on a moving bus.
  static const String bodyFamily = 'AtkinsonHyperlegible';

  static const List<String> fallback = <String>['Roboto', 'sans-serif'];

  /// Use for times, prices and countdowns so digits do not jitter.
  static const List<FontFeature> tabular = <FontFeature>[
    FontFeature.tabularFigures(),
  ];
}
