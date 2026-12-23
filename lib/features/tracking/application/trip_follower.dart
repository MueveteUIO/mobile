import 'dart:math' as math;

import 'package:latlong2/latlong.dart';

import '../../../core/geo/geo.dart';
import '../../../data/models/models.dart';
import '../../routing/application/trip_progress.dart';
import '../../routing/domain/routing.dart';
import '../domain/trip_tracker.dart';

/// What the rider has to know now, looking at the phone or not.
enum TripCue {
  /// Two stops left.
  prepare,

  /// The next stop is the one.
  getOff,

  /// This is the stop: the GPS came back (a tunnel) with the bus already at
  /// it, too late for the other two.
  here,
}

/// A [TripCue] and the stop to get off at.
typedef TripAlert = ({TripCue cue, Stop stop});

/// What each ride of a trip took.
typedef TripRides = ({Itinerary trip, List<RideObservation> rides});

/// Moves a trip forward, fix by fix or by hand, and keeps the route to where
/// the rider really is: another street on foot makes the walk again, and a
/// bus that leaves its route asks for a new plan ([lost]). Trip mode and the
/// replay of a recorded trip run this same class, so a trip that failed on
/// the bus fails again on the desk.
class TripFollower {
  TripFollower(this._itinerary, {this.walks})
    : _plan = TripPlan(_itinerary),
      _tracker = TripTracker(_itinerary);

  /// Finds the way on foot after the rider takes another street. Null while
  /// the streets are not loaded.
  WalkRouter? walks;

  Itinerary _itinerary;
  TripPlan _plan;
  TripTracker _tracker;

  /// The trip as it is now, with what changed on the way.
  Itinerary get itinerary => _itinerary;
  TripPlan get plan => _plan;

  /// Distance along its leg's path of each ride step's stop (cached).
  final Map<int, double> _alongTarget = {};

  int _step = 0;

  /// Steps completed; the length of [plan] once arrived.
  int get step => _step;

  /// Latest answer of the tracker; null until the first usable fix.
  TripUpdate? live;

  bool get done => _step >= plan.length;
  TripStep? get current => done ? null : plan.steps[_step];

  /// Whether the trip no longer gets the rider there from where they are, and
  /// [follow] should be called with a new one.
  bool get lost => _lost;
  bool _lost = false;

  /// Metres per second over the last half minute.
  double get speed => _motion.speed;
  final _Motion _motion = _Motion();

  /// Set when the last fix jumped over the whole warning.
  Stop? _here;

  /// Since when the tracker sees the rider on a later leg than the step's.
  DateTime? _aheadSince;

  /// Metres of each walk as it was planned, before making it again.
  final Map<int, double> _planned = {};

  /// The trip left when the bus went off its route: a detour ends, and then
  /// the first plan was right.
  _Left? _left;

  final List<TripRides> _rides = [];

  /// Faster than this nobody is on foot.
  static const _wheels = 3.5;

  /// Nearer than this to the stop the rider waits at it, whatever the GPS
  /// says.
  static const _atStop = 120.0;

  /// A bus this far from its route, for this long, is not coming back soon.
  static const _awayMeters = 150.0;
  static const _awayFor = Duration(seconds: 45);

  /// What to tell the rider at the current step.
  TripAlert? get alert {
    if (_here case final stop?) return (cue: TripCue.here, stop: stop);
    final step = current;
    if (step == null || step.kind != TripStepKind.ride) return null;
    final stop = itinerary.legs[step.legIndex].to;
    return switch (step.remainingInLeg) {
      2 => (cue: TripCue.prepare, stop: stop),
      1 => (cue: TripCue.getOff, stop: stop),
      _ => null,
    };
  }

  /// Takes a fix and returns the steps it completed. One fix can be past
  /// several stops (GPS lost in a tunnel, a fast Ecovía). Afterwards
  /// [itinerary] may be another one.
  List<TripStep> add(LatLng p, {double? accuracy, required DateTime at}) {
    _motion.add(p, at);
    live =
        _backOnRoute(p, accuracy, at) ??
        _tracker.add(p, accuracy: accuracy, at: at);
    _watchAhead(at);
    final from = _step;
    while (!done && _passed(p, at)) {
      _step++;
    }
    final passed = plan.steps.sublist(from, _step);
    if (passed.isNotEmpty) {
      // The first of them was announced when it became the current one.
      _here = passed
          .skip(1)
          .where((s) => s.kind == TripStepKind.ride && s.remainingInLeg == 1)
          .lastOrNull
          ?.target;
      // On another bus: the first one no longer matters.
      if (passed.any((s) => s.kind == TripStepKind.board)) _forgetLeft();
    }
    final tracker = _tracker;
    _keepUp(p, at);
    if (!identical(tracker, _tracker)) {
      live = _tracker.add(p, accuracy: accuracy, at: at);
    }
    return passed;
  }

