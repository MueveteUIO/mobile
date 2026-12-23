import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';

import '../../../core/clock.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/widgets.dart';
import '../../../data/providers.dart';
import '../../live/application/live.dart';
import '../../map/application/location_controller.dart';
import '../../profile/application/settings_controller.dart';
import '../application/learning.dart';
import '../application/route_query.dart';
import '../application/way_back.dart';
import '../domain/routing.dart';
import 'widgets/route_card.dart';

/// Results for a trip from (or to) where the rider is: first finds out
/// where that is, now. Nothing is planned from an old position.
class ResultsFromHere extends ConsumerStatefulWidget {
  const ResultsFromHere({super.key, required this.params});

  final Map<String, String> params;

  @override
  ConsumerState<ResultsFromHere> createState() => _ResultsFromHereState();
}

class _ResultsFromHereState extends ConsumerState<ResultsFromHere> {
  late LatLng? _here;
  late bool _asking;

  @override
  void initState() {
    super.initState();
    final location = ref.read(locationControllerProvider.notifier);
    _here = location.now;
    _asking = _here == null;
    if (!_asking) return;
    location.fresh().then((p) {
      if (!mounted) return;
      setState(() {
        _here = p;
        _asking = false;
      });
    });
  }

  /// The rider writes where they are; the destination stays.
  void _write() {
    final d = RouteQuery.draft(widget.params);
    ref
        .read(tripDraftProvider.notifier)
        .reset(
          origin: d.origin,
          destination: d.destination,
          departAt: d.departAt,
        );
    context.pushReplacement('/search');
  }

  @override
  Widget build(BuildContext context) {
    if (_here case final p?) {
      return ResultsScreen(
        query: RouteQuery.fromParams(widget.params, here: p),
      );
    }
    return Scaffold(
      appBar: AppBar(title: Text(widget.params['toName'] ?? 'Rutas')),
      body: Center(
        child: _asking
            ? Semantics(
                liveRegion: true,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const CircularProgressIndicator(),
                    const SizedBox(height: AppSpacing.lg),
                    Text(
                      'Buscando tu ubicación',
                      style: Theme.of(context).textTheme.bodyLarge,
                    ),
                  ],
                ),
              )
            : EmptyState(
                icon: Icons.location_off_outlined,
                message: 'No encontramos tu ubicación.',
                actionLabel: 'Escribir desde dónde salgo',
                onAction: _write,
              ),
      ),
    );
  }
}

/// S3: Route results, in the order this rider usually prefers.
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
    final now = ref.watch(clockProvider)();
    final travelDay = query.departAt ?? now;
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
              NumText(
                [
                  'Desde ${query.origin.spoken}',
                  if (query.departAt case final at?) 'a las ${Fmt.time(at)}',
                ].join(', '),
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
            // Nothing to sort until there are two ways to go.
            if ((options.value?.length ?? 2) > 1)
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
            // Said, not shown: the selected chip already shows it.
            Semantics(
              liveRegion: true,
              label: switch (_sort) {
                null => 'Ordenado para ti',
                final c => 'Ordenado por ${c.uiLabel.toLowerCase()}',
              },
              child: const SizedBox(height: AppSpacing.sm),
            ),
            if (isHoliday(travelDay) && travelDay.weekday != DateTime.sunday)
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.gutter,
                  vertical: AppSpacing.xs,
                ),
                child: Text(
                  '${DateUtils.isSameDay(travelDay, now) ? 'Hoy' : 'Ese día'} '
                  'es feriado: los buses van con horario de domingo.',
                  style: tt.bodyMedium,
                ),
              ),
            ...options.when(
              data: (list) {
                if (list.isEmpty) {
                  final lines = ref.watch(transitNetworkProvider).value?.lines;
                  final status = lines == null
                      ? null
                      : ServiceStatus.at(lines, travelDay);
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
                final live = ref.watch(
                  lineStatusesProvider(
                    statusKey([for (final it in list) ...it.lines]),
                  ),
                );
                TransitLine? stopped(Itinerary it) => it.lines
                    .where((l) => live[l.id]?.state == ServiceState.suspected)
                    .firstOrNull;
                final ranked = switch (_sort) {
                  null => ref.read(learningProvider).choice.rank(list),
                  final c => sortedBy(list, c),
                };
                // Whatever the order, a bus that is not coming goes last.
                final sorted = [
                  ...ranked.where((it) => stopped(it) == null),
                  ...ranked.where((it) => stopped(it) != null),
                ];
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
                              if (list.length > 1)
                                for (final c in const [
                                  RouteCriterion.fastest,
                                  RouteCriterion.cheapest,
                                  RouteCriterion.fewestTransfers,
                                ])
                                  if (identical(win[c], sorted[i])) c.uiLabel,
                              if (sorted[i].backupFor(list) case final l?)
                                'Si no pasa ${l.badgeLabel}',
                            ],
                            warning: switch (stopped(sorted[i])) {
                              final l? =>
                                '${l.badgeLabel} parece que no está pasando',
                              _ => _closing(sorted[i]),
                            },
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
              child: Text(
                'Tiempos estimados: ningún bus de Quito comparte su GPS.',
                style: tt.bodySmall,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Said only when missing the next bus could mean missing the last one.
String? _closing(Itinerary it) {
  final by = it.leaveBy;
  if (by == null || by.difference(it.departAt).inMinutes > 45) return null;
  final round = toFiveMinutes(by);
  return 'Sal antes de las '
      '${Fmt.time(round.isAfter(it.departAt) ? round : by)}';
}
