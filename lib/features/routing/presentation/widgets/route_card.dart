import 'package:flutter/material.dart';

import '../../../../core/theme/app_tokens.dart';
import '../../../../core/widgets/widgets.dart';
import '../../../../data/models/models.dart';
import '../../domain/routing.dart';

/// Total walking time of an itinerary.
Duration walkTime(Itinerary it) => it.legs
    .where((l) => l.type == LegType.walk)
    .fold(Duration.zero, (a, l) => a + l.duration);

/// The buses that will do as well as the one of [ride], out loud.
String _orAnother(Leg ride) =>
    'o ${Fmt.plural(ride.alternatives.length, 'bus', 'buses')} más';

/// Row of mode badges separated by chevrons ("[M L1] › [🚶3'] › [T C4]"), each
/// with how many more lines take the rider the same way.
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
                semanticsLabel:
                    'Camina ${Fmt.plural(Fmt.minutes(l.duration), 'minuto', 'minutos')}',
              )
            : ModeBadge.line(l.line!),
      );
      if (l.alternatives.isNotEmpty) {
        items.add(
          NumText(
            'o ${l.alternatives.length} más',
            semanticsLabel: _orAnother(l),
            style: Theme.of(context).textTheme.bodyMedium!
                .copyWith(color: cs.onSurfaceVariant),
          ),
        );
      }
    }
    return Wrap(
      spacing: 4,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: items,
    );
  }
}

/// The buses of a trip by their whole name, one under the other: "Guadalajara"
/// has more than one route, and the sign says which.
class ItineraryRides extends StatelessWidget {
  const ItineraryRides({super.key, required this.itinerary});

  final Itinerary itinerary;

  @override
  Widget build(BuildContext context) {
    final rides = itinerary.rides.toList();
    if (rides.isEmpty) return ItineraryBadges(itinerary: itinerary);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final (i, l) in rides.indexed) ...[
          if (i > 0) const SizedBox(height: AppSpacing.sm),
          RideName(l.line!, others: l.alternatives.length),
        ],
      ],
    );
  }
}

/// Result card (DESIGN.md › S3: Resultados de rutas).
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
    this.warning,
  });

  final Itinerary itinerary;
  final int position;
  final int total;
  final VoidCallback onTap;
  final List<String> labels;
  final bool reducedFare;
  final int reportCount;

  /// Why this route may not work right now.
  final String? warning;

  String _semantics() {
    final it = itinerary;
    final lines = [
      for (final l in it.rides)
        [
          l.line!.displayName,
          if (l.alternatives.isNotEmpty) _orAnother(l),
        ].join(' '),
    ].join(', luego ');
    return [
      'Ruta $position de $total',
      Fmt.plural(Fmt.minutes(it.duration), 'minuto', 'minutos'),
      Fmt.moneySpoken(it.cost),
      it.transfers == 0
          ? 'sin transbordos'
          : Fmt.plural(it.transfers, 'transbordo', 'transbordos'),
      if (lines.isNotEmpty) lines else 'sólo a pie',
      'sale a las ${Fmt.time(it.departAt)}, llega a las ${Fmt.eta(it.arriveAt)}',
      ?warning,
      if (it.weakLine != null) 'línea sin confirmar',
      ...labels,
      if (reportCount > 0)
        '${Fmt.plural(reportCount, 'reporte', 'reportes')} en la ruta',
    ].join('. ');
  }

  @override
  Widget build(BuildContext context) {
    final it = itinerary;
    final tt = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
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
                // What decides a trip, in this order: how long, how much.
                Row(
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    Expanded(
                      child: NumText(
                        Fmt.duration(it.duration),
                        style: tt.headlineMedium!.copyWith(
                          fontFeatures: AppTypography.tabular,
                        ),
                      ),
                    ),
                    NumText(
                      it.isWalkOnly ? 'Gratis' : Fmt.money(it.cost),
                      style: tt.titleLarge!.copyWith(
                        color: reducedFare ? cs.tertiary : null,
                        fontFeatures: AppTypography.tabular,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.sm),
                ItineraryRides(itinerary: it),
                const SizedBox(height: AppSpacing.sm),
                NumText(
                  [
                    'Llegas ${Fmt.eta(it.arriveAt)}',
                    '$walkMin min a pie',
                    if (it.guessesThePath) 'recorrido estimado',
                  ].join(', '),
                  style: tt.bodyMedium!.copyWith(color: cs.onSurfaceVariant),
                ),
                if (warning != null ||
                    it.weakLine != null ||
                    labels.isNotEmpty ||
                    reportCount > 0) ...[
                  const SizedBox(height: AppSpacing.sm),
                  Wrap(
                    spacing: AppSpacing.sm,
                    runSpacing: AppSpacing.xs,
                    children: [
                      if (warning case final w?)
                        _Tag(text: w, icon: Icons.departure_board),
                      if (it.weakLine != null)
                        const _Tag(
                          text: 'Línea sin confirmar',
                          icon: Icons.help_outline,
                        ),
                      for (final l in labels) _Tag(text: l, tonal: true),
                      if (reportCount > 0)
                        _Tag(
                          text: Fmt.plural(reportCount, 'reporte', 'reportes'),
                          icon: Icons.warning_amber,
                        ),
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
    // Red belongs to alerts: a winner is told in the blue of the choices.
    final bg = tonal ? cs.primaryContainer : cs.secondaryContainer;
    final fg = tonal ? cs.onPrimaryContainer : cs.onSecondaryContainer;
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
