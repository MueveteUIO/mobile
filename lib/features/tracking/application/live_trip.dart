import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';

import '../../../core/clock.dart';
import '../../../core/geo/geo.dart';
import '../../../core/widgets/formatters.dart';
import '../../../data/providers.dart';
import '../../map/application/location_controller.dart';
import '../../planner/application/habits.dart';
import '../../profile/application/settings_controller.dart';
import '../../qa/application/qa_recorder.dart';
import '../../qa/domain/trip_recording.dart';
import '../../reports/application/reports_controller.dart';
import '../../routing/application/learning.dart';
import '../../routing/application/route_query.dart';
import '../../routing/application/trip_progress.dart';
import '../../routing/application/whereabouts.dart';
import '../../routing/domain/routing.dart';
import '../domain/ride_finder.dart';
import '../domain/trip_tracker.dart';
import 'trip_alerts.dart';
import 'trip_follower.dart';

/// The trip the rider is on, or null. It belongs to no screen: whoever looks
/// up a line halfway keeps being told where to get off.
final liveTripProvider = NotifierProvider<LiveTrips, LiveTrip?>(LiveTrips.new);

class LiveTrips extends Notifier<LiveTrip?> {
  LiveTrip? _running;

  @override
  LiveTrip? build() {
    ref.onDispose(() => _running?._release());
    return null;
  }

  /// Sets off along [itinerary]. A trip already going on ends, unless it is
  /// the same one.
  void start(RouteQuery query, Itinerary itinerary) {
    final now = _running;
    if (now != null && now.isAlong(query, itinerary)) return;
    now?._end();
    state = _running = LiveTrip._(ref, query, itinerary, forgotten: end);
  }

  void end() {
    _running?._end();
    state = _running = null;
  }
}

/// Identifies the physical route of [it] (legs, lines and stops), ignoring
/// times.
@visibleForTesting
String tripRouteKey(Itinerary it) => [
  for (final l in it.legs)
    '${l.type.name}:${l.line?.id ?? ''}:${l.from.id}-${l.to.id}',
].join('|');

/// Carries a [TripFollower] from the first step to the last with the fixes of
/// the phone: makes the route again when the rider leaves it, warns before
/// getting off, and goes on with the screen off or another one open. Whoever
/// shows it listens.
class LiveTrip extends ChangeNotifier {
  LiveTrip._(this._ref, this.query, this._chosen, {required this.forgotten})
    : follower = TripFollower(_chosen),
      _location = _ref.read(locationControllerProvider.notifier),
      _learning = _ref.read(learningProvider),
      _alerts = _ref.read(tripAlertsProvider),
      _qa = _ref.read(qaRecorderProvider.notifier) {
    _life = AppLifecycleListener(onShow: seenAgain);
    _lastFix = _leftAt = _movedOn = _now;
    _tick = Timer.periodic(const Duration(seconds: 5), (_) => _onTick());
    _watchWait();
    if (_teaches) {
      // Starting a trip is the choice that says what this rider values.
      _ref
          .read(routeOptionsProvider(query.base))
          .whenData((shown) => _learning.tripChosen(_chosen, shown));
      _ref
          .read(habitsProvider.notifier)
          .goesTo(
            query.destination,
            from: query.origin.position,
            arriveAt: _chosen.arriveAt,
          );
    }
    if (_ref.read(locationControllerProvider).granted) _track();
    // Through the container: what a provider listens to rests while nobody
    // shows that provider, and a trip goes on behind any screen.
    final container = _ref.container;
    _listening = <ProviderSubscription<Object?>>[
      container.listen<AsyncValue<NetworkGraph>>(networkGraphProvider, (
        _,
        now,
      ) {
        final graph = now.value;
        if (graph == null || graph == follower.buses?.graph) return;
        follower
          ..walks = graph.walks
          ..buses = RideFinder(graph);
      }, fireImmediately: true),
      // Every fix, also those in the same place: time passes at the stop.
      container.listen<LocationState>(locationControllerProvider, (
        before,
        now,
      ) {
        // Location turned on halfway: the trip follows from here.
        if (now.granted && !_tracking && !done) {
          _track();
          notifyListeners();
        }
        final p = now.position;
        if (_tracking && p != null && now.fixAt != before?.fixAt) _onGps(p);
      }),
    ];
  }