  /// The rider says the current step is done.
  void advance() {
    if (done) return;
    _here = null;
    _step++;
  }

  /// The same route planned again: only its times changed.
  void retime(Itinerary it) {
    _itinerary = it;
    _plan = TripPlan(it);
    _step = _step.clamp(0, plan.length);
  }

  /// Goes on with another trip from its step [step].
  void follow(Itinerary it, {int step = 0}) {
    final now = current;
    if (_left == null && now?.kind == TripStepKind.ride) {
      _left = _Left(
        _itinerary,
        step: _step,
        leg: now!.legIndex,
        tracker: _tracker,
        at: _motion.last,
      );
    } else {
      _collect(_itinerary, _tracker);
    }
    _planned.clear();
    _switchTo(it, step);
  }

  /// Ends the trip and returns what each ride took, to learn from.
  List<TripRides> finish() {
    _forgetLeft();
    _collect(_itinerary, _tracker);
    final out = List.of(_rides);
    _rides.clear();
    return out;
  }

  void _collect(Itinerary trip, TripTracker tracker) {
    tracker.finish();
    final rides = tracker.takeObservations();
    if (rides.isNotEmpty) _rides.add((trip: trip, rides: rides));
  }

  void _forgetLeft() {
    if (_left case final left?) _collect(left.trip, left.tracker);
    _left = null;
  }

  void _switchTo(Itinerary it, int step, {TripTracker? tracker}) {
    _itinerary = it;
    _plan = TripPlan(it);
    _step = step.clamp(0, plan.length);
    _tracker = tracker ?? TripTracker(it, from: current?.legIndex ?? 0);
    _alongTarget.clear();
    _here = null;
    _aheadSince = null;
    _lost = false;
    live = null;
  }

  /// Takes up the trip that was left when its bus is on the route again, and
  /// moving. Null while it is not.
  TripUpdate? _backOnRoute(LatLng p, double? accuracy, DateTime at) {
    final left = _left;
    if (left == null) return null;
    // Long after, whoever passes there again is on another bus.
    if (at.difference(left.at ?? at) > const Duration(minutes: 15)) {
      _forgetLeft();
      return null;
    }
    final now = left.tracker.add(p, accuracy: accuracy, at: at);
    final back =
        left.tracker.offSince == null &&
        now?.legIndex == left.leg &&
        speed > _wheels;
    left.back = back ? left.back + 1 : 0;
    if (left.back < 3) return null;
    _left = null;
    _collect(_itinerary, _tracker);
    _switchTo(left.trip, left.step, tracker: left.tracker);
    return now;
  }

  void _watchAhead(DateTime at) {
    final now = live, step = current;
    final ahead =
        now != null &&
        step != null &&
        _tracker.offSince == null &&
        now.legIndex > step.legIndex;
    _aheadSince = ahead ? _aheadSince ?? at : null;
  }

  /// Compares the trip with where the rider goes.
  void _keepUp(LatLng p, DateTime at) {
    final step = current;
    if (step == null || _tracker.offSince == null) {
      _lost = false;
      return;
    }
    if (!_tracker.offRoute) return;
    // Looking at tomorrow's trip from the sofa.
    final early = itinerary.departAt.difference(at);
    if (early > const Duration(minutes: 10)) return;
    if (step.kind != TripStepKind.ride && speed < _wheels) {
      final waiting =
          step.kind == TripStepKind.board &&
          GeoUtils.haversine(p, step.target.position) < _atStop;
      if (!waiting) _lost = !_walkAgain(p, at);
      return;
    }
    if (at.difference(_tracker.offSince!) < _awayFor) return;
    final leg = itinerary.legs[step.legIndex];
    final away = GeoUtils.snapToPolyline(p, leg.path)?.distance;
    _lost = (away ?? double.infinity) > _awayMeters;
  }

