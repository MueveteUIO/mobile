import 'dart:math' show min;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/clock.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/widgets.dart';
import '../../../data/providers.dart';
import '../../live/application/live.dart';
import '../../map/presentation/widgets/from_here.dart';
import '../../profile/application/settings_controller.dart';
import '../application/learning.dart';
import '../application/route_query.dart';
import '../domain/routing.dart';
import 'widgets/route_card.dart';

/// How the buses run on the holiday [day], after "Hoy es feriado: ".
String _holidayHours(DateTime day) => cityHolidayIsSaturday(day)
    ? 'los buses van con horario de domingo; el Trolebús y la Ecovía, de '
          'sábado.'
    : 'los buses van con horario de domingo.';

/// Results for a trip from (or to) where the rider is.
class ResultsFromHere extends ConsumerWidget {
  const ResultsFromHere({super.key, required this.params});

  final Map<String, String> params;

  @override
  Widget build(BuildContext context, WidgetRef ref) => FromHere(
    title: params['toName'] ?? 'Rutas',
    builder: (here) =>
        ResultsScreen(query: RouteQuery.fromParams(params, here: here)),
    writeLabel: 'Escribir desde dónde salgo',
    // The destination stays.
    onWrite: () {
      final d = RouteQuery.draft(params);
      ref
          .read(tripDraftProvider.notifier)
          .reset(
            origin: d.origin,
            destination: d.destination,
            departAt: d.departAt,
          );
      context.pushReplacement('/search');
    },
  );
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
    final when = query.departAt == null ? null : Fmt.when(travelDay, now);
    final tt = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(
        // The bar itself stops its title at 1.34 times.
        toolbarHeight: 48 * min(textGrowth(context, 14), 1.34) + 16,
        // Destination leads; the origin is context. One line each, so a
        // long place name never pushes the results below the fold.
        title: Semantics(
          label:
              'Rutas de ${query.origin.spoken} a ${query.destination.spoken}'
              '${when == null ? '' : ', $when'}',
          excludeSemantics: true,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              NumText(
                query.destination.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              NumText(
                // The hour first: a long name may be cut, and not the hour.
                when == null
                    ? 'Desde ${query.origin.spoken}'
                    : '${when[0].toUpperCase()}${when.substring(1)} '
                          'desde ${query.origin.spoken}',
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
                  'es feriado: ${_holidayHours(travelDay)}',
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
