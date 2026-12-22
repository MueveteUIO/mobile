import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';

import '../../../core/geo/geo.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/widgets.dart';
import '../../../data/providers.dart';
import '../../live/domain/line_status.dart';
import '../../map/application/location_controller.dart';
import '../../map/presentation/widgets/map_layers.dart';
import '../../map/vector/vector_map.dart';
import '../../planner/application/recurring_trips.dart';
import '../../profile/application/settings_controller.dart';
import '../../reports/application/reports_controller.dart';
import '../../reports/presentation/report_widgets.dart';
import '../../tracking/domain/trip_tracker.dart';
import '../application/learning.dart';
import '../application/places.dart';
import '../application/route_query.dart';
import '../application/trip_progress.dart';
import '../domain/routing.dart';
import 'itinerary_detail_screen.dart';
import 'widgets/itinerary_map.dart';
import 'widgets/trip_vector_map.dart';

/// Whether the "Simular avance" demo switch is offered. Never in a store
/// build: a rider who turns it on sees stops pass while the bus stands
/// still. Debug builds keep it, and a presentation build can opt in with
/// `--dart-define=MUEVETE_DEMO=true`.
const bool kTripDemo = kDebugMode || bool.fromEnvironment('MUEVETE_DEMO');

/// S5 · Trip mode (step by step). Works without GPS: manual buttons or a
/// simulated progress. With GPS (the same filtered stream as the home map,
/// never a second one) the dot snaps onto the bus route, stops advance
/// when the bus passes them, and the rider is warned two stops before
/// getting off and again at the last one, like Moovit or Google Maps.
class TripModeScreen extends StatelessWidget {
  const TripModeScreen({super.key, required this.query, required this.index});

  final RouteQuery? query;
  final int index;

  @override
  Widget build(BuildContext context) => ItineraryLoader(
    query: query,
    index: index,
    builder: (context, q, it) => _Trip(query: q, itinerary: it),
  );
}

/// Identifies the physical route of [it] (legs, lines and stops), ignoring
/// times, so a re-planned copy of the same trip keeps the user's progress.
@visibleForTesting
String tripRouteKey(Itinerary it) => [
  for (final l in it.legs)
    '${l.type.name}:${l.line?.id ?? ''}:${l.from.id}-${l.to.id}',
].join('|');

class _Trip extends ConsumerStatefulWidget {
  const _Trip({required this.query, required this.itinerary});

  final RouteQuery query;
  final Itinerary itinerary;

  @override
  ConsumerState<_Trip> createState() => _TripState();
}

class _TripState extends ConsumerState<_Trip> {
  late TripPlan _plan = TripPlan(widget.itinerary);
  final MapController _map = MapController();
  final ValueNotifier<LatLng?> _gps = ValueNotifier(null);

  /// [_gps] snapped onto the current leg's path, when close to it.
  final ValueNotifier<LatLng?> _snapped = ValueNotifier(null);
  late TripTracker _tracker = TripTracker(widget.itinerary);
  late final Learning _learning;

  /// Latest answer of [_tracker]; null without GPS or before the trip.
  TripUpdate? _live;
  late final Listenable _moved = Listenable.merge([_gps, _snapped]);
  int _step = 0;

  /// Since when the rider stands at the stop of the current step, and the
  /// clock that notices it has been too long.
  DateTime? _waitingSince;
  Timer? _waitTick;
  (int, int)? _spokenAt;
  String _spoken = '';
  bool _simulate = false;
  Timer? _sim;
  late final LocationController _location;
  bool _tracking = false;

  /// Distance along its leg's path of each ride step's stop (cached).
  final Map<int, double> _alongTarget = {};

  @override
  void initState() {
    super.initState();
    _location = ref.read(locationControllerProvider.notifier);
    _learning = ref.read(learningProvider);
    _watchWait();
    // Starting a trip is the choice that says what this rider values.
    ref
        .read(routeOptionsProvider(widget.query.base))
        .whenData((shown) => _learning.tripChosen(widget.itinerary, shown));
    if (ref.read(locationControllerProvider).granted) {
      _tracking = true;
      _location.startTracking(holder: this);
      // Every fix, also those in the same place: time passes at the stop.
      ref.listenManual(locationControllerProvider, (before, now) {
        final p = now.position;
        if (p != null && now.fixAt != before?.fixAt) _onGps(p);
      });
    }
  }