  /// Makes the walk of the current step again from [p]. False when it is not
  /// the same walk any more: too long, or no street leads there.
  bool _walkAgain(LatLng p, DateTime at) {
    final step = current!;
    final i = step.kind == TripStepKind.walk
        ? step.legIndex
        : step.legIndex - 1;
    final routes = walks;
    if (routes == null || i < 0) return false;
    final old = itinerary.legs[i];
    if (old.type != LegType.walk) return false;
    final planned = _planned[i] ??= old.distanceMeters;
    final last = i == itinerary.legs.length - 1;
    final most = math.max(last ? 1000.0 : 600.0, planned * 1.5);
    if (GeoUtils.haversine(p, old.to.position) > most) return false;
    final from = routes.from(p, reach: most);
    final walk = from.walk(old.to.position);
    if (walk == null) return false;
    // Observations of the rides so far stay with the trip they were part of.
    _collect(_itinerary, _tracker);
    final trip = itinerary.withWalk(
      i,
      old.copyWith(
        from: Stop(id: 'origin', name: old.from.name, position: p),
        path: from.path(old.to.position),
        duration: walk.duration,
        startTime: at,
        distanceMeters: walk.meters,
        climbMeters: walk.climb,
      ),
    );
    _switchTo(trip, plan.steps.indexWhere((s) => s.legIndex == i));
    // Longer than it was at the start: the rider goes somewhere else, maybe
    // to another stop.
    return walk.meters <= planned + 150;
  }

  /// Whether the walk ended near the destination without reaching its pin: in
  /// a shopping centre or on a campus the pin can be far from the door.
  bool _settled(TripStep step, LatLng p, DateTime at) {
    if (step.kind != TripStepKind.walk ||
        GeoUtils.haversine(p, step.target.position) > 250 ||
        _motion.restedFor(at) < const Duration(minutes: 3)) {
      return false;
    }
    // Still at the stop: waiting for the rain to pass, not there yet.
    final before = step.legIndex - 1;
    return before < 0 ||
        GeoUtils.haversine(p, itinerary.legs[before].to.position) > 60;
  }

  /// Whether the rider at [p] has already reached the current step.
  bool _passed(LatLng p, DateTime at) {
    final step = plan.steps[_step];
    // Nobody walks to the end of a ride they are still on: the tracker saw
    // the rider get off, though no fix proved each stop.
    if (_aheadSince case final since?
        when live!.legIndex > step.legIndex &&
            at.difference(since) >= const Duration(seconds: 10)) {
      return true;
    }
    if (step.kind == TripStepKind.board) {
      return live?.legIndex == step.legIndex && live!.aboard;
    }
    final straight = GeoUtils.haversine(p, step.target.position);
    if (straight < 60) return true;
    if (_step == plan.length - 1 && _settled(step, p, at)) return true;
    // The transit leg that can prove it: the one being ridden or, while
    // walking to a stop, the one about to be boarded (the rider got on
    // without a fix near the stop, or forgot to tap).
    final leg = switch (step.kind) {
      TripStepKind.ride => step.legIndex,
      _ =>
        _step + 1 < plan.steps.length &&
                plan.steps[_step + 1].kind == TripStepKind.board
            ? plan.steps[_step + 1].legIndex
            : null,
    };
    if (leg == null) return false;
    // The tracker knows which pass of a looping route this is.
    final now = live;
    if (now == null || !now.onRoute || now.legIndex != leg) return false;
    final path = itinerary.legs[leg].path;
    final target = _alongTarget[_step] ??=
        GeoUtils.snapToPolyline(step.target.position, path)?.along ?? 0;
    // On the bus a stop counts once the rider is beyond it along the
    // route, even if no fix landed within 60 m of it.
    return step.kind == TripStepKind.ride
        ? now.alongLeg >= target - 20
        : now.alongLeg >= target + 100;
  }
}

/// A trip that was left on the way, still followed in case it was right.
class _Left {
  _Left(
    this.trip, {
    required this.step,
    required this.leg,
    required this.tracker,
    required this.at,
  });

  final Itinerary trip;
  final int step;

  /// The ride that was going on.
  final int leg;
  final TripTracker tracker;
  final DateTime? at;

  /// Fixes in a row on its route.
  int back = 0;
}

/// How the rider moves, whatever the trip says.
class _Motion {
  final List<({LatLng p, DateTime at})> _trail = [];
  ({LatLng p, DateTime at})? _rest;

  DateTime? get last => _trail.lastOrNull?.at;

  void add(LatLng p, DateTime at) {
    _trail
      ..add((p: p, at: at))
      ..removeWhere((f) => at.difference(f.at) > const Duration(seconds: 30));
    final rest = _rest;
    if (rest == null || GeoUtils.haversine(rest.p, p) > 40) {
      _rest = (p: p, at: at);
    }
  }

  /// Straight from the oldest fix to the newest, so noise around one place
  /// does not add up. Zero until there are ten seconds to tell.
  double get speed {
    if (_trail.length < 2) return 0;
    final a = _trail.first, b = _trail.last;
    final seconds = b.at.difference(a.at).inMilliseconds / 1000;
    return seconds < 10 ? 0 : GeoUtils.haversine(a.p, b.p) / seconds;
  }

  /// How long the rider has stayed in the same place.
  Duration restedFor(DateTime at) =>
      _rest == null ? Duration.zero : at.difference(_rest!.at);
}
