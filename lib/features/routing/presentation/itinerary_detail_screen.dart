import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/clock.dart';
import '../../../core/geo/geo.dart';
import '../../../core/platform/share_text.dart';
import '../../../core/platform/widget_image.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/widgets.dart';
import '../../../data/providers.dart';
import '../../map/application/location_controller.dart';
import '../../map/presentation/widgets/location_prompt.dart';
import '../../planner/application/saved_places.dart';
import '../../profile/application/settings_controller.dart';
import '../../map/vector/route_vector_map.dart';
import '../../map/vector/vector_map.dart';
import '../../tracking/application/live_trip.dart';
import '../application/in_words.dart';
import '../application/other_ways.dart';
import '../application/places.dart';
import '../application/route_query.dart';
import '../application/way_back.dart';
import '../application/whereabouts.dart';
import '../domain/routing.dart';
import 'widgets/itinerary_map.dart';
import 'widgets/itinerary_stops.dart';
import 'widgets/leg_timeline.dart';
import 'widgets/route_card.dart';
import 'widgets/route_picture.dart';

/// Resolves `/routes/:index` to an itinerary.
class ItineraryLoader extends ConsumerWidget {
  const ItineraryLoader({
    super.key,
    required this.query,
    required this.index,
    required this.builder,
  });

  final RouteQuery? query;
  final int index;
  final Widget Function(BuildContext, RouteQuery, Itinerary) builder;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final q = query;
    Widget missing() => Scaffold(
      appBar: AppBar(),
      body: Center(
        child: ErrorState(
          message: 'Esta ruta ya no está disponible.',
          retryLabel: 'Buscar de nuevo',
          onRetry: () => context.go('/'),
        ),
      ),
    );
    if (q == null) return missing();
    final options = ref.watch(routeOptionsProvider(q.base));
    return options.when(
      data: (list) => index >= 0 && index < list.length
          ? builder(context, q, list[index])
          : missing(),
      loading: () => Scaffold(
        appBar: AppBar(),
        body: const SkeletonList(count: 5, label: 'Cargando la ruta'),
      ),
      error: (_, _) => missing(),
    );
  }
}

/// S4: Itinerary detail.
class ItineraryDetailScreen extends StatelessWidget {
  const ItineraryDetailScreen({
    super.key,
    required this.query,
    required this.index,
  });

  final RouteQuery? query;
  final int index;

  @override
  Widget build(BuildContext context) => ItineraryLoader(
    query: query,
    index: index,
    builder: (context, q, it) => _Detail(query: q, index: index, itinerary: it),
  );
}

class _Detail extends ConsumerStatefulWidget {
  const _Detail({
    required this.query,
    required this.index,
    required this.itinerary,
  });

  final RouteQuery query;
  final int index;
  final Itinerary itinerary;

  @override
  ConsumerState<_Detail> createState() => _DetailState();
}

class _DetailState extends ConsumerState<_Detail> {
  final ValueNotifier<int?> _highlight = ValueNotifier(null);

  @override
  void dispose() {
    _highlight.dispose();
    super.dispose();
  }

  Future<void> _start({required bool going}) async {
    final router = GoRouter.of(context);
    final trips = ref.read(liveTripProvider.notifier);
    final _Detail(:query, :itinerary) = widget;
    final location = ref.read(locationControllerProvider.notifier);
    // Asked now: opened straight on its route, the app has not looked yet.
    if (!going && await location.refreshStatus() != LocationStatus.granted) {
      if (!mounted) return;
      final choice = await showAdaptiveDialog<bool>(
        context: context,
        builder: (context) => AlertDialog.adaptive(
          title: const Text('Viaje sin ubicación'),
          content: const Text(
            'Sin ubicación no podremos avisarte cuándo bajarte. Puedes '
            'avanzar los pasos a mano.',
          ),
          actions: [
            AdaptiveDialogAction(
              label: 'Seguir sin GPS',
              onPressed: () => Navigator.of(context).pop(false),
            ),
            AdaptiveDialogAction(
              label: 'Permitir',
              kind: DialogActionKind.primary,
              onPressed: () => Navigator.of(context).pop(true),
            ),
          ],
        ),
      );
      if (choice == null || !mounted) return;
      if (choice) await ensureLocation(context, ref);
    }
    trips.start(query, itinerary);
    // Back from the trip is the map, not the options left behind.
    router.go('/trip');
  }