  /// The loader may rebuild with a re-planned itinerary (e.g. after the
  /// network reloads). Keep the progress when it is the same route (only
  /// times changed); otherwise start over.
  @override
  void didUpdateWidget(covariant _Trip old) {
    super.didUpdateWidget(old);
    if (identical(old.itinerary, widget.itinerary)) return;
    final sameRoute =
        tripRouteKey(old.itinerary) == tripRouteKey(widget.itinerary);
    _plan = TripPlan(widget.itinerary);
    if (sameRoute) {
      _step = _step.clamp(0, _plan.length);
    } else {
      _step = 0;
      _alongTarget.clear();
      _tracker = TripTracker(widget.itinerary);
      _live = null;
      _sim?.cancel();
      _sim = null;
      _simulate = false;
      _watchWait();
    }
  }

  /// Starts or stops counting the wait, after any change of step.
  void _watchWait() {
    final waiting = !_done && _plan.steps[_step].kind == TripStepKind.board;
    _waitTick?.cancel();
    _waitTick = null;
    _waitingSince = waiting ? ref.read(clockProvider)() : null;
    if (waiting) {
      _waitTick = Timer.periodic(const Duration(seconds: 30), (_) {
        if (mounted) setState(() {});
      });
    }
  }

  @override
  void dispose() {
    _sim?.cancel();
    _waitTick?.cancel();
    _tracker.finish();
    _learning.ridesFinished(widget.itinerary, _tracker.takeObservations());
    if (_tracking) _location.stopTracking(holder: this);
    _gps.dispose();
    _snapped.dispose();
    _map.dispose();
    super.dispose();
  }

  bool get _done => _step >= _plan.length;

  void _onGps(LatLng p) {
    _gps.value = p;
    final fix = ref.read(locationControllerProvider);
    final live = _tracker.add(
      p,
      accuracy: fix.accuracy,
      at: fix.fixAt ?? DateTime.now(),
    );
    setState(() => _live = live);
    if (_done) {
      _snapped.value = null;
      return;
    }
    // One fix can be past several stops (GPS lost in a tunnel, a fast
    // Ecovía): catch up on all of them, with a single alert at the end.
    final from = _step;
    while (!_done && _passed(p)) {
      final s = _plan.steps[_step];
      if (s.kind == TripStepKind.board) _boarded(s);
      setState(() => _step++);
    }
    if (_step != from) _arrived();
    if (_done) {
      _snapped.value = null;
      return;
    }
    _snapped.value = live != null && live.onRoute ? live.point : null;
  }

  /// Whether the rider at [p] has already reached the current step.
  bool _passed(LatLng p) {
    final step = _plan.steps[_step];
    if (step.kind == TripStepKind.board) {
      return _live?.legIndex == step.legIndex && _live!.aboard;
    }
    if (GeoUtils.haversine(p, step.target.position) < 60) return true;
    // The transit leg that can prove it: the one being ridden or, while
    // walking to a stop, the one about to be boarded (the rider got on
    // without a fix near the stop, or forgot to tap).
    final leg = switch (step.kind) {
      TripStepKind.ride => step.legIndex,
      _ =>
        _step + 1 < _plan.steps.length &&
                _plan.steps[_step + 1].kind == TripStepKind.board
            ? _plan.steps[_step + 1].legIndex
            : null,
    };
    if (leg == null) return false;
    // The tracker knows which pass of a looping route this is.
    final live = _live;
    if (live == null || !live.onRoute || live.legIndex != leg) return false;
    final path = widget.itinerary.legs[leg].path;
    final target = _alongTarget[_step] ??=
        GeoUtils.snapToPolyline(step.target.position, path)?.along ?? 0;
    // On the bus a stop counts once the rider is beyond it along the
    // route, even if no fix landed within 60 m of it.
    return step.kind == TripStepKind.ride
        ? live.alongLeg >= target - 20
        : live.alongLeg >= target + 100;
  }

