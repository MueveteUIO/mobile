import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';

import '../../../core/clock.dart';
import '../../../core/geo/geo.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/widgets.dart';
import '../../../data/providers.dart';
import '../../map/application/map_state.dart';
import '../../map/presentation/widgets/from_here.dart';
import '../../planner/application/saved_places.dart';
import '../../profile/application/settings_controller.dart';
import '../application/places.dart';
import '../application/point_names.dart';
import '../application/reach_map.dart';
import '../application/route_query.dart';
import '../application/way_back.dart';
import '../domain/routing.dart';
import 'widgets/depart_time_button.dart';
import 'widgets/place_picker.dart';
import 'widgets/reach_map_view.dart';

/// `/reach`: from the place in [params], or else from where the rider is.
class ReachRoute extends StatelessWidget {
  const ReachRoute({super.key, required this.params});

  final Map<String, String> params;

  @override
  Widget build(BuildContext context) {
    final d = RouteQuery.draft(params);
    if (d.origin case final from?) {
      return ReachScreen(from: from, at: d.departAt);
    }
    return FromHere(
      title: 'Hasta dónde llego',
      builder: (here) => ReachScreen(from: Place.left(here), at: d.departAt),
      writeLabel: 'Elegir desde dónde salgo',
      onWrite: () async {
        final from = await showPlacePicker(context, title: 'Salir desde');
        if (from == null || !context.mounted) return;
        context.pushReplacement(RouteQuery.reach(from, at: d.departAt));
      },
    );
  }
}

/// How far one gets by bus from a place in an hour, and how long it takes to
/// the places people go.
class ReachScreen extends ConsumerStatefulWidget {
  const ReachScreen({super.key, required this.from, this.at});

  final Place from;

  /// Null: now.
  final DateTime? at;

  @override
  ConsumerState<ReachScreen> createState() => _ReachScreenState();
}

class _ReachScreenState extends ConsumerState<ReachScreen> {
  late Place _from = widget.from;
  late DateTime? _at = widget.at;

  /// Point of the map the rider asked about.
  LatLng? _picked;

  /// The last map worked out, on screen while the next one is.
  ({LatLng from, ReachMap reach})? _last;

  Future<void> _changeFrom() async {
    final p = await showPlacePicker(context, title: 'Salir desde');
    if (p != null && mounted) _leaveFrom(p);
  }

  void _leaveFrom(Place p) => setState(() {
    _from = p;
    _picked = null;
  });

  void _ask(LatLng p) {
    if (!QuitoGeo.contains(p)) return;
    ref.read(hapticsProvider).selection();
    setState(() => _picked = p);
  }

  void _routesTo(Place destination) => context.push(
    RouteQuery(
      origin: _from,
      destination: destination,
      departAt: _at,
    ).location(),
  );

  @override
  Widget build(BuildContext context) {
    final now = ref.watch(clockProvider)();
    final leaving = _at ?? wholeMinute(now);
    final names = _picked == null ? Place.point : ref.watch(pointNamesProvider);
    final key = (from: _from.position, at: toFiveMinutes(leaving));
    final loading = ref.watch(reachMapProvider(key));
    if (loading.value case final r?) _last = (from: key.from, reach: r);
    // Better none than the one of another hour.
    if (loading.hasError) _last = null;
    final last = _last;
    final reach = last != null && last.from == key.from ? last.reach : null;

    final screen = MediaQuery.sizeOf(context).height;
    final top = MediaQuery.paddingOf(context).top;
    // Pulled all the way up, the sheet stops under the way back.
    final bar = top + kMinInteractiveDimension + AppSpacing.sm * 2;
    return StatusBarIcons(
      light: Theme.of(context).brightness == Brightness.dark,
      child: PopScope(
        canPop: _picked == null,
        onPopInvokedWithResult: (popped, _) {
          if (!popped) setState(() => _picked = null);
        },
        child: Scaffold(
          body: MapSheetLayout(
            maxSize: (1 - bar / screen).clamp(
              AppSizes.sheetHalf,
              AppSizes.sheetFull,
            ),
            map: ReachMapView(
              from: _from.position,
              reach: reach,
              picked: _picked,
              padding: EdgeInsets.fromLTRB(
                AppSpacing.xl,
                bar + AppSpacing.sm,
                AppSpacing.xl,
                screen * AppSizes.sheetPeek + AppSpacing.xl,
              ),
              onTap: _ask,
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
                    child: _Top(from: _from, onChange: _changeFrom),
                  ),
                ),
              ),
            ],
            sheetChildren: switch (_picked) {
              final p? => [
                _Answer(
                  point: p,
                  time: reach?.to(p),
                  leaving: leaving,
                  known: reach != null,
                  onClose: () => setState(() => _picked = null),
                  onRoutes: () => _routesTo(names(p)),
                  onLeaveFrom: () => _leaveFrom(names(p)),
                ),
              ],
              null => [
                _Header(at: _at, onChanged: (t) => setState(() => _at = t)),
                if (loading.hasError && reach == null)
                  ErrorState(
                    onRetry: () => ref.invalidate(reachMapProvider(key)),
                  )
                else ...[
                  _Night(
                    leaving: leaving,
                    onChanged: (t) => setState(() => _at = t),
                  ),
                  if (reach == null)
                    const SkeletonList(
                      count: 4,
                      label: 'Calculando hasta dónde llegas',
                    )
                  else
                    _Places(from: _from, reach: reach, onTap: _routesTo),
                ],
              ],
            },
          ),
        ),
      ),
    );
  }
}

/// The way back and the place one leaves from, over the map.
class _Top extends StatelessWidget {
  const _Top({required this.from, required this.onChange});