  @override
  Widget build(BuildContext context) {
    final it = widget.itinerary;
    final q = widget.query;
    final tt = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final reduced = ref.watch(settingsProvider.select((s) => s.reducedFare));
    final reports =
        ref.watch(nearbyReportsProvider(routeReportsQuery(q))).value ??
        const <UserReport>[];
    final byLine = <String, List<UserReport>>{};
    for (final r in reports) {
      if (r.lineId != null) (byLine[r.lineId!] ??= []).add(r);
    }
    final going = ref.watch(liveTripProvider)?.isAlong(q, it) ?? false;
    final height = MediaQuery.sizeOf(context).height;
    final top = MediaQuery.paddingOf(context).top;
    // A button and the air around it.
    const button = kMinInteractiveDimension + AppSpacing.sm * 2;
    // Pulled all the way up, the sheet stops under the way back.
    final bar = top + button;
    // The pin stands on the point it marks, so it needs its own height too: a
    // trip that ends up north would hide it behind the buttons. On its side,
    // the phone has no room for both and the route comes first.
    final sheet = height * AppSizes.sheetHalf;
    final frame = EdgeInsets.fromLTRB(
      48,
      math.min(bar + 48, height - sheet - 120),
      48,
      sheet + 24,
    );
    // Between the two buttons, where no route is drawn.
    final credits = EdgeInsets.fromLTRB(button, top + AppSpacing.lg, button, 0);
    final overMap = overMapButton(context);
    final vector = ref.watch(vectorMapsProvider);
    final others = vector
        ? ref.watch(otherWaysProvider((query: q.base, index: widget.index)))
        : const <OtherWay>[];
    return Scaffold(
      body: MapSheetLayout(
        initialSize: AppSizes.sheetHalf,
        maxSize: (1 - bar / height).clamp(
          AppSizes.sheetHalf,
          AppSizes.sheetFull,
        ),
        map: vector
            ? RouteVectorMap(
                parts: [
                  for (final l in it.legs)
                    RoutePart(
                      l.path,
                      legStyle(context, l).color,
                      walk: l.type == LegType.walk,
                      line: l.line,
                    ),
                ],
                stops: [
                  ...itineraryStops(it, (l) => legStyle(context, l).color),
                  // Who starts at the stop itself reads there "Sube en".
                  if (it.legs.firstOrNull case final l?
                      when l.type == LegType.walk)
                    RouteStop(
                      l.from.position,
                      cs.primary,
                      act: 'Salida',
                      main: true,
                    ),
                ],
                destination: it.legs.lastOrNull?.to.position,
                ways: [
                  for (final o in others)
                    RouteWay(
                      [
                        for (final l in o.itinerary.legs)
                          (path: l.path, walk: l.type == LegType.walk),
                      ],
                      at: o.apart,
                      label: comparedWith(it, o.itinerary),
                    ),
                ],
                // The same page with another route: back is still the list.
                onWayTap: (i) =>
                    context.replace(q.location('/${others[i].index}')),
                highlighted: _highlight,
                padding: frame,
                covered: EdgeInsets.only(top: bar, bottom: sheet),
                creditsMargin: credits,
              )
            : ItineraryMap(
                itinerary: it,
                highlighted: _highlight,
                padding: frame,
                creditsMargin: credits,
              ),
        overlays: [
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: SafeArea(
              bottom: false,
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.sm),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    IconButton.filled(
                      tooltip: 'Volver',
                      style: overMap,
                      onPressed: () => context.pop(),
                      icon: const Icon(Icons.arrow_back),
                    ),
                    IconButton.filled(
                      tooltip: 'Compartir la ruta',
                      style: overMap,
                      onPressed: () => shareText(
                        context,
                        routeInWords(
                          it,
                          from: q.origin,
                          to: q.destination,
                          now: ref.read(clockProvider)(),
                          reduced: reduced,
                        ),
                        picture: it.isWalkOnly
                            ? null
                            : () => pngOf(
                                RoutePicture(
                                  itinerary: it,
                                  from: q.origin,
                                  to: q.destination,
                                  now: ref.read(clockProvider)(),
                                  network: ref
                                      .read(transitNetworkProvider)
                                      .value,
                                  reduced: reduced,
                                ),
                                view: View.of(context),
                                width: RoutePicture.width,
                              ),
                      ),
                      icon: Icon(Icons.adaptive.share),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
        sheetChildren: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.gutter),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.end,
                  spacing: AppSpacing.md,
                  children: [
                    NumText(
                      Fmt.duration(it.duration),
                      style: tt.displaySmall!.copyWith(
                        fontFeatures: AppTypography.tabular,
                      ),
                    ),
                    NumText(
                      'Llegas ${Fmt.when(Fmt.nearestMinute(it.arriveAt), ref.watch(clockProvider)())}',
                      style: tt.titleMedium!.copyWith(
                        fontFeatures: AppTypography.tabular,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.xs),
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: AppSpacing.xs,
                  children: [
                    if (reduced)
                      Icon(Icons.school, size: 18, color: cs.tertiary),
                    NumText(
                      [
                        if (!it.isWalkOnly) ...[
                          '${reduced ? 'Tarifa reducida' : 'Pagas'} '
                              '${Fmt.money(it.cost)}',
                          if (it.transfers > 0)
                            Fmt.plural(
                              it.transfers,
                              'transbordo',
                              'transbordos',
                            ),
                        ],
                        '${Fmt.distance(it.walkMeters)} a pie',
                      ].join(', '),
                      style: tt.bodyLarge!.copyWith(
                        color: reduced ? cs.tertiary : null,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.sm),
                ItineraryBadges(itinerary: it),
                if (it.weakLine case final line?) ...[
                  const SizedBox(height: AppSpacing.sm),
                  NumText(
                    line.trust.doubt ??
                        'Pocas fuentes confirman que ${line.withArticle} siga '
                            'pasando. Pregunta en la parada.',
                    style: tt.bodyMedium!.copyWith(color: cs.onSurfaceVariant),
                  ),
                ],
              ],
            ),
          ),
          _WayBack(query: q, itinerary: it),
          const SizedBox(height: AppSpacing.md),
          LegTimeline(
            key: ValueKey(widget.index),
            itinerary: it,
            originName: q.origin.spoken,
            destinationName: q.destination.spoken,
            reportsByLine: byLine,
            onLegTap: (i) =>
                _highlight.value = _highlight.value == i ? null : i,
          ),
        ],
        bottomBar: _SetOff(
          query: q,
          itinerary: it,
          going: going,
          onStart: () => _start(going: going),
        ),
      ),
    );
  }
}

/// Starts the trip, if it can begin from where the rider is. Following it
/// from its end, or from across the city, would only say they are off the
/// route: from there the button plans the trip that does begin.
class _SetOff extends ConsumerWidget {
  const _SetOff({
    required this.query,
    required this.itinerary,
    required this.going,
    required this.onStart,
  });