  void _advance() {
    if (_done) return;
    setState(() => _step++);
    _arrived();
  }

  /// The GPS saw the rider leave on the bus: for whoever is waiting further
  /// on, that is the news. Only with permission, and it carries the stop, not
  /// the rider's position.
  void _boarded(TripStep s) {
    final line = widget.itinerary.legs[s.legIndex].line;
    if (line == null ||
        !ref.read(settingsProvider).shareRides ||
        ref.read(mueveteApiProvider) == null) {
      return;
    }
    ref
        .read(reportsControllerProvider.notifier)
        .submit(
          type: ReportType.pasoBus,
          position: s.target.position,
          lineId: line.id,
          stopId: s.target.id,
        );
  }

  /// After the step changed: alert, stop simulating at the end, recenter.
  void _arrived() {
    _alert();
    _watchWait();
    if (_done) _setSimulate(false);
    try {
      _map.move(_position, 16);
    } catch (_) {}
  }

  /// Two cues before getting off, so nobody misses the stop with the phone
  /// in a pocket: a nudge at two stops, a stronger double buzz at the
  /// last one. The instruction card is a live region, so TalkBack and
  /// VoiceOver read the new text on their own.
  void _alert() {
    if (_done || !ref.read(settingsProvider).vibration) return;
    final s = _plan.steps[_step];
    if (s.kind != TripStepKind.ride) return;
    if (s.remainingInLeg == 2) {
      HapticFeedback.mediumImpact();
    } else if (s.remainingInLeg == 1) {
      HapticFeedback.heavyImpact();
      Future.delayed(const Duration(milliseconds: 180), () {
        if (mounted) HapticFeedback.heavyImpact();
      });
    }
  }

  void _setSimulate(bool on) {
    _sim?.cancel();
    _sim = null;
    if (on) {
      _sim = Timer.periodic(const Duration(seconds: 4), (_) => _advance());
    }
    if (mounted) setState(() => _simulate = on);
  }

  String _arrivalText() {
    if (_done) return 'Llegaste';
    final live = _live;
    final at =
        live?.arrival ??
        widget.itinerary.departAt.add(widget.itinerary.duration);
    return live == null
        ? 'Llegas ~${Fmt.time(at)}'
        : 'Llegas ${Fmt.time(at)} · '
              '${Fmt.duration(at.difference(ref.read(clockProvider)()))}';
  }

  /// A new search from here to the same place, without [avoid].
  void _replan({TransitLine? avoid}) {
    final here = _gps.value ?? _plan.positionBefore(_step);
    context.pushReplacement(
      RouteQuery(
        origin: Place(
          name: 'Mi ubicación',
          position: here,
          kind: PlaceKind.mapPoint,
        ),
        destination: widget.query.destination,
        avoid: [
          if (widget.query.avoid.isNotEmpty) widget.query.avoid,
          ?avoid?.id,
        ].join(','),
      ).location(),
    );
  }

  LatLng get _position =>
      _snapped.value ?? _gps.value ?? _plan.positionBefore(_step);