  /// Where it is shown.
  static const link = '/trip';

  /// The trips of a demo are nobody's.
  static const _teaches = !bool.fromEnvironment('MUEVETE_DEMO');

  final Ref _ref;
  final RouteQuery query;

  /// Called when nobody ended a trip that is over.
  final VoidCallback forgotten;

  /// The itinerary the rider set off with.
  final Itinerary _chosen;
  final TripFollower follower;
  final LocationController _location;
  final Learning _learning;
  final TripAlerts _alerts;
  final QaRecorder _qa;
  late final AppLifecycleListener _life;
  late final List<ProviderSubscription<Object?>> _listening;

  /// The last fix good enough to follow.
  final ValueNotifier<LatLng?> gps = ValueNotifier(null);

  /// [gps] on the line of the bus the rider is on. Null on foot: people cross
  /// parks and change pavements, and the dot has to say so.
  final ValueNotifier<LatLng?> snapped = ValueNotifier(null);

  /// Notices what happens without a fix: a wait that is too long, a GPS that
  /// went quiet, a train on its way under the ground.
  late final Timer _tick;
  late DateTime _lastFix;

  /// Since when the rider stands at the stop of the current step.
  DateTime? _waitingSince;

  /// When the last step passed.
  late DateTime _movedOn;

  /// Whether the rider has the trip in front. Set by the screen that shows it.
  bool Function() seen = _nobody;
  static bool _nobody() => false;

  late final DateTime _leftAt;
  Duration _took = Duration.zero;
  bool _tracking = false;

  /// Another plan is on its way, and since when the next one can be asked for.
  bool _rerouting = false;
  DateTime? _planAgainAt;

  /// How many times the route was made again from another place.
  int get reroutes => _reroutes;
  int _reroutes = 0;

  /// Off the route, and no other one was found.
  bool get noWay => _noWay && !done;
  bool _noWay = false;

  /// The cues of this ride already told, each once.
  final Set<(TripCue, String, bool)> _told = {};

  /// The corners already heard: a GPS that steps back does not repeat them.
  final Set<WalkStep> _heard = Set.identity();

  bool get simulated => _sim != null;
  Timer? _sim;
  bool _ended = false;

  DateTime get _now => _ref.read(clockProvider)();

  Itinerary get itinerary => follower.itinerary;
  TripPlan get plan => follower.plan;
  int get step => follower.step;
  bool get done => follower.done;
  TripUpdate? get live => follower.live;

  LatLng get position =>
      snapped.value ?? gps.value ?? plan.positionBefore(step);

  /// The current step is on the Metro, where no GPS reaches.
  bool get underground {
    final step = follower.current;
    if (step == null || step.kind == TripStepKind.walk) return false;
    return itinerary.legs[step.legIndex].line?.mode.underground ?? false;
  }

  /// Whether the rider has to say when a step is over: no permission, a
  /// tunnel, or a Metro station, where the GPS is about to go.
  bool get manual =>
      !done &&
      (!_tracking ||
          follower.estimated ||
          (underground && follower.current!.kind == TripStepKind.board) ||
          _now.difference(_lastFix) > const Duration(seconds: 45));

  /// Opened before its hour and away from where it begins: there is nothing to
  /// follow yet, and its first corner is not one near the rider.
  bool get early {
    final here = gps.value;
    return step == 0 &&
        !simulated &&
        here != null &&
        itinerary.departAt.difference(_now) > TripFollower.soon &&
        whereabouts(itinerary, here) != Whereabouts.onTheWay;
  }

  /// When it leaves, for a trip of another day or of much later, to whoever is
  /// already where it begins and until they get on.
  String? get leavesLater =>
      !early &&
          !simulated &&
          itinerary.departAt.difference(_now) > const Duration(hours: 1) &&
          !plan.steps.take(step + 1).any((s) => s.kind == TripStepKind.ride)
      ? 'Sale ${_leaves()}'
      : null;

