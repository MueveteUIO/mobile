import 'package:flutter/material.dart';

import '../../../../core/theme/app_tokens.dart';
import '../../../../core/widgets/widgets.dart';
import '../../../../data/models/models.dart';
import '../../application/trip_progress.dart';
import '../../domain/routing.dart';

/// Total walking time of an itinerary.
Duration walkTime(Itinerary it) => it.legs
    .where((l) => l.type == LegType.walk)
    .fold(Duration.zero, (a, l) => a + l.duration);

/// Row of mode badges separated by chevrons ("[M L1] › [🚶3'] › [T C4]").
class ItineraryBadges extends StatelessWidget {
  const ItineraryBadges({super.key, required this.itinerary});

  final Itinerary itinerary;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final items = <Widget>[];
    final legs = itinerary.legs;
    for (var i = 0; i < legs.length; i++) {
      final l = legs[i];
      final isEdge = i == 0 || i == legs.length - 1;
      if (l.type == LegType.walk && (isEdge && !itinerary.isWalkOnly)) continue;
      if (items.isNotEmpty) {
        items.add(
          ExcludeSemantics(
            child: Icon(
              Icons.chevron_right,
              size: 16,
              color: cs.onSurfaceVariant,
            ),
          ),
        );
      }
      items.add(
        l.type == LegType.walk
            ? ModeBadge(
                mode: TransitMode.busUrbano,
                walk: true,
                code: "${Fmt.minutes(l.duration)}'",
                semanticsLabel: 'Camina ${Fmt.minutes(l.duration)} minutos',
              )
            : ModeBadge.line(l.line!),
      );
    }
    return Wrap(
      spacing: 4,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: items,
    );
  }
}

/// Result card (DESIGN.md › S3 · Resultados de rutas).
class RouteCard extends StatelessWidget {
  const RouteCard({
    super.key,
    required this.itinerary,
    required this.position,
    required this.total,
    required this.onTap,
    this.labels = const [],
    this.reducedFare = false,
    this.reportCount = 0,
  });

  final Itinerary itinerary;
  final int position;
  final int total;
  final VoidCallback onTap;
  final List<String> labels;
  final bool reducedFare;
  final int reportCount;

  String _semantics() {
    final it = itinerary;
    final lines = [for (final l in it.lines) lineLabel(l)].join(', luego ');
    return [
      'Ruta $position de $total',
      '${Fmt.minutes(it.duration)} minutos',
      Fmt.moneySpoken(it.cost),
      it.transfers == 0
          ? 'sin transbordos'
          : Fmt.plural(it.transfers, 'transbordo', 'transbordos'),
      if (lines.isNotEmpty) lines else 'sólo a pie',
      'sale a las ${Fmt.time(it.departAt)}, llega a las ${Fmt.time(it.arriveAt)}',
      ...labels,
      if (reportCount > 0) '$reportCount reportes en la ruta',
    ].join('. ');
  }

  @override
  Widget build(BuildContext context) {
    final it = itinerary;
    final tt = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final firstRide = it.rides.isEmpty ? null : it.rides.first;
    final walkMin = Fmt.minutes(walkTime(it));
    return Semantics(
      button: true,
      label: _semantics(),
      excludeSemantics: true,
      onTap: onTap,
      child: Card(
        margin: const EdgeInsets.symmetric(
          horizontal: AppSpacing.gutter,
          vertical: AppSpacing.sm / 2,
        ),
        child: InkWell(
          borderRadius: AppRadii.card,
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: AppSpacing.md,
                  runSpacing: AppSpacing.xs,
                  children: [
                    NumText(
                      '${Fmt.time(it.departAt)} → ${Fmt.time(it.arriveAt)}',
                      style: tt.titleLarge!.copyWith(
                        fontFeatures: AppTypography.tabular,
                      ),
                    ),
                    Wrap(
                      spacing: AppSpacing.md,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        NumText(
                          Fmt.duration(it.duration),
                          style: tt.titleLarge!.copyWith(
                            fontWeight: FontWeight.w700,
                            fontFeatures: AppTypography.tabular,
                          ),
                        ),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (reducedFare)
                              Icon(Icons.school, size: 18, color: cs.tertiary),
                            NumText(
                              Fmt.money(it.cost),
                              style: tt.titleMedium!.copyWith(
                                color: reducedFare ? cs.tertiary : null,
                                fontFeatures: AppTypography.tabular,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.md),
                ItineraryBadges(itinerary: it),
                const SizedBox(height: AppSpacing.sm),
                Wrap(
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.xs,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.directions_walk,
                          size: 18,
                          color: cs.onSurfaceVariant,
                        ),
                        const SizedBox(width: 4),
                        Flexible(
                          child: NumText(
                            '$walkMin min a pie · '
                            '${it.transfers == 0 ? 'sin transbordos' : Fmt.plural(it.transfers, 'transbordo', 'transbordos')}',
                            style: tt.bodyMedium!.copyWith(
                              color: cs.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (reportCount > 0)
                      _Tag(
                        text: Fmt.plural(reportCount, 'reporte', 'reportes'),
                        icon: Icons.warning_amber,
                      ),
                  ],
                ),
                if (firstRide != null) ...[
                  const SizedBox(height: AppSpacing.sm),
                  NumText(
                    'Toma ${[firstRide.line!, ...firstRide.alternatives.take(2)].map((l) => l.badgeLabel).join(' o ')} '
                    'en ${firstRide.from.name} · '
                    '${Fmt.time(firstRide.startTime.add(firstRide.wait))}',
                    style: tt.labelLarge!.copyWith(color: cs.primary),
                  ),
                ],
                if (labels.isNotEmpty || it.usesUnverifiedData) ...[
                  const SizedBox(height: AppSpacing.sm),
                  Wrap(
                    spacing: AppSpacing.sm,
                    runSpacing: AppSpacing.xs,
                    children: [
                      for (final l in labels) _Tag(text: l, tonal: true),
                      if (it.usesUnverifiedData) const ApproxDataChip(),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Tag extends StatelessWidget {
  const _Tag({required this.text, this.icon, this.tonal = false});

  final String text;
  final IconData? icon;
  final bool tonal;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final bg = tonal ? cs.secondaryContainer : cs.surfaceContainerHighest;
    final fg = tonal ? cs.onSecondaryContainer : cs.onSurface;
    return Container(
      constraints: const BoxConstraints(minHeight: 24),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(color: bg, borderRadius: AppRadii.chip),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 16, color: fg),
            const SizedBox(width: 4),
          ],
          Flexible(
            child: NumText(
              text,
              style: Theme.of(context).textTheme.labelMedium!
                  .copyWith(color: fg),
            ),
          ),
        ],
      ),
    );
  }
}