  @override
  Widget build(BuildContext context) {
    final step = _done ? null : _plan.steps[_step];
    final live = _live;
    final here = live != null && live.legIndex == step?.legIndex;
    final ins = _plan.instruction(
      _step,
      metersLeft: here ? live.metersLeftInLeg : null,
      timeLeft: here ? live.timeLeftInLeg : null,
    );
    final leg = step == null ? null : widget.itinerary.legs[step.legIndex];
    final lineId = leg?.line?.id;
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final style = leg == null ? null : legStyle(context, leg);
    // Quito red is "alert" (Flag Roles): the card turns red only for
    // "get off now", always with its own icon and words.
    final getOff = ins.alightNext;
    final prepare =
        step?.kind == TripStepKind.ride && step!.remainingInLeg == 2;
    // TalkBack and VoiceOver read the card when it changes: on every step
    // and every 100 m on foot, not with every fix.
    final moment = (
      _step,
      here && step?.kind == TripStepKind.walk
          ? (live.metersLeftInLeg / 100).ceil()
          : 0,
    );
    if (moment != _spokenAt) {
      _spokenAt = moment;
      _spoken = [
        if (prepare) 'Prepárate para bajar',
        ins.title,
        ins.subtitle,
        if (ins.nextStop != null && !getOff) 'Próxima parada: ${ins.nextStop}',
      ].join('. ');
    }
    final cardBg = getOff ? cs.secondaryContainer : cs.primaryContainer;
    final cardFg = getOff ? cs.onSecondaryContainer : cs.onPrimaryContainer;
    final next = _plan.nextLegHeadline(_step);
    final line = leg?.line;
    final waited = _waitingSince == null
        ? 0
        : ref.read(clockProvider)().difference(_waitingSince!).inMinutes;
    return PopScope(
      onPopInvokedWithResult: (_, _) =>
          ref.read(reportsControllerProvider.notifier).flush(),
      child: Scaffold(
        body: MapSheetLayout(
          initialSize: AppSizes.sheetHalf,
          map: ref.watch(vectorMapsProvider)
              ? TripVectorMap(
                  itinerary: widget.itinerary,
                  legIndex: step?.legIndex,
                  step: _step,
                  position: () => _position,
                  along: () {
                    final live = _live;
                    return live != null &&
                            live.onRoute &&
                            live.legIndex == step?.legIndex
                        ? live.alongLeg
                        : null;
                  },
                  listenable: _moved,
                  bottomPadding: MediaQuery.sizeOf(context).height * 0.5,
                )
              : ItineraryMap(
                  itinerary: widget.itinerary,
                  animate: false,
                  controller: _map,
                  bottomPadding: MediaQuery.sizeOf(context).height * 0.5,
                  extraLayers: [
                    ListenableBuilder(
                      listenable: _moved,
                      builder: (context, _) => UserLocationLayer(
                        simulated: _gps.value == null
                            ? _plan.positionBefore(_step)
                            : null,
                        snapped: _snapped.value,
                      ),
                    ),
                  ],
                ),
          overlays: [
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: SafeArea(
                bottom: false,
                child: Padding(
                  padding: const EdgeInsets.all(AppSpacing.gutter),
                  child: Semantics(
                    liveRegion: true,
                    container: true,
                    label: _spoken,
                    excludeSemantics: true,
                    child: Material(
                      color: cardBg,
                      borderRadius: AppRadii.card,
                      elevation: AppElevation.level2,
                      child: Padding(
                        padding: const EdgeInsets.all(AppSpacing.lg),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (getOff) ...[
                              Icon(
                                Icons.notifications_active,
                                color: cardFg,
                                size: 32,
                              ),
                              const SizedBox(width: AppSpacing.md),
                            ] else if (style != null) ...[
                              ModeIconCircle(style: style),
                              const SizedBox(width: AppSpacing.md),
                            ] else ...[
                              Icon(Icons.flag, color: cardFg),
                              const SizedBox(width: AppSpacing.md),
                            ],
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  if (prepare)
                                    Padding(
                                      padding: const EdgeInsets.only(
                                        bottom: AppSpacing.xs,
                                      ),
                                      child: Row(
                                        children: [
                                          Icon(
                                            Icons.notifications_none,
                                            size: 18,
                                            color: cardFg,
                                          ),
                                          const SizedBox(width: AppSpacing.xs),
                                          Flexible(
                                            child: Text(
                                              'Prepárate para bajar',
                                              style: tt.labelLarge!.copyWith(
                                                color: cardFg,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  Text(
                                    ins.title,
                                    style: tt.titleLarge!.copyWith(
                                      color: cardFg,
                                    ),
                                  ),
                                  NumText(
                                    ins.subtitle,
                                    style: tt.titleMedium!.copyWith(
                                      color: cardFg,
                                      fontFeatures: AppTypography.tabular,
                                    ),
                                  ),
                                  if (ins.nextStop != null && !ins.alightNext)
                                    Text(
                                      'Próxima parada: ${ins.nextStop}',
                                      style: tt.bodyMedium!.copyWith(
                                        color: cardFg,
                                      ),
                                    ),
                                ],
                              ),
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
          sheetChildren: [
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.gutter,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  NumText(_arrivalText(), style: tt.titleLarge),
                  const SizedBox(height: AppSpacing.xs),
                  Semantics(
                    label: 'Progreso del viaje',
                    value:
                        'Paso ${(_step + 1).clamp(1, _plan.length)} '
                        'de ${_plan.length}',
                    excludeSemantics: true,
                    child: LinearProgressIndicator(
                      value: _plan.length == 0 ? 1 : _step / _plan.length,
                    ),
                  ),
                  if (next != null) ...[
                    const SizedBox(height: AppSpacing.sm),
                    NumText('Siguiente: $next', style: tt.bodyLarge),
                  ],
                ],
              ),
            ),
            if (_live case final live? when !live.onRoute && !_done)
              Padding(
                padding: const EdgeInsets.all(AppSpacing.gutter),
                child: FilledButton.tonalIcon(
                  onPressed: _replan,
                  icon: const Icon(Icons.alt_route),
                  label: const Text('Te saliste de la ruta. Buscar otra'),
                ),
              ),
            if (step != null &&
                line != null &&
                leg != null &&
                waited >= suspiciousWait(leg.wait))
              _LongWait(
                line: line,
                minutes: waited,
                onReport: () => sendReportWithFeedback(
                  context,
                  ref,
                  type: ReportType.noPasa,
                  position: step.target.position,
                  lineId: line.id,
                  stopId: step.target.id,
                  waitedMin: waited,
                ),
                onReplan: () => _replan(avoid: line),
              ),
            if (lineId != null) ...[
              const SectionHeader('¿Cómo va tu bus?'),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.gutter,
                ),
                child: Row(
                  children: [
                    for (final t
                        in step?.kind == TripStepKind.board
                            ? kWaitingReports
                            : kRidingReports)
                      // The wait is known only once it has lasted.
                      if (t != ReportType.noPasa || waited > 0)
                        Padding(
                          padding: const EdgeInsets.only(right: AppSpacing.sm),
                          child: ReportChip(
                            type: t,
                            lineId: lineId,
                            onPressed: () => sendReportWithFeedback(
                              context,
                              ref,
                              type: t,
                              position: _position,
                              lineId: lineId,
                              stopId: step?.target.id,
                              waitedMin: t == ReportType.noPasa ? waited : null,
                            ),
                          ),
                        ),
                  ],
                ),
              ),
            ],
            if (kTripDemo && !_done)
              SwitchListTile.adaptive(
                value: _simulate,
                onChanged: _setSimulate,
                title: const Text('Simular avance'),
              ),
            if (!_tracking)
              Padding(
                padding: const EdgeInsets.all(AppSpacing.gutter),
                child: Text(
                  'Sin GPS: avanza con el botón.',
                  style: tt.bodySmall,
                ),
              ),
          ],
          bottomBar: Row(
            children: [
              IconButton.outlined(
                tooltip: 'Terminar viaje',
                onPressed: () => context.pop(),
                icon: const Icon(Icons.close),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: FilledButton(
                  onPressed: _done ? () => context.pop() : _advance,
                  child: Text(
                    _done ? 'Terminar viaje' : ins.actionLabel,
                    textAlign: TextAlign.center,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The bus is taking too long: say so, and offer the way out.
class _LongWait extends StatelessWidget {
  const _LongWait({
    required this.line,
    required this.minutes,
    required this.onReport,
    required this.onReplan,
  });

  final TransitLine line;
  final int minutes;
  final VoidCallback? onReport;
  final VoidCallback onReplan;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(
      AppSpacing.gutter,
      AppSpacing.lg,
      AppSpacing.gutter,
      0,
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          liveRegion: true,
          child: NumText(
            'Llevas $minutes min y ${line.badgeLabel} no llega',
            style: Theme.of(context).textTheme.titleMedium,
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.sm,
          children: [
            FilledButton.tonal(
              onPressed: onReplan,
              child: const Text('Ir por otra ruta'),
            ),
            if (onReport != null)
              OutlinedButton(
                onPressed: onReport,
                child: const Text('Avisar que no pasa'),
              ),
          ],
        ),
      ],
    ),
  );
}