  String _leaves() => Fmt.when(itinerary.departAt, _now);

  /// Why there is a button to press, and what it is for.
  String get whyManual => switch (follower.current?.kind) {
    TripStepKind.board when underground =>
      'En el Metro no hay GPS. Toca «Ya me subí» y te ubicamos por horario.',
    TripStepKind.ride when follower.estimated =>
      'En el Metro no hay GPS: te ubicamos por horario.',
    _ when _tracking => 'Sin señal de GPS: avanza con el botón.',
    _ => 'Sin GPS: avanza con el botón.',
  };

  /// What to do now.
  TripInstruction get instruction {
    if (early) {
      final start = itinerary.legs.first.from.position;
      return TripInstruction(
        title: 'Este viaje sale ${_leaves()}',
        subtitle:
            'Empieza a ${Fmt.distance(GeoUtils.haversine(gps.value!, start))} de ti',
        actionLabel: 'Ya estoy ahí',
      );
    }
    final now = live;
    final here = now != null && now.legIndex == follower.current?.legIndex;
    final next = plan.instruction(
      step,
      along: here && !manual ? now.alongLeg : null,
      metersLeft: here ? now.metersLeftInLeg : null,
      timeLeft: follower.toStop ?? (here ? now.timeLeftInLeg : null),
      estimated: follower.stopEstimated,
      near: follower.getOffNext,
    );
    final missed = follower.missed, wrong = follower.wrongBus;
    // A new plan already says where.
    if (missed == null && (wrong == null || !follower.lost)) return next;
    return TripInstruction(
      title: 'Bájate en la próxima parada',
      subtitle: missed == null
          ? wrongBusWords(wrong!)
          : 'Te pasaste de ${missed.name}',
      actionLabel: next.actionLabel,
      alightNext: true,
    );
  }

  String get arrivalText {
    if (done) return '${Fmt.duration(_took)} de viaje';
    final now = live;
    if (now == null) return 'Llegas ~${Fmt.eta(itinerary.arriveAt)}';
    return Fmt.arrival(now.arrival, now: _now, about: now.estimated);
  }

  /// "Pagaste $0.80 y caminaste 730 m", once there. Not when the route was made
  /// again: the last one does not count what was already behind.
  String? get totals {
    if (!done || _reroutes > 0 || itinerary.isWalkOnly) return null;
    final walked = itinerary.walkMeters;
    return 'Pagaste ${Fmt.money(itinerary.cost)}'
        '${walked < 50 ? '' : ' y caminaste ${Fmt.distance(walked)}'}';
  }

  /// Whole minutes at the stop of the current step.
  int get waited => switch (_waitingSince) {
    final since? => _now.difference(since).inMinutes,
    _ => 0,
  };

  /// Still on the way to the same place by the route of [it].
  bool isAlong(RouteQuery other, Itinerary it) =>
      !done &&
      other.destination.position == query.destination.position &&
      tripRouteKey(it) == tripRouteKey(itinerary);

  void _track() {
    _tracking = true;
    _lastFix = _now;
    // Permission first: Android never shows the notification of a service
    // that started without it, and that one says the trip is still on.
    _alerts.prepare().whenComplete(() {
      if (_ended || done) return;
      _location.startTracking(holder: this, keepAlive: true);
    });
    // A no-op outside QA builds.
    if (_teaches) {
      _qa.start(
        this,
        title: '${query.origin.name} a ${query.destination.name}',
        trip: _chosen,
      );
    }
  }

  /// Starts or stops counting the wait, after any change of step.
  void _watchWait() {
    final waiting = follower.current?.kind == TripStepKind.board;
    _waitingSince = waiting ? _now : null;
  }

  void _onTick() {
    // Left open in a pocket, it would keep the GPS on until the battery died.
    final still = _now.difference(_movedOn);
    if (still > (done ? _afterArriving : _withoutMoving)) return forgotten();
    if (done) return;
    final passed = follower.tick(_now);
    _snap();
    if (passed.isNotEmpty) _arrived(StepBy.clock);
    _alert();
    notifyListeners();
  }

