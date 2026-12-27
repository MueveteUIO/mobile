import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';

import '../../../../core/brand/brand_mark.dart';
import '../../../../core/geo/geo.dart';
import '../../../../core/theme/app_tokens.dart';
import '../../../../core/widgets/widgets.dart';
import '../../../../data/providers.dart';
import '../../../live/application/live.dart';
import '../../../live/presentation/line_status_view.dart';
import '../../../planner/application/habits.dart';
import '../../../planner/application/recurring_trips.dart';
import '../../../planner/application/saved_places.dart';
import '../../../profile/application/settings_controller.dart';
import '../../../reports/presentation/report_widgets.dart';
import '../../../routing/application/places.dart';
import '../../../routing/application/route_query.dart';
import '../../../routing/application/way_back.dart';
import '../../application/location_controller.dart';
import '../../application/map_state.dart';
import 'stop_sheet.dart';

/// The one question of the map, at thumb height.
class SearchPill extends StatelessWidget {
  const SearchPill({super.key, required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.gutter),
      child: Semantics(
        button: true,
        label: 'Buscar destino. ¿A dónde vas?',
        excludeSemantics: true,
        onTap: onTap,
        child: Material(
          color: cs.surfaceContainerLowest,
          shape: RoundedRectangleBorder(
            borderRadius: AppRadii.card,
            side: BorderSide(color: cs.outlineVariant),
          ),
          child: InkWell(
            borderRadius: AppRadii.card,
            onTap: onTap,
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                minHeight: AppSizes.searchBarHeight,
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.lg,
                  vertical: AppSpacing.sm,
                ),
                child: Row(
                  children: [
                    BrandMark(height: AppSizes.iconMd, ink: cs.primary),
                    const SizedBox(width: AppSpacing.md),
                    Expanded(
                      child: Text(
                        '¿A dónde vas?',
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Prepares navigation to [destination]: straight to results from where the
/// rider is when the app may know it, otherwise to the search screen with
/// the destination pre-filled. Returns the location to push.
String prepareGoToPlace(WidgetRef ref, Place destination) {
  final loc = ref.read(locationControllerProvider);
  ref.read(recentPlacesProvider.notifier).add(destination);
  ref.read(habitsProvider.notifier).goesTo(destination);
  if (loc.granted) {
    return RouteQuery(
      origin: Place.current(loc.position ?? QuitoGeo.center),
      destination: destination,
    ).location();
  }
  ref.read(tripDraftProvider.notifier).reset(destination: destination);
  return '/search';
}

/// Where the phone is, to the block: what depends on it is the same a few steps
/// away.
final _blockProvider = locationControllerProvider.select((s) {
  final p = s.position;
  return p == null
      ? null
      : LatLng(
          (p.latitude * 500).round() / 500,
          (p.longitude * 500).round() / 500,
        );
});

/// One tap to where this rider goes: saved places first, then the last
/// searches. Only the place they usually go to at this hour jumps ahead; the
/// rest stay where the thumb knows them. Nothing at all until there is
/// something to show.
class QuickPlaces extends ConsumerWidget {
  const QuickPlaces({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final saved = ref.watch(savedPlacesProvider);
    final recent = ref.watch(recentPlacesProvider);
    final cs = Theme.of(context).colorScheme;
    final shown = <(IconData, String, Place)>[
      for (final p in saved) (p.kind.icon, p.label, p.asPlace),
      for (final p in recent)
        if (!saved.any((s) => s.place.name == p.name))
          (Icons.history, p.name, p),
    ];
    final next = ref
        .watch(habitsProvider)
        .next(ref.watch(screenTimeProvider), here: ref.watch(_blockProvider));
    if (next != null) {
      final i = shown.indexWhere((s) => Habits.near(s.$3, next));
      shown.insert(
        0,
        i < 0 ? (Icons.history, next.name, next) : shown.removeAt(i),
      );
    }
    // A stop and the place next to it, or its two sides, read the same here.
    final names = <String>{};
    shown.retainWhere((s) => names.add(s.$2 == s.$3.name ? s.$3.brief : s.$2));
    if (shown.isEmpty) return const SizedBox.shrink();
    // Wider with larger text, and still room to see that another follows.
    final widest = (180 * textGrowth(context, 15)).clamp(180, 240);
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.gutter,
        AppSpacing.sm,
        AppSpacing.gutter,
        0,
      ),
      child: Row(
        children: [
          for (final (icon, label, place) in shown.take(5))
            Padding(
              padding: const EdgeInsets.only(right: AppSpacing.sm),
              child: ActionChip(
                avatar: Icon(icon, color: cs.primary),
                label: ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: widest.toDouble()),
                  child: NumText(
                    label == place.name ? place.brief : label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                tooltip: 'Ir a $label',
                onPressed: () {
                  ref.read(hapticsProvider).tap();
                  context.push(prepareGoToPlace(ref, place));
                },
              ),
            ),
        ],
      ),
    );
  }
}

/// Dataset loading / error state inside the sheet.
class NetworkStatus extends ConsumerWidget {
  const NetworkStatus({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final net = ref.watch(transitNetworkProvider);
    if (net.hasError && !net.isLoading) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.gutter),
        child: InfoBanner(
          icon: Icons.error_outline,
          message:
              'No pudimos leer los datos de líneas. El mapa sigue '
              'disponible.',
          actionLabel: 'Reintentar',
          onAction: () => ref.invalidate(transitNetworkProvider),
        ),
      );
    }
    return const SizedBox.shrink();
  }
}

class TripGreeting extends ConsumerWidget {
  const TripGreeting({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final trips = ref.watch(recurringTripsProvider);
    final now = ref.watch(screenTimeProvider);
    RecurringTrip? soon;
    for (final t in trips) {
      final a = t.nextArrival(now);
      if (a != null && a.difference(now) < const Duration(hours: 3)) {
        soon = t;
        break;
      }
    }
    if (soon == null) return const _LastWayHome();
    final trip = soon;
    final s = ref.watch(departureSuggestionProvider(trip)).value;
    if (s == null) return const SizedBox.shrink();
    final late = !s.leaveAt.isAfter(now);
    return _LeaveCard(
      'Para llegar a ${trip.to.name} a las ${Fmt.timeOfDay(trip.arriveBy)}, '
      'sal ${late ? 'ya' : 'a las ${Fmt.time(s.leaveAt)}'}',
      RouteQuery(
        origin: trip.from,
        destination: trip.to,
        departAt: late ? null : s.leaveAt,
        sort: trip.criterion,
      ),
    );
  }
}

/// At night, away from home: until when there are buses back.
class _LastWayHome extends ConsumerWidget {
  const _LastWayHome();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = ref.watch(screenTimeProvider);
    final home = ref
        .watch(savedPlacesProvider)
        .where((p) => p.kind == SavedPlaceKind.home)
        .firstOrNull;
    final here = ref.watch(_blockProvider);
    if (home == null ||
        here == null ||
        (now.hour >= 4 && now.hour < 16) ||
        GeoUtils.haversine(here, home.place.position) < 1500) {
      return const SizedBox.shrink();
    }
    final last = ref
        .watch(
          lastDepartureProvider((
            from: here,
            to: home.place.position,
            day: serviceDay(now),
            maxTransfers: 2,
          )),
        )
        .value;
    if (last == null ||
        last.isBefore(now) ||
        last.difference(now) > const Duration(hours: 2)) {
      return const SizedBox.shrink();
    }
    return _LeaveCard(
      'Para volver a ${home.label}, sal antes de las ${Fmt.time(last)}',
      RouteQuery(origin: Place.current(here), destination: home.asPlace),
    );
  }
}

/// When to leave, and the way.
class _LeaveCard extends StatelessWidget {
  const _LeaveCard(this.message, this.route);

  final String message;
  final RouteQuery route;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.gutter),
      child: Card(
        color: cs.primaryContainer,
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              NumText(
                message,
                style: Theme.of(context).textTheme.titleMedium!
                    .copyWith(color: cs.onPrimaryContainer),
              ),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: () => context.push(route.location()),
                  child: const Text('Ver ruta'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class NearbyReports extends ConsumerWidget {
  const NearbyReports({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final reports = ref.watch(focusReportsProvider);
    final network = ref.watch(transitNetworkProvider).value;
    final list = reports.value ?? const <UserReport>[];
    final alerts = ref.watch(alertsProvider).value ?? const <ServiceAlert>[];
    if (list.isEmpty && alerts.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionHeader('Avisos'),
        for (final a in alerts.take(2)) AlertTile(a),
        for (final r in list.take(3))
          ReportTile(
            report: r,
            lineName: network?.lineById[r.lineId]?.badgeLabel,
          ),
      ],
    );
  }
}

class NearbyStops extends ConsumerWidget {
  const NearbyStops({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final net = ref.watch(transitNetworkProvider);
    if (net.isLoading && !net.hasValue) {
      return const SkeletonList(count: 3, label: 'Cargando paradas cercanas');
    }
    final stops = ref.watch(nearbyStopsProvider);
    if (stops == null) return const SizedBox.shrink();
    final located = ref.watch(
      locationControllerProvider.select((s) => s.position != null),
    );
    if (stops.isEmpty) {
      return const Padding(
        padding: EdgeInsets.symmetric(
          horizontal: AppSpacing.gutter,
          vertical: AppSpacing.sm,
        ),
        child: Text('No hay paradas cerca. Busca un destino o mueve el mapa.'),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(located ? 'Cerca de ti' : 'En esta zona'),
        for (final s in stops) _NearbyStop(s, walk: located),
      ],
    );
  }
}

class _NearbyStop extends StatelessWidget {
  const _NearbyStop(this.near, {required this.walk});

  final NearbyStop near;

  /// Whether the distance is from the rider and not from the map's center.
  final bool walk;

  /// Badges before "+N": two rows on a small phone.
  static const _shown = 4;

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final minutes = Fmt.minutes(near.walk.duration);
    final more = near.lines.length - _shown;
    return InkWell(
      onTap: () => showStopSheet(context, near.stop),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.gutter,
          vertical: AppSpacing.md,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: NumText(near.stop.name, style: tt.titleMedium)),
                if (walk) ...[
                  const SizedBox(width: AppSpacing.md),
                  Icon(
                    Icons.directions_walk,
                    size: 20,
                    color: cs.onSurfaceVariant,
                    semanticLabel: 'A pie',
                  ),
                  NumText('$minutes min', style: tt.titleMedium),
                ],
              ],
            ),
            if (near.lines.isNotEmpty) ...[
              const SizedBox(height: AppSpacing.sm),
              Wrap(
                spacing: AppSpacing.xs,
                runSpacing: AppSpacing.xs,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  for (final l in near.lines.take(_shown)) ModeBadge.line(l),
                  if (more > 0)
                    NumText(
                      '+$more',
                      style: tt.labelLarge!.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}
