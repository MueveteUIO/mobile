import 'package:flutter/material.dart';

import '../../data/models/models.dart';
import '../theme/app_theme.dart';
import '../theme/app_tokens.dart';
import 'formatters.dart';
import 'num_text.dart';

/// [TransitMode] → design-system style.
extension TransitModeUi on TransitMode {
  /// Key for [TransitModeStyle] (unknown modes fall back to bus).
  String get styleKey => this == TransitMode.other ? 'bus_urbano' : key;

  /// Resolves the style for the ambient brightness.
  TransitModeStyle style(BuildContext context) =>
      TransitModeStyle.resolve(context, styleKey);
}

/// Non-interactive capsule: mode color + icon + line code (DESIGN.md › The Never Alone Rule).
class ModeBadge extends StatelessWidget {
  const ModeBadge({
    super.key,
    required this.mode,
    this.code,
    this.walk = false,
    this.semanticsLabel,
  });

  /// Badge for a line.
  factory ModeBadge.line(TransitLine line, {Key? key}) => ModeBadge(
    key: key,
    mode: line.mode,
    code: line.signLabel,
    semanticsLabel: line.displayName,
  );

  final TransitMode mode;
  final String? code;

  /// Render as walking badge instead of [mode].
  final bool walk;
  final String? semanticsLabel;

  @override
  Widget build(BuildContext context) {
    final style = walk
        ? TransitModeStyle.resolve(context, 'walk')
        : mode.style(context);
    final label = code ?? style.shortCode;
    // Placard face: condensed, bold, like the name on the bus windshield.
    const text = TextStyle(
      fontFamily: AppTypography.displayFamily,
      fontFamilyFallback: AppTypography.fallback,
      fontSize: 16,
      height: 1.1,
      fontWeight: FontWeight.w700,
      letterSpacing: 0.2,
    );
    return Semantics(
      label:
          semanticsLabel ??
          (walk
              ? 'A pie ${code ?? ''}'.trim()
              : '${style.label}, línea ${code ?? ''}'.trim()),
      excludeSemantics: true,
      child: Container(
        constraints: const BoxConstraints(minHeight: AppSizes.modeBadgeHeight),
        padding: const EdgeInsets.fromLTRB(6, 2, 9, 2),
        decoration: BoxDecoration(
          color: style.color,
          borderRadius: BorderRadius.circular(7),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(style.icon, size: AppSizes.iconSm, color: style.onColor),
            if (label.isNotEmpty) ...[
              const SizedBox(width: 4),
              Flexible(
                child: Text(
                  label,
                  style: text.copyWith(color: style.onColor),
                  // A long name needs both: cut short it is no longer the one
                  // on the windshield.
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// A bus by its whole name: the placard with the company and, beside it, from
/// where to where. [others]: how many more take the rider the same way.
class RideName extends StatelessWidget {
  const RideName(this.line, {super.key, this.others = 0});

  final TransitLine line;
  final int others;

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    return Semantics(
      label: [
        line.displayName,
        if (others > 0) 'o ${Fmt.plural(others, 'bus', 'buses')} más',
      ].join(' '),
      excludeSemantics: true,
      child: Wrap(
        spacing: AppSpacing.sm,
        runSpacing: AppSpacing.xs,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          ModeBadge.line(line),
          if (line.sign case final sign?) NumText(sign, style: tt.bodyLarge!),
          if (others > 0)
            NumText(
              'o $others más',
              style: tt.bodyMedium!.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
        ],
      ),
    );
  }
}

/// Circle with the mode icon (timeline, lists).
class ModeIconCircle extends StatelessWidget {
  const ModeIconCircle({super.key, required this.style, this.size = 32});

  final TransitModeStyle style;
  final double size;

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(color: style.color, shape: BoxShape.circle),
        alignment: Alignment.center,
        child: Icon(style.icon, size: size * 0.56, color: style.onColor),
      ),
    );
  }
}

/// Says that something is a guess. Only for what is out of the ordinary: on
/// nearly every line, it would tell nothing (DESIGN.md).
class ApproxDataChip extends StatelessWidget {
  const ApproxDataChip({required this.text, super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Semantics(
      label: '$text: aún no lo verificamos en campo.',
      excludeSemantics: true,
      child: Container(
        constraints: const BoxConstraints(minHeight: 24),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        decoration: BoxDecoration(
          border: Border.all(color: cs.outline),
          borderRadius: AppRadii.chip,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.info_outline, size: 16, color: cs.onSurfaceVariant),
            const SizedBox(width: 4),
            Flexible(
              child: Text(
                text,
                style: Theme.of(context).textTheme.labelMedium!
                    .copyWith(color: cs.onSurfaceVariant),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The windshield placard of a Quito bus: company name in big condensed
/// capitals over the route ("GUADALAJARA / PUEBLO BLANCO – ASAMBLEA").
/// Riders recognise buses by this sign, so line screens lead with it.
class Letrero extends StatelessWidget {
  const Letrero({
    super.key,
    required this.company,
    this.route,
    this.compact = false,
  });

  /// Big text (cooperative or system name).
  final String company;

  /// Small text under it (route ends / via).
  final String? route;

  /// Smaller variant for lists and cards.
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    // A real placard is black on white in both themes.
    const ink = Color(0xFF111111);
    return Semantics(
      label: route == null ? 'Letrero: $company' : 'Letrero: $company, $route',
      excludeSemantics: true,
      child: Container(
        width: double.infinity,
        padding: EdgeInsets.fromLTRB(
          16,
          compact ? 8 : 10,
          16,
          compact ? 8 : 12,
        ),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(compact ? 10 : 14),
          border: Border.all(
            color: dark ? const Color(0xFF8F9098) : ink,
            width: compact ? 3 : 4,
          ),
        ),
        child: Column(
          children: [
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                company.toUpperCase(),
                maxLines: 1,
                style: TextStyle(
                  fontFamily: AppTypography.displayFamily,
                  fontFamilyFallback: AppTypography.fallback,
                  fontSize: compact ? 28 : 40,
                  height: 1.0,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.5,
                  color: ink,
                ),
              ),
            ),
            if (route != null && route!.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                route!.toUpperCase(),
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: AppTypography.displayFamily,
                  fontFamilyFallback: AppTypography.fallback,
                  fontSize: compact ? 14 : 17,
                  height: 1.15,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.8,
                  color: ink,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Fixed-width leading slot so list text aligns whatever the badge code
/// length (L1, C4, E1R…).
class BadgeSlot extends StatelessWidget {
  const BadgeSlot({super.key, required this.child, this.width = 68});

  final Widget child;
  final double width;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: width,
    child: Align(alignment: AlignmentDirectional.centerStart, child: child),
  );
}