  static const _afterArriving = Duration(minutes: 30);
  static const _withoutMoving = Duration(hours: 2);

  void _onGps(LatLng p) {
    if (simulated) return;
    final fix = _ref.read(locationControllerProvider);
    if (TripFollower.tooVague(fix.accuracy)) return;
    gps.value = p;
    _lastFix = _now;
    final passed = follower.add(
      p,
      accuracy: fix.accuracy,
      at: fix.fixAt ?? _lastFix,
    );
    _snap();
    for (final s in passed) {
      if (s.kind == TripStepKind.board) _boarded(s);
    }
    if (passed.isNotEmpty) _arrived(StepBy.gps);
    _tellCorner();
    _alert();
    if (follower.lost) {
      unawaited(_reroute(p));
    } else if (!_rerouting) {
      _noWay = false;
    }
    notifyListeners();
  }

  void _snap() {
    final now = live;
    snapped.value =
        !done &&
            !simulated &&
            now != null &&
            now.onRoute &&
            itinerary.legs[now.legIndex].type == LegType.ride
        ? now.point
        : null;
  }

  /// The trip no longer gets the rider there from [here]: another one does,
  /// without asking. The rider may be on a bus, looking out of the window.
  ///
  /// Nobody walks to another stop off a moving vehicle. While it is not known
  /// which bus it is, and the destination is not [_closeBy], the trip stays as
  /// it was and says that this is not its route: a few blocks on, the way it
  /// takes tells it, or the rider gets off and the new plan begins there.
  Future<void> _reroute(LatLng here) async {
    final now = _now;
    if (_rerouting || (_planAgainAt?.isAfter(now) ?? false)) return;
    _rerouting = true;
    _planAgainAt = now.add(const Duration(minutes: 1));
    try {
      final planner = await _ref.read(routePlannerProvider.future);
      Future<List<Itinerary>> plan({Aboard? aboard, bool further = false}) =>
          planner.plan(
            origin: here,
            destination: query.destination.position,
            departAt: now,
            reducedFare: _ref.read(settingsProvider).reducedFare,
            avoid: {
              for (final id in query.avoid.split(','))
                if (id.isNotEmpty) id,
            },
            aboard: aboard,
            further: further,
          );
      final bus = follower.aboardAt(here);
      final unknown = bus == null && follower.onWheels;
      var found = await plan(aboard: bus);
      // Half way, a long walk is better than being left there.
      if (found.isEmpty) found = await plan(aboard: bus, further: true);
      final options = [
        for (final o in found)
          if (!unknown || o.isWalkOnly && o.walkMeters <= _closeBy) o,
      ];
      if (unknown && options.isEmpty) {
        _planAgainAt = now.add(const Duration(seconds: 20));
      }
      // Back on the route meanwhile, or home already.
      if (_ended || !follower.lost) return;
      _noWay = options.isEmpty;
      if (options.isNotEmpty) {
        final next = _learning.choice.rank(options).first;
        follower.follow(next);
        _qa.route(next);
        _watchWait();
        _movedOn = now;
        _reroutes++;
        if (next.startsAboard) _alert();
      }
    } catch (e) {
      debugPrint('Live trip: no other plan ($e)');
      _noWay = true;
    } finally {
      _rerouting = false;
    }
    if (!_ended) notifyListeners();
  }

  /// Metres on foot worth getting off any vehicle for.
  static const _closeBy = 1000.0;

  /// The rider says that the current step is over.
  void advance([StepBy by = StepBy.rider]) {
    if (done) return;
    follower.advance(at: _now);
    _snap();
    _arrived(by);
    notifyListeners();
  }

  /// Meanwhile the phone's own place does not count: whoever shows a trip
  /// across the city is not on it.
  void simulate(bool on) {
    _sim?.cancel();
    _sim = on
        ? Timer.periodic(
            const Duration(seconds: 4),
            (_) => advance(StepBy.demo),
          )
        : null;
    if (on) gps.value = snapped.value = null;
    notifyListeners();
  }

