import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/widgets.dart';
import '../../../data/providers.dart';
import '../../profile/application/settings_controller.dart';
import '../application/learning.dart';
import '../application/route_query.dart';
import '../domain/routing.dart';
import 'search_screen.dart';
import 'widgets/route_card.dart';

/// S3 · Route results with sort chips and reduced-fare toggle.
class ResultsScreen extends ConsumerStatefulWidget {
  const ResultsScreen({super.key, required this.query});

  final RouteQuery? query;

  @override
  ConsumerState<ResultsScreen> createState() => _ResultsScreenState();
}

class _ResultsScreenState extends ConsumerState<ResultsScreen> {
  /// Null: ordered for this rider. A chip overrides it until tapped again.
  late RouteCriterion? _sort = widget.query?.sort;

  @override
  Widget build(BuildContext context) {
    final query = widget.query;
    if (query == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Rutas')),
        body: Center(
          child: EmptyState(
            message: 'Falta el origen o el destino de tu viaje.',
            actionLabel: 'Editar búsqueda',
            onAction: () => context.pushReplacement('/search'),
          ),
        ),
      );
    }
    final options = ref.watch(routeOptionsProvider(query.base));
    final reduced = ref.watch(settingsProvider.select((s) => s.reducedFare));
    final reports =
        ref.watch(nearbyReportsProvider(routeReportsQuery(query))).value ??
        const <UserReport>[];
    final byLine = reportsByLine(reports);
    final meta = ref.watch(transitNetworkProvider).value?.meta;
    final tt = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(
        toolbarHeight: MediaQuery.textScalerOf(context).scale(48) + 16,
        // Destination leads; the origin is context. One line each, so a
        // long place name never pushes the results below the fold.
        title: Semantics(
          label: 'Rutas de ${query.origin.name} a ${query.destination.name}',
          excludeSemantics: true,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                query.destination.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              Text(
                'Desde ${query.origin.name}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: tt.bodyMedium!.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
        actions: [
          IconButton(
            tooltip: 'Intercambiar origen y destino',
            icon: const Icon(Icons.swap_vert),
            onPressed: () => context.pushReplacement(
              query.swapped().withSort(_sort).location(),
            ),
          ),
        ],
      ),
      body: ReadableWidth(
        child: ListView(
          padding: const EdgeInsets.only(bottom: AppSpacing.xl),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.gutter,
                AppSpacing.sm,
                AppSpacing.gutter,
                0,
              ),
              child: Semantics(
                label: 'Ordenar rutas',
                container: true,
                child: Wrap(
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.xs,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    // Default first, so the selected chip never sits alone
                    // on a second row.
                    for (final c in const [
                      RouteCriterion.fastest,
                      RouteCriterion.cheapest,
                      RouteCriterion.fewestTransfers,
                    ])
                      ChoiceChip(
                        label: Text(c.uiLabel),
                        selected: _sort == c,
                        onSelected: (on) =>
                            setState(() => _sort = on ? c : null),
                      ),
                  ],
                ),
              ),
            ),
            const ReducedFareTile(),
            Semantics(
              liveRegion: true,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.gutter,
                ),
                child: Text(switch (_sort) {
                  null => 'Ordenado para ti',
                  final c => 'Ordenado por ${c.uiLabel.toLowerCase()}',
                }, style: tt.bodySmall),
              ),
            ),
            ...options.when(
              data: (list) {
                if (list.isEmpty) {
                  final lines = ref.watch(transitNetworkProvider).value?.lines;
                  final status = lines == null
                      ? null
                      : ServiceStatus.at(
                          lines,
                          query.departAt ?? DateTime.now(),
                        );
                  final resume = status?.resumesAt;
                  if (resume != null) {
                    final hhmm =
                        '${resume.hour.toString().padLeft(2, '0')}:'
                        '${resume.minute.toString().padLeft(2, '0')}';
                    return [
                      EmptyState(
                        icon: Icons.bedtime_outlined,
                        title: 'Ya no pasan buses a esta hora',
                        message:
                            'Casi toda la red de Quito descansa de noche. '
                            'El servicio vuelve hacia las $hhmm.',
                        actionLabel: 'Ver rutas para las $hhmm',
                        onAction: () => context.pushReplacement(
                          query.withSort(_sort).leavingAt(resume).location(),
                        ),
                      ),
                    ];
                  }
                  return [
                    EmptyState(
                      message:
                          'No encontramos rutas entre estos puntos. Prueba '
                          'mover el destino o elegir una parada cercana.',
                      actionLabel: 'Editar búsqueda',
                      onAction: () => context.pop(),
                    ),
                  ];
                }
                final sorted = switch (_sort) {
                  null => ref.read(learningProvider).choice.rank(list),
                  final c => sortedBy(list, c),
                };
                final win = winners(list);
                return [
                  AnimatedSwitcher(
                    duration: AppMotion.of(context, AppDurations.medium),
                    child: Column(
                      key: ValueKey(_sort),
                      // AnimatedSwitcher lays out in a Stack (loose width):
                      // stretch so every card spans the gutter, not its text.
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (var i = 0; i < sorted.length; i++)
                          RouteCard(
                            itinerary: sorted[i],
                            position: i + 1,
                            total: sorted.length,
                            reducedFare: reduced,
                            labels: [
                              for (final c in const [
                                RouteCriterion.fastest,
                                RouteCriterion.cheapest,
                                RouteCriterion.fewestTransfers,
                              ])
                                if (identical(win[c], sorted[i])) c.uiLabel,
                            ],
                            reportCount: sorted[i].lines.fold(
                              0,
                              (a, l) => a + (byLine[l.id] ?? 0),
                            ),
                            onTap: () => context.push(
                              query
                                  .withSort(_sort)
                                  .location('/${list.indexOf(sorted[i])}'),
                            ),
                          ),
                      ],
                    ),
                  ),
                ];
              },
              loading: () => [
                Padding(
                  padding: const EdgeInsets.all(AppSpacing.gutter),
                  child: Text('Buscando la mejor ruta…', style: tt.bodyLarge),
                ),
                const SkeletonList(
                  count: 3,
                  height: 132,
                  label: 'Buscando la mejor ruta',
                ),
              ],
              error: (e, _) => [
                ErrorState(
                  message: 'Algo falló al calcular la ruta.',
                  onRetry: () {
                    ref.invalidate(transitNetworkProvider);
                    ref.invalidate(routeOptionsProvider(query.base));
                  },
                ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.gutter,
                AppSpacing.md,
                AppSpacing.gutter,
                0,
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.info_outline,
                    size: 16,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: NumText(
                      'Tiempos aproximados (frecuencias, no GPS de los buses).'
                      '${meta == null || meta.sources.isEmpty ? '' : ' Fuente: ${meta.sources.first.name.split(' – ').first}.'}',
                      style: tt.bodySmall,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