  final Place from;
  final VoidCallback onChange;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final surface = cs.brightness == Brightness.dark
        ? cs.surfaceContainerHigh
        : cs.surfaceContainerLowest;
    return Row(
      children: [
        IconButton.filled(
          tooltip: 'Volver',
          style: IconButton.styleFrom(
            backgroundColor: surface,
            foregroundColor: cs.onSurface,
            elevation: AppElevation.level2,
          ),
          onPressed: () => Navigator.of(context).maybePop(),
          icon: const Icon(Icons.arrow_back),
        ),
        const SizedBox(width: AppSpacing.sm),
        Expanded(
          child: Semantics(
            button: true,
            hint: 'Cambiar',
            child: Material(
              color: surface,
              elevation: AppElevation.level2,
              borderRadius: AppRadii.pill,
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: onChange,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    minHeight: kMinInteractiveDimension,
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.lg,
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: NumText(
                            'Desde ${from.spoken}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                        ),
                        const SizedBox(width: AppSpacing.sm),
                        Icon(
                          Icons.edit_outlined,
                          size: 20,
                          color: cs.onSurfaceVariant,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.at, required this.onChanged});

  final DateTime? at;
  final ValueChanged<DateTime?> onChanged;

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.gutter,
        0,
        AppSpacing.sm,
        AppSpacing.sm,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: double.infinity,
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Semantics(
                  header: true,
                  child: Text('Hasta dónde llego', style: tt.headlineSmall),
                ),
                DepartTimeButton(at: at, onChanged: onChanged),
              ],
            ),
          ),
          Text('Toca el mapa y mira cuánto tardas.', style: tt.bodyMedium),
        ],
      ),
    );
  }
}

/// Hardly any bus at that hour: says when they are back.
class _Night extends ConsumerWidget {
  const _Night({required this.leaving, required this.onChanged});

  final DateTime leaving;
  final ValueChanged<DateTime?> onChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lines = ref.watch(
      transitNetworkProvider.select((n) => n.value?.lines),
    );
    if (lines == null) return const SizedBox.shrink();
    final back = ServiceStatus.at(lines, leaving).resumesAt;
    if (back == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.gutter,
        0,
        AppSpacing.gutter,
        AppSpacing.sm,
      ),
      child: InfoBanner(
        icon: Icons.bedtime_outlined,
        message: 'A esta hora casi no pasan buses.',
        actionLabel: 'Ver a las ${Fmt.time(back)}',
        onAction: () => onChanged(back),
      ),
    );
  }
}

/// The rider's places and the usual ones, the nearest in time first.
class _Places extends ConsumerWidget {
  const _Places({required this.from, required this.reach, required this.onTap});

  final Place from;
  final ReachMap reach;
  final ValueChanged<Place> onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tt = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final near = <({Place place, IconData icon, Duration time})>[];
    final far = <String>[];
    void add(Place p, IconData icon) {
      // The place itself, or next to it.
      if (GeoUtils.haversine(p.position, from.position) < 300) return;
      final t = reach.to(p.position);
      t == null ? far.add(p.name) : near.add((place: p, icon: icon, time: t));
    }

    for (final s in ref.watch(savedPlacesProvider)) {
      add(s.asPlace, s.kind.icon);
    }
    for (final p in kLandmarks) {
      add(p, p.icon);
    }
    near.sort((a, b) => a.time.compareTo(b.time));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final (:place, :icon, :time) in near)
          ListTile(
            leading: Icon(icon),
            title: NumText(place.name),
            trailing: NumText(
              Fmt.duration(time),
              style: tt.titleMedium!.copyWith(
                fontFeatures: AppTypography.tabular,
              ),
            ),
            onTap: () => onTap(place),
          ),
        if (far.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.gutter,
              AppSpacing.md,
              AppSpacing.gutter,
              0,
            ),
            child: NumText(
              'A más de una hora: ${_listed(far)}.',
              style: tt.bodyMedium!.copyWith(color: cs.onSurfaceVariant),
            ),
          ),
      ],
    );
  }

  static String _listed(List<String> names) => names.length < 2
      ? names.join()
      : '${names.sublist(0, names.length - 1).join(', ')} y ${names.last}';
}

/// What the rider asked: how long to a point of the map.
class _Answer extends ConsumerWidget {
  const _Answer({
    required this.point,
    required this.time,
    required this.leaving,
    required this.known,
    required this.onClose,
    required this.onRoutes,
    required this.onLeaveFrom,
  });

  final LatLng point;

  /// Null: more than an hour.
  final Duration? time;
  final DateTime leaving;

  /// False while the map is being worked out.
  final bool known;
  final VoidCallback onClose, onRoutes, onLeaveFrom;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tt = Theme.of(context).textTheme;
    final stop = ref.watch(stopsOnFootProvider(point))?.firstOrNull?.stop;
    final near = stop == null ? null : 'Cerca de la parada ${stop.name}';
    final (answer, detail) = switch (time) {
      _ when !known => ('Calculando…', near),
      null => ('Más de una hora', near),
      final t => (
        Fmt.duration(t),
        [
          'Llegas a las ${Fmt.eta(leaving.add(t))}',
          if (stop != null) 'cerca de la parada ${stop.name}',
        ].join(', '),
      ),
    };
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.gutter,
        0,
        AppSpacing.sm,
        0,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Semantics(
                  liveRegion: true,
                  container: true,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      NumText(answer, style: tt.headlineMedium),
                      if (detail != null) NumText(detail, style: tt.bodyMedium),
                    ],
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Quitar el punto',
                onPressed: onClose,
                icon: const Icon(Icons.close),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: [
              FilledButton(onPressed: onRoutes, child: const Text('Ver rutas')),
              OutlinedButton(
                onPressed: onLeaveFrom,
                child: const Text('Salir desde aquí'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