  /// The GPS saw the rider leave on the bus: for whoever is waiting further
  /// on, that is the news. Only with permission, and it carries the stop, not
  /// the rider's position.
  void _boarded(TripStep s) {
    final line = itinerary.legs[s.legIndex].line;
    if (line == null ||
        !_ref.read(settingsProvider).shareRides ||
        _ref.read(mueveteApiProvider) == null) {
      return;
    }
    _ref
        .read(reportsControllerProvider.notifier)
        .submit(
          type: ReportType.pasoBus,
          position: s.target.position,
          lineId: line.id,
          stopId: s.target.id,
        );
  }

  /// After the step changed.
  void _arrived(StepBy by) {
    _qa.step(step, by);
    _alert();
    if (by != StepBy.rider) _tellStep();
    _watchWait();
    _movedOn = _now;
    if (!done) return;
    _took = _now.difference(_leftAt);
    _sim?.cancel();
    _sim = null;
    // Whoever arrives pockets the phone with the trip open.
    _location.stopTracking(holder: this);
  }

  /// Two cues before getting off, so nobody misses the stop with the phone
  /// in a pocket: a nudge to get ready, a stronger double buzz to stand up.
  /// With the trip out of sight (the screen off, another app, or another
  /// screen of this one) they are notifications: the system ignores the
  /// haptics of an app nobody sees. The instruction card is a live region, so
  /// TalkBack and VoiceOver read the new text on their own, and nobody needs
  /// to hear it twice.
  void _alert() {
    final alert = follower.alert;
    if (alert == null) {
      if (follower.current?.kind != TripStepKind.ride) _told.clear();
      return;
    }
    if (!_told.add((alert.cue, alert.stop.id, alert.estimated))) return;
    final vibrate = _ref.read(settingsProvider).vibration;
    if (_speaks) _alerts.say(alert);
    if (_hidden) {
      _alerts.show(alert, vibrate: vibrate);
    } else if (vibrate) {
      if (alert.cue == TripCue.prepare) {
        HapticFeedback.mediumImpact();
      } else {
        HapticFeedback.heavyImpact();
        Future.delayed(const Duration(milliseconds: 180), () {
          if (!_ended) HapticFeedback.heavyImpact();
        });
      }
    }
  }

  /// The next corner on foot, once it is close.
  void _tellCorner() {
    if (done || !_speaks) return;
    final TripInstruction(:turn, :aloud) = instruction;
    if (turn != null && aloud != null && _heard.add(turn)) _alerts.tell(aloud);
  }

  /// The bus to take and its route, at its stop, and the end of the trip.
  void _tellStep() {
    if (!_speaks) return;
    if (done || follower.current?.kind == TripStepKind.board) {
      final TripInstruction(:title, :route) = instruction;
      _alerts.tell(route == null ? title : '$title. Ruta $route');
    }
  }

  bool get _hidden => switch (WidgetsBinding.instance.lifecycleState) {
    AppLifecycleState.hidden || AppLifecycleState.paused => true,
    _ => !seen(),
  };

  /// Whether to speak: the rider asked for it, and no screen reader is already
  /// reading the card.
  bool get _speaks =>
      _ref.read(settingsProvider).voice &&
      (_hidden ||
          !WidgetsBinding
              .instance
              .platformDispatcher
              .accessibilityFeatures
              .accessibleNavigation);

  /// The trip is in front again: its card says what the notice said.
  void seenAgain() => _alerts.clear();

  /// Stops listening. The notifiers stay usable: the screen that is closing
  /// still draws them.
  void _release() {
    _ended = true;
    _sim?.cancel();
    _tick.cancel();
    _life.dispose();
    for (final s in _listening) {
      s.close();
    }
  }

  void _end() {
    _release();
    _alerts.clear();
    _qa.stop(this);
    if (_teaches) {
      for (final (:trip, :rides) in follower.finish()) {
        _learning.ridesFinished(trip, rides);
      }
    }
    _location.stopTracking(holder: this);
  }
}
