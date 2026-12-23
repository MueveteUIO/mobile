import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';

import '../../../core/platform/share_text.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/widgets.dart';
import '../../../data/providers.dart';
import '../../live/domain/line_status.dart';
import '../../map/application/location_controller.dart';
import '../../map/presentation/widgets/map_layers.dart';
import '../../map/vector/vector_map.dart';
import '../../planner/application/recurring_trips.dart';
import '../../profile/application/settings_controller.dart';
import '../../qa/application/qa_recorder.dart';
import '../../qa/domain/trip_recording.dart';
import '../../qa/presentation/qa_marks.dart';
import '../../reports/application/reports_controller.dart';
import '../../reports/presentation/report_widgets.dart';
import '../../tracking/application/trip_alerts.dart';
import '../../tracking/application/trip_follower.dart';
import '../../tracking/domain/trip_tracker.dart';
import '../application/in_words.dart';
import '../application/learning.dart';
import '../application/places.dart';
import '../application/route_query.dart';
import '../application/trip_progress.dart';
import '../domain/routing.dart';
import 'itinerary_detail_screen.dart';
import 'widgets/itinerary_map.dart';
import 'widgets/leg_timeline.dart';
import 'widgets/trip_vector_map.dart';

/// Whether the "Simular avance" demo switch is offered. Never in a store
/// build: a rider who turns it on sees stops pass while the bus stands
/// still. Debug builds keep it, and a presentation build can opt in with
/// `--dart-define=MUEVETE_DEMO=true`.
const bool kTripDemo = kDebugMode || bool.fromEnvironment('MUEVETE_DEMO');