  final RouteQuery query;
  final Itinerary itinerary;
  final bool going;
  final VoidCallback onStart;

  /// A trip for later is looked up from anywhere.
  static const _later = Duration(hours: 1);

  /// Older than this, the rider may well have got to the start.
  static const _stale = Duration(minutes: 10);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = ref.watch(clockProvider)();
    final here = ref.watch(locationControllerProvider);
    final at = here.fixAt;
    final known =
        !going &&
        here.granted &&
        at != null &&
        now.difference(at) < _stale &&
        !(query.departAt?.isAfter(now.add(_later)) ?? false);
    final position = here.position;
    final stands = known && position != null
        ? whereabouts(itinerary, position, accuracy: here.accuracy)
        : Whereabouts.onTheWay;
    final (why, icon, label, onPressed) = switch (stands) {
      Whereabouts.onTheWay => (
        null,
        Icons.play_arrow,
        going ? 'Volver al viaje' : 'Iniciar viaje',
        onStart,
      ),
      Whereabouts.atDestination => (
        'Ya estás en el destino',
        Icons.swap_vert,
        'Invertir el viaje',
        () => context.push(query.swapped().location()),
      ),
      Whereabouts.elsewhere => (
        'Empieza a ${Fmt.distance(GeoUtils.haversine(position!, itinerary.legs.first.from.position))} de ti',
        Icons.my_location,
        'Salir desde aquí',
        () => context.push(
          RouteQuery(
            origin: Place.current(position),
            destination: query.destination,
            sort: query.sort,
          ).location(),
        ),
      ),
    };
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (why != null)
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.sm),
            child: NumText(
              why,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyLarge,
            ),
          ),
        FilledButton.icon(
          onPressed: onPressed,
          icon: Icon(icon),
          label: Text(label),
        ),
      ],
    );
  }
}

/// Until when there is a way back, on trips that end late enough to care.
class _WayBack extends ConsumerWidget {
  const _WayBack({required this.query, required this.itinerary});

  final RouteQuery query;
  final Itinerary itinerary;

  static const _soon = Duration(hours: 4);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final from = query.destination.position;
    final to = query.origin.position;
    final home = ref
        .watch(savedPlacesProvider)
        .where((p) => p.kind == SavedPlaceKind.home)
        .firstOrNull;
    if (itinerary.isWalkOnly ||
        (home != null && GeoUtils.haversine(home.place.position, from) < 300)) {
      return const SizedBox.shrink();
    }
    final arrive = itinerary.arriveAt;
    final last = ref
        .watch(
          lastDepartureProvider((
            from: from,
            to: to,
            day: serviceDay(arrive),
            maxTransfers: math.max(1, itinerary.transfers),
          )),
        )
        .value;
    if (last == null || last.difference(arrive) > _soon) {
      return const SizedBox.shrink();
    }
    final late = last.isBefore(arrive);
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.gutter,
        AppSpacing.md,
        AppSpacing.gutter,
        0,
      ),
      child: InfoBanner(
        icon: Icons.nightlight_outlined,
        message: late
            ? 'Cuando llegues, casi no habrá buses para volver.'
            : 'Para volver, sal antes de las ${Fmt.time(last)}. Después casi '
                  'no hay buses.',
        actionLabel: late ? null : 'Ver vuelta',
        onAction: () =>
            context.push(query.swapped().leavingAt(last).location()),
      ),
    );
  }
}