/// Trip mode, step by step. The GPS moves it forward (the same filtered
/// stream as the home map, never a second one): stops pass when the bus
/// passes them, the route is made again when the rider leaves it, and the
/// rider is warned two stops before getting off and again at the last one.
/// All of it goes on with the screen off. Only without GPS is there a button
/// to go to the next step.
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
  late TripFollower _trip = TripFollower(widget.itinerary);

  /// The part of the map under the card and the sheet: the rider is drawn in
  /// the middle of the rest.
  final ValueNotifier<EdgeInsets> _covered = ValueNotifier(EdgeInsets.zero);
  final GlobalKey _card = GlobalKey();
  double _sheet = _sheetSize;

  /// Pulled all the way up, the sheet stops under the card: what to do now
  /// is never covered.
  double _maxSheet = AppSizes.sheetFull;

  /// Just what a trip needs, to leave the rest to the map.
  static const _sheetSize = 0.36;

  final MapController _map = MapController();
  final ValueNotifier<LatLng?> _gps = ValueNotifier(null);

  /// [_gps] on the line of the bus the rider is on. Null on foot: people
  /// cross parks and change pavements, and the dot has to say so.
  final ValueNotifier<LatLng?> _snapped = ValueNotifier(null);
  late final Learning _learning;
  late final TripAlerts _alerts;
  late final QaRecorder _qa;
  late final AppLifecycleListener _life;

  late final Listenable _moved = Listenable.merge([_gps, _snapped]);

  /// Since when the rider stands at the stop of the current step.
  DateTime? _waitingSince;

  /// Notices what happens without a fix: a wait that is too long, a GPS that
  /// went quiet, a train on its way under the ground.
  Timer? _tick;
  late DateTime _lastFix;

  late final DateTime _leftAt;
  Duration _took = Duration.zero;

  /// Another plan is on its way, when the last one was asked for, and whether
  /// it found nothing.
  bool _rerouting = false;
  DateTime? _reroutedAt;
  bool _noWay = false;
  (int, int)? _spokenAt;
  String _spoken = '';
  bool _simulate = false;
  Timer? _sim;
  late final LocationController _location;
  bool _tracking = false;

  TripPlan get _plan => _trip.plan;
  TripUpdate? get _live => _trip.live;
  int get _step => _trip.step;
  bool get _done => _trip.done;

  /// The current step is on the Metro, where no GPS reaches.
  bool get _underground {
    final step = _trip.current;
    if (step == null || step.kind == TripStepKind.walk) return false;
    final line = _trip.itinerary.legs[step.legIndex].line;
    return line?.mode.underground ?? false;
  }

  /// Whether the rider has to say when a step is over: no permission, a
  /// tunnel, or a Metro station, where the GPS is about to go.
  bool get _manual =>
      !_done &&
      (!_tracking ||
          _trip.estimated ||
          (_underground && _trip.current!.kind == TripStepKind.board) ||
          ref.read(clockProvider)().difference(_lastFix) >
              const Duration(seconds: 45));

  /// Why there is a button to press, and what it is for.
  String get _whyManual => switch (_trip.current?.kind) {
    TripStepKind.board when _underground =>
      'En el Metro no hay GPS. Toca «Ya me subí» y te ubicamos por horario.',
    TripStepKind.ride when _trip.estimated =>
      'En el Metro no hay GPS: te ubicamos por horario.',
    _ when _tracking => 'Sin señal de GPS: avanza con el botón.',
    _ => 'Sin GPS: avanza con el botón.',
  };

  @override
  void initState() {
    super.initState();
    _location = ref.read(locationControllerProvider.notifier);
    _learning = ref.read(learningProvider);
    _alerts = ref.read(tripAlertsProvider);
    _qa = ref.read(qaRecorderProvider.notifier);
    _life = AppLifecycleListener(onShow: _alerts.clear);
    _lastFix = _leftAt = ref.read(clockProvider)();
    _tick = Timer.periodic(const Duration(seconds: 5), (_) => _onTick());
    _watchWait();
    _measureAfterFrame();
    ref.listenManual(
      networkGraphProvider,
      (_, graph) => _trip.walks = graph.value?.walks,
      fireImmediately: true,
    );
    // Starting a trip is the choice that says what this rider values.
    ref
        .read(routeOptionsProvider(widget.query.base))
        .whenData((shown) => _learning.tripChosen(widget.itinerary, shown));
    if (ref.read(locationControllerProvider).granted) _track();
    // Every fix, also those in the same place: time passes at the stop.
    ref.listenManual(locationControllerProvider, (before, now) {
      // Location turned on halfway: the trip follows from here.
      if (now.granted && !_tracking && !_done) setState(_track);
      final p = now.position;
      if (_tracking && p != null && now.fixAt != before?.fixAt) _onGps(p);
    });
  }

  void _track() {
    _tracking = true;
    _lastFix = ref.read(clockProvider)();
    // Permission first: Android never shows the notification of a service
    // that started without it, and that one says the trip is still on.
    _alerts.prepare().whenComplete(() {
      if (mounted && !_done) _follow();
    });
    _record();
  }

  /// The loader may rebuild with a re-planned itinerary (e.g. after the
  /// network reloads). Keep the progress when it is the same route (only
  /// times changed); otherwise start over. A route already changed on the way
  /// is newer than the loader's.
  @override
  void didUpdateWidget(covariant _Trip old) {
    super.didUpdateWidget(old);
    if (identical(old.itinerary, widget.itinerary) ||
        !identical(old.itinerary, _trip.itinerary)) {
      return;
    }
    final sameRoute =
        tripRouteKey(old.itinerary) == tripRouteKey(widget.itinerary);
    if (sameRoute) {
      _trip.retime(widget.itinerary);
    } else {
      _trip = TripFollower(widget.itinerary, walks: _trip.walks);
      _sim?.cancel();
      _sim = null;
      _simulate = false;
      _watchWait();
      if (_tracking) {
        _follow();
        _record();
      }
    }
  }

  void _follow() => _location.startTracking(holder: this, keepAlive: true);

  /// A no-op outside QA builds.
  void _record() => _qa.start(
    this,
    title: '${widget.query.origin.name} a ${widget.query.destination.name}',
    trip: widget.itinerary,
  );

  void _measureAfterFrame() =>
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _measure();
        if (!mounted) return;
        final height = MediaQuery.sizeOf(context).height;
        final room = 1 - (_covered.value.top + AppSpacing.md) / height;
        final max = room.clamp(AppSizes.sheetHalf, AppSizes.sheetFull);
        if (max != _maxSheet) setState(() => _maxSheet = max);
      });

  void _measure() {
    if (!mounted) return;
    final height = MediaQuery.sizeOf(context).height;
    final card = _card.currentContext?.findRenderObject();
    _covered.value = EdgeInsets.only(
      top: card is RenderBox && card.hasSize
          ? card.localToGlobal(Offset(0, card.size.height)).dy
          : 0,
      // With the sheet over the whole map there is no middle to look for.
      bottom: height * math.min(_sheet, AppSizes.sheetHalf),
    );
  }

  /// Starts or stops counting the wait, after any change of step.
  void _watchWait() {
    final waiting = !_done && _plan.steps[_step].kind == TripStepKind.board;
    _waitingSince = waiting ? ref.read(clockProvider)() : null;
  }

  @override
  void dispose() {
    _sim?.cancel();
    _tick?.cancel();
    _life.dispose();
    _alerts.clear();
    _qa.stop(this);
    for (final (:trip, :rides) in _trip.finish()) {
      _learning.ridesFinished(trip, rides);
    }
    if (_tracking) _location.stopTracking(holder: this);
    _gps.dispose();
    _snapped.dispose();
    _covered.dispose();
    _map.dispose();
    super.dispose();
  }

  void _onTick() {
    if (!mounted || _done) return;
    final passed = _trip.tick(ref.read(clockProvider)());
    _snap();
    setState(() {});
    if (passed.isNotEmpty) _arrived(StepBy.clock);
  }

  void _onGps(LatLng p) {
    final fix = ref.read(locationControllerProvider);
    if (TripFollower.tooVague(fix.accuracy)) return;
    _gps.value = p;
    _lastFix = ref.read(clockProvider)();
    final passed = _trip.add(
      p,
      accuracy: fix.accuracy,
      at: fix.fixAt ?? DateTime.now(),
    );
    _snap();
    setState(() {});
    for (final s in passed) {
      if (s.kind == TripStepKind.board) _boarded(s);
    }
    if (passed.isNotEmpty) _arrived(StepBy.gps);
    if (_trip.lost) {
      _reroute(p);
    } else if (!_rerouting) {
      _noWay = false;
    }
  }

  void _snap() {
    final live = _live;
    _snapped.value =
        !_done &&
            live != null &&
            live.onRoute &&
            _trip.itinerary.legs[live.legIndex].type == LegType.ride
        ? live.point
        : null;
  }

  /// The trip no longer gets the rider there from [here]: another one does,
  /// without asking. The rider may be on a bus, looking out of the window.
  Future<void> _reroute(LatLng here) async {
    final now = ref.read(clockProvider)();
    final last = _reroutedAt;
    if (_rerouting ||
        (last != null && now.difference(last) < const Duration(minutes: 1))) {
      return;
    }
    _rerouting = true;
    _reroutedAt = now;
    try {
      final planner = await ref.read(routePlannerProvider.future);
      final options = await planner.plan(
        origin: here,
        destination: widget.query.destination.position,
        departAt: now,
        reducedFare: ref.read(settingsProvider).reducedFare,
        avoid: {
          for (final id in widget.query.avoid.split(','))
            if (id.isNotEmpty) id,
        },
      );
      // Back on the route meanwhile, or home already.
      if (!mounted || !_trip.lost) return;
      _noWay = options.isEmpty;
      if (options.isNotEmpty) {
        final next = _learning.choice.rank(options).first;
        _trip.follow(next);
        _qa.route(next);
        _watchWait();
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Nueva ruta desde donde estás')),
        );
      }
      setState(() {});
    } catch (e) {
      debugPrint('Trip mode: no other plan ($e)');
      if (mounted) setState(() => _noWay = true);
    } finally {
      _rerouting = false;
    }
  }

  void _advance([StepBy by = StepBy.rider]) {
    if (_done) return;
    _trip.advance(at: ref.read(clockProvider)());
    _snap();
    setState(() {});
    _arrived(by);
  }

  /// The GPS saw the rider leave on the bus: for whoever is waiting further
  /// on, that is the news. Only with permission, and it carries the stop, not
  /// the rider's position.
  void _boarded(TripStep s) {
    final line = _trip.itinerary.legs[s.legIndex].line;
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
  void _arrived(StepBy by) {
    _qa.step(_step, by);
    _alert();
    _watchWait();
    if (_done) {
      _took = ref.read(clockProvider)().difference(_leftAt);
      _setSimulate(false);
      // Whoever arrives pockets the phone with this screen open.
      _location.stopTracking(holder: this);
    }
    try {
      _map.move(_position, 16);
    } catch (_) {}
  }

  /// Two cues before getting off, so nobody misses the stop with the phone
  /// in a pocket: a nudge at two stops, a stronger double buzz at the
  /// last one. With the screen off or another app open they are
  /// notifications: the system ignores the haptics of an app nobody sees.
  /// The instruction card is a live region, so TalkBack and VoiceOver read
  /// the new text on their own, and nobody needs to hear it twice.
  void _alert() {
    final alert = _trip.alert;
    if (alert == null) return;
    final AppSettings(vibration: vibrate, :voice) = ref.read(settingsProvider);
    final hidden = switch (WidgetsBinding.instance.lifecycleState) {
      AppLifecycleState.hidden || AppLifecycleState.paused => true,
      _ => false,
    };
    final read =
        !hidden &&
        WidgetsBinding
            .instance
            .platformDispatcher
            .accessibilityFeatures
            .accessibleNavigation;
    if (voice && !read) _alerts.say(alert);
    if (hidden) {
      _alerts.show(alert, vibrate: vibrate);
    } else if (vibrate) {
      if (alert.cue == TripCue.prepare) {
        HapticFeedback.mediumImpact();
      } else {
        HapticFeedback.heavyImpact();
        Future.delayed(const Duration(milliseconds: 180), () {
          if (mounted) HapticFeedback.heavyImpact();
        });
      }
    }
  }

  void _setSimulate(bool on) {
    _sim?.cancel();
    _sim = null;
    if (on) {
      _sim = Timer.periodic(const Duration(seconds: 4), (_) {
        _advance(StepBy.demo);
      });
    }
    if (mounted) setState(() => _simulate = on);
  }

  String _arrivalText() {
    if (_done) return '${Fmt.duration(_took)} de viaje';
    final live = _live;
    final it = _trip.itinerary;
    final at = live?.arrival ?? it.departAt.add(it.duration);
    if (live == null) return 'Llegas ~${Fmt.time(at)}';
    return Fmt.arrival(
      at,
      now: ref.read(clockProvider)(),
      about: live.estimated,
    );
  }

  void _share() => shareText(
    context,
    arrivalInWords(
      _trip.itinerary,
      to: widget.query.destination,
      at: _done ? null : _live?.arrival ?? _trip.itinerary.arriveAt,
      leg: _done ? null : _plan.steps[_step].legIndex,
    ),
  );

  /// A new search from here to the same place, without [avoid].
  void _replan({TransitLine? avoid}) {
    final here = _gps.value ?? _plan.positionBefore(_step);
    context.pushReplacement(
      RouteQuery(
        origin: Place.left(here),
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
      estimated: _trip.stepEstimated,
    );
    final leg = step == null ? null : _trip.itinerary.legs[step.legIndex];
    final lineId = leg?.line?.id;
    final tt = Theme.of(context).textTheme;
    final style = leg == null ? null : legStyle(context, leg);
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
        if (ins.boardAt case final stop?) 'En $stop',
        if (ins.subtitle.isNotEmpty) ins.subtitle,
        if (ins.nextStop != null && !ins.alightNext)
          'Próxima parada: ${ins.nextStop}',
      ].join('. ');
    }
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
          initialSize: _sheetSize,
          maxSize: _maxSheet,
          onSizeChanged: (size) {
            _sheet = size;
            _measure();
          },
          map: ref.watch(vectorMapsProvider)
              ? TripVectorMap(
                  itinerary: _trip.itinerary,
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
                  course: () => ref.read(locationControllerProvider).heading,
                  listenable: _moved,
                  covered: _covered,
                )
              : ItineraryMap(
                  itinerary: _trip.itinerary,
                  animate: false,
                  controller: _map,
                  bottomPadding: MediaQuery.sizeOf(context).height * _sheetSize,
                  extraLayers: [
                    ListenableBuilder(
                      listenable: _moved,
                      builder: (context, _) => UserLocationLayer(
                        simulated: _gps.value == null ? _position : null,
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
                  child: NotificationListener<SizeChangedLayoutNotification>(
                    onNotification: (_) {
                      _measureAfterFrame();
                      return true;
                    },
                    child: SizeChangedLayoutNotifier(
                      key: _card,
                      child: _InstructionCard(
                        instruction: ins,
                        spoken: _spoken,
                        prepare: prepare,
                        style: style,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
          sheetChildren: [
            // What needs an answer goes first, in sight without dragging.
            if (_noWay && !_done)
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.gutter,
                  0,
                  AppSpacing.gutter,
                  AppSpacing.lg,
                ),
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
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.gutter,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: NumText(_arrivalText(), style: tt.titleLarge),
                      ),
                      IconButton(
                        tooltip: _done
                            ? 'Avisar que llegaste'
                            : 'Compartir tu llegada',
                        onPressed: _share,
                        icon: Icon(Icons.adaptive.share),
                      ),
                    ],
                  ),
                  if (_manual) Text(_whyManual, style: tt.bodyMedium),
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
            if (lineId != null) ...[
              SectionHeader(
                _underground ? '¿Cómo va el Metro?' : '¿Cómo va tu bus?',
              ),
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
                            : _underground
                            ? kMetroReports
                            : kRidingReports)
                      // The wait is known only once it has lasted.
                      if (t != ReportType.noPasa || waited > 0)
                        Padding(
                          padding: const EdgeInsets.only(right: AppSpacing.sm),
                          child: ReportChip(
                            type: t,
                            label: _underground && t == ReportType.lleno
                                ? 'Muy lleno'
                                : null,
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
            if (ref.watch(qaEnabledProvider)) const QaMarks(),
            if (step != null)
              Padding(
                padding: const EdgeInsets.only(top: AppSpacing.md),
                child: LegTimeline(
                  itinerary: _trip.itinerary,
                  originName: widget.query.origin.spoken,
                  destinationName: widget.query.destination.spoken,
                  currentLeg: step.legIndex,
                  delay:
                      live?.arrival.difference(_trip.itinerary.arriveAt) ??
                      Duration.zero,
                ),
              ),
            if (kTripDemo && !_done)
              SwitchListTile.adaptive(
                value: _simulate,
                onChanged: _setSimulate,
                title: const Text('Simular avance'),
              ),
          ],
          bottomBar: _manual
              ? Row(
                  children: [
                    IconButton.outlined(
                      tooltip: 'Terminar viaje',
                      onPressed: () => context.pop(),
                      icon: const Icon(Icons.close),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: FilledButton(
                        onPressed: _advance,
                        child: Text(
                          ins.actionLabel,
                          textAlign: TextAlign.center,
                        ),
                      ),
                    ),
                  ],
                )
              : SizedBox(
                  width: double.infinity,
                  child: _done
                      ? FilledButton(
                          // The route is over: nothing to go back to.
                          onPressed: () => context.go('/'),
                          child: const Text('Terminar viaje'),
                        )
                      : OutlinedButton(
                          onPressed: () => context.pop(),
                          child: const Text('Terminar viaje'),
                        ),
                ),
        ),
      ),
    );
  }
}

/// What to do now, over the map. Quito red is "alert" (Flag Roles): the card
/// turns red only for "get off now", always with its own icon and words.
class _InstructionCard extends StatelessWidget {
  const _InstructionCard({
    required this.instruction,
    required this.spoken,
    required this.prepare,
    required this.style,
  });

  final TripInstruction instruction;

  /// For TalkBack and VoiceOver, which read it when it changes.
  final String spoken;

  /// Two stops left.
  final bool prepare;

  /// Of the current leg; null once arrived.
  final TransitModeStyle? style;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final getOff = instruction.alightNext;
    final fg = getOff ? cs.onSecondaryContainer : cs.onPrimaryContainer;
    return Semantics(
      liveRegion: true,
      container: true,
      label: spoken,
      excludeSemantics: true,
      child: Material(
        color: getOff ? cs.secondaryContainer : cs.primaryContainer,
        borderRadius: AppRadii.card,
        elevation: AppElevation.level2,
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (getOff)
                Icon(Icons.notifications_active, color: fg, size: 32)
              else if (style case final style?)
                ModeIconCircle(style: style)
              else
                Icon(Icons.flag, color: fg),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (prepare)
                      Padding(
                        padding: const EdgeInsets.only(bottom: AppSpacing.xs),
                        child: Row(
                          children: [
                            Icon(Icons.notifications_none, size: 18, color: fg),
                            const SizedBox(width: AppSpacing.xs),
                            Flexible(
                              child: Text(
                                'Prepárate para bajar',
                                style: tt.labelLarge!.copyWith(color: fg),
                              ),
                            ),
                          ],
                        ),
                      ),
                    NumText(
                      instruction.title,
                      style: tt.titleLarge!.copyWith(color: fg),
                    ),
                    if (instruction.boardAt case final stop?)
                      NumText(
                        'En $stop',
                        style: tt.titleMedium!.copyWith(color: fg),
                      ),
                    if (instruction.subtitle.isNotEmpty)
                      NumText(
                        instruction.subtitle,
                        style: tt.titleMedium!.copyWith(
                          color: fg,
                          fontFeatures: AppTypography.tabular,
                        ),
                      ),
                    if (instruction.nextStop != null && !getOff)
                      NumText(
                        'Próxima parada: ${instruction.nextStop}',
                        style: tt.bodyMedium!.copyWith(color: fg),
                      ),
                  ],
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
      0,
      AppSpacing.gutter,
      AppSpacing.lg,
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
