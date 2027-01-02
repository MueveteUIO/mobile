import 'dart:math' as math;

import 'package:latlong2/latlong.dart';

import '../../../core/geo/geo.dart';
import '../../../data/models/models.dart';
import '../../routing/application/trip_progress.dart';
import '../../routing/domain/routing.dart';
import '../domain/motion.dart';
import '../domain/ride_finder.dart';
import '../domain/trip_tracker.dart';

/// What the rider has to know now, looking at the phone or not.
enum TripCue {
  /// Two stops left, or a few minutes where stops cannot be counted.
  prepare,

  /// The next stop is the one, and it is near.
  getOff,

  /// This is the stop: the GPS came back (a tunnel) with the bus already at
  /// it, too late for the other two.
  here,

  /// The stop went by with the rider still on the bus.
  missed,

  /// This is the bus, going the other way.
  backwards,

  /// This looks like another bus.
  otherBus,
}

/// A [TripCue] and the stop to get off at; [estimated] when it comes from the
/// timetable and not from a fix. [left] is the time to it, where the stops on
/// the way cannot be counted (see [Leg.countsStops]).
typedef TripAlert = ({TripCue cue, Stop stop, bool estimated, Duration? left});

/// What each ride of a trip took.
typedef TripRides = ({Itinerary trip, List<RideObservation> rides});

/// Moves a trip forward, fix by fix or by hand, and keeps the route to where
/// the rider really is: another street on foot makes the walk again, a bus
/// that goes round a closed street is still the same bus, and one that leaves
/// for good asks for a new plan ([lost]). Trip mode and the
/// replay of a recorded trip run this same class, so a trip that failed on
/// the bus fails again on the desk.
class TripFollower {
  TripFollower(this._itinerary, {this.walks})
    : _plan = TripPlan(_itinerary),
      _tracker = TripTracker(_itinerary) {
    // Already at the stop: there is no walk to speak of.
    final first = _itinerary.legs.firstOrNull;
    if (plan.length > 1 &&
        first?.type == LegType.walk &&
        first!.distanceMeters < _atOnce) {
      _sure = _step = 1;
    }
  }

  /// Finds the way on foot after the rider takes another street. Null while
  /// the streets are not loaded.
  WalkRouter? walks;

  /// Finds which bus this is when it does not go where the trip does. Null
  /// while the network is not loaded.
  RideFinder? buses;

  Itinerary _itinerary;
  TripPlan _plan;
  TripTracker _tracker;

  /// The trip as it is now, with what changed on the way.
  Itinerary get itinerary => _itinerary;
  TripPlan get plan => _plan;

  /// What [_alongOf] found, by step.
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
  bool get lost => _lost || _wrong != null;
  bool _lost = false;

  /// Why the bus the rider is on is not the one of the trip, until [follow]
  /// brings another trip.
  TripCue? _wrong;

  /// Why the rider has to get off the bus that [itinerary] begins on.
  TripCue? _why;

  /// The reason to leave this bus for another one, while the rider is on it.
  TripCue? get wrongBus => _wrong ?? (current?.legIndex == 0 ? _why : null);

  /// The way of the vehicle the rider is on.
  final RideTrail _trail = RideTrail();

  /// Metres of [_trail] where the bus left the route.
  double _leftRouteAt = 0;

  /// Metres per second over the last half minute.
  double get speed => _motion.speed;

  /// Whether the rider goes on a vehicle, see [Motion].
  bool get onWheels => _motion.onWheels;
  final Motion _motion = Motion();

  /// Set when the last fix jumped over the whole warning.
  Stop? _here;

  /// The stop to get off at that the bus left behind with the rider on it.
  Stop? get missed => _missed;
  Stop? _missed;

  /// Whether the rider has walked since the last ride: whatever carries them
  /// now is not that bus.
  bool _gotOff = false;

  /// What is left to the stop to get off at, as of the last fix or tick. Null
  /// off the ride.
  Duration? _toStop;

  /// The cue that the ride has come to.
  TripCue? _due;

  /// When the rider went by the last stop, to know about where they are
  /// without a fix.
  ({int leg, int step, DateTime at})? _since;

  /// Whether the stop to get off at is the next one, and near.
  bool get getOffNext => _due == TripCue.getOff;

  /// Whether where the bus goes is what the plan says and not the GPS.
  bool get stopEstimated => stepEstimated || (getOffNext && !_nextIsIt);

  bool get _nextIsIt => current?.remainingInLeg == 1;

  /// Time to the stop to get off at.
  Duration? get toStop => _toStop;

  /// Whether the bus goes by another street than its route.
  bool get detour =>
      (live?.beside ?? false) &&
      _motion.onWheels &&
      current?.kind == TripStepKind.ride &&
      live!.legIndex == current!.legIndex;

  /// Whether the place in the trip comes from the timetable: on the Metro,
  /// without GPS.
  bool get estimated =>
      (live?.estimated ?? false) && live!.legIndex == current?.legIndex;

  /// Whether the timetable, and nobody else, says that the train left the
  /// last station behind.
  bool get stepEstimated => _step > _sure;

  /// The last that was certain of a ride under the ground: a fix, or the
  /// rider saying which station this is.
  ({int leg, double along, DateTime at})? _anchor;

  /// Steps completed that did not come from the timetable.
  int _sure = 0;

  /// Since when the tracker sees the rider on a later leg than the step's.
  DateTime? _aheadSince;

  /// Since when the end of the ride is the nearest of it, from another
  /// street.
  DateTime? _beyondSince;

  /// Since when the rider is on something that goes nowhere near the trip.
  DateTime? _farSince;

  /// Metres of each walk as it was planned, before making it again.
  final Map<int, double> _planned = {};

  /// The trip left when the bus went off its route: a detour ends, and then
  /// the first plan was right.
  _Left? _left;

  final List<TripRides> _rides = [];

  /// This far from the stop, and still on the bus, it was left behind.
  static const _missedMeters = 250.0;

  /// Faster than this nobody is on foot.
  static const _wheels = 3.5;

  /// A first walk shorter than this is over before it starts.
  static const _atOnce = 25.0;

  /// Nearer than this to the stop the rider waits at it, whatever the GPS
  /// says.
  static const _atStop = 120.0;

  /// A fix vaguer than this says neither which street nor which station. On
  /// a real bus they are a few metres off; under the ground, a kilometre.
  static const _vague = 100.0;

  /// Without a fix for this long under the ground, the timetable takes over.
  static const _silence = Duration(seconds: 20);

  /// Near enough to the stop to stand up and ask for it. The last stretch to
  /// the valleys can take twenty minutes: "the next stop" says little there.
  static const _doorMeters = 600.0, _doorTime = Duration(minutes: 2);

  /// Near enough to get ready, where the stops cannot be counted.
  static const _readyMeters = 1500.0, _readyTime = Duration(minutes: 5);

  /// Waiting at the stop of the next bus for this long, the rider got off the
  /// last one: the walk between them was too short to notice.
  static const _changed = Duration(minutes: 2);

  /// Before the ride a vehicle can be a lift to the stop, or to another one of
  /// the same bus.
  static const _farMeters = 600.0;

  /// Someone on foot this far from the route of their bus, for this long, got
  /// off it.
  static const _awayMeters = 150.0;

  /// Before this, a trip that leaves later is only being looked at.
  static const soon = Duration(minutes: 10);
  static const _awayFor = Duration(seconds: 45);

  /// Farther than this from where a bus stops, nobody was waiting for it.
  static const _boarding = 300.0;

  /// Metres of the way of a vehicle that tell which bus it is: a dozen lines
  /// share the first street. The rider's own one the other way round is known
  /// sooner.
  static const _ownKnown = 250.0, _otherKnown = 500.0;

  /// A bus that leaves its route this far behind, for this long, by the route
  /// of another line, is of that line.
  static const _divergedMeters = 300.0, _divergedFor = 400.0;

  /// What to tell the rider at the current step.
  TripAlert? get alert {
    if (_here case final stop?) {
      return (cue: TripCue.here, stop: stop, estimated: false, left: null);
    }
    if (_missed case final stop?) {
      return (cue: TripCue.missed, stop: stop, estimated: false, left: null);
    }
    final step = current;
    if (step == null || step.kind != TripStepKind.ride) return null;
    // Said once, with the stop to get off at: the plan begins here.
    if (_why case final why? when _step == 0) {
      return (
        cue: why,
        stop: itinerary.legs.first.to,
        estimated: false,
        left: null,
      );
    }
    final cue = _due;
    if (cue == null) return null;
    final leg = itinerary.legs[step.legIndex];
    return (
      cue: cue,
      stop: leg.to,
      estimated: stopEstimated,
      left:
          leg.countsStops &&
              step.remainingInLeg == (cue == TripCue.getOff ? 1 : 2)
          ? null
          : _toStop,
    );
  }

  /// Sees how near the stop to get off at is.
  void _watchStop(DateTime at) {
    final step = current;
    if (step?.kind != TripStepKind.ride) {
      _toStop = _due = null;
      _since = null;
      return;
    }
    if (_since case final before? when before.leg != step!.legIndex) {
      _due = null;
    }
    if (_since?.step != _step) {
      _since = (leg: step!.legIndex, step: _step, at: at);
    }
    final (:meters, :time) = _stretch(step!, at);
    _toStop = time;
    final leg = itinerary.legs[step.legIndex];
    final mode = leg.line?.mode, rapid = mode?.isRapid ?? false;
    final door = meters <= _doorMeters || time <= _doorTime;
    final ready = meters <= _readyMeters || time <= _readyTime;
    // A bus without GPS passes no stop: only the time tells.
    final last = _motion.last;
    final blind =
        !(mode?.underground ?? false) &&
        (last == null || at.difference(last) > _silence);
    _due = switch (step.remainingInLeg) {
      // Told once: a jam does not take it back.
      1 when rapid || door || getOffNext => TripCue.getOff,
      _ when blind && time <= _doorTime => TripCue.getOff,
      2 when rapid => TripCue.prepare,
      final n when ready && (n <= 2 || blind || !leg.countsStops) =>
        TripCue.prepare,
      _ when getOffNext => TripCue.prepare,
      _ => _due,
    };
  }

  /// What is left of the ride of [step] at [at]: by the last fix or, without
  /// one, by the plan since the last stop.
  ({double meters, Duration time}) _stretch(TripStep step, DateTime at) {
    Duration rest(Duration all, DateTime since) {
      final left = all - at.difference(since);
      return left.isNegative ? Duration.zero : left;
    }

    final now = live, last = _motion.last;
    if (now != null && now.legIndex == step.legIndex) {
      return (
        meters: now.metersLeftInLeg,
        time: now.estimated || last == null
            ? now.timeLeftInLeg
            : rest(now.timeLeftInLeg, last),
      );
    }
    final leg = itinerary.legs[step.legIndex];
    final before = _step > 0 && plan.steps[_step - 1].legIndex == step.legIndex
        ? _alongOf(_step - 1)
        : 0.0;
    final meters = math.max(0.0, leg.distanceMeters - before);
    return (
      meters: meters,
      time: rest(
        leg.distanceMeters <= 0
            ? Duration.zero
            : leg.inMotion * (meters / leg.distanceMeters),
        _since!.at,
      ),
    );
  }

  /// Whether a fix this vague is no help to follow a trip.
  static bool tooVague(double? accuracy) => (accuracy ?? 0) > _vague;

  /// Takes a fix and returns the steps it completed. One fix can be past
  /// several stops (GPS lost in a tunnel, a fast Ecovía). Afterwards
  /// [itinerary] may be another one.
  List<TripStep> add(LatLng p, {double? accuracy, required DateTime at}) {
    if (tooVague(accuracy)) return const [];
    _motion.add(p, at);
    final seen =
        _backOnRoute(p, accuracy, at) ??
        _tracker.add(p, accuracy: accuracy, at: at);
    // One fix away from the trip is worth less than the timetable: the
    // tracker still has the rider where the GPS was lost.
    if (!estimated || _tracker.offSince == null || _tracker.offRoute) {
      live = seen;
    }
    _undoEstimate();
    _watchAhead(at);
    final from = _step, told = getOffNext;
    if (_thereAnyway(p, at)) _step = plan.length;
    while (!done && _passed(p, at)) {
      _step++;
    }
    final passed = plan.steps.sublist(from, _step);
    if (passed.isNotEmpty) {
      final stop = passed
          .skip(told ? 1 : 0)
          .where((s) => s.kind == TripStepKind.ride && s.remainingInLeg == 1)
          .lastOrNull
          ?.target;
      // Whoever got off before and walks on by the route is not there.
      _here =
          done ||
              stop == null ||
              GeoUtils.haversine(p, stop.position) > _missedMeters
          ? null
          : stop;
      // On another bus: the first one no longer matters.
      if (passed.any((s) => s.kind == TripStepKind.board)) _forgetLeft();
    }
    _watchMissed(p, at);
    final tracker = _tracker;
    _keepUp(p, at);
    _watchBus(p, accuracy);
    if (!identical(tracker, _tracker)) {
      live = _tracker.add(p, accuracy: accuracy, at: at);
    }
    if (_tracker.offSince == null) {
      _sure = _step;
      final now = live, step = current;
      if (now != null &&
          step?.kind == TripStepKind.ride &&
          now.legIndex == step!.legIndex) {
        _anchor = (leg: now.legIndex, along: now.alongLeg, at: at);
      }
    }
    _watchStop(at);
    return passed;
  }

  /// The rider says at [at] that the current step is done.
  void advance({required DateTime at}) {
    final step = current;
    if (step == null) return;
    _here = null;
    _anchor = (
      leg: step.legIndex,
      along: step.kind == TripStepKind.ride ? _alongOf(_step) : 0,
      at: at,
    );
    _sure = ++_step;
    tick(at);
  }

  /// Time goes by without a fix. Under the ground the timetable says where
  /// the train is, from the last that was certain; returns the stations it
  /// leaves behind, as [add] does. Getting off is for a fix or the rider to
  /// say.
  List<TripStep> tick(DateTime at) {
    final passed = _byTimetable(at);
    _watchStop(at);
    return passed;
  }

  List<TripStep> _byTimetable(DateTime at) {
    final step = current, anchor = _anchor;
    if (step == null ||
        step.kind != TripStepKind.ride ||
        anchor?.leg != step.legIndex ||
        !_underground(step.legIndex)) {
      return const [];
    }
    final last = _motion.last;
    if (last != null && at.difference(last) < _silence) return const [];
    final now = live = _tracker.byTimetable(
      step.legIndex,
      from: anchor!.along,
      since: anchor.at,
      at: at,
    );
    final from = _step;
    while (current!.remainingInLeg > 1 && now.alongLeg > _alongOf(_step) - 1) {
      _step++;
    }
    if (_step > from) _here = null;
    return plan.steps.sublist(from, _step);
  }

  /// The GPS is back and the train was not that far yet.
  void _undoEstimate() {
    final now = live;
    if (now == null || now.estimated || _tracker.offSince != null) return;
    while (_step > _sure &&
        now.legIndex == plan.steps[_step - 1].legIndex &&
        now.alongLeg < _alongOf(_step - 1) - 60) {
      _step--;
    }
  }

  bool _underground(int leg) =>
      itinerary.legs[leg].line?.mode.underground ?? false;

  /// Metres along the ride [leg] of the stop of the step [i]: one of its own
  /// or, on the way there on foot, the one to board at.
  double _alongOf(int i, {int? leg}) => _alongTarget[i] ??= () {
    final step = plan.steps[i];
    final path = itinerary.legs[leg ?? step.legIndex].path;
    return GeoUtils.snapToPolyline(step.target.position, path)?.along ?? 0;
  }();

  /// Goes on with another trip, made for where the rider is.
  void follow(Itinerary it) {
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
    final why = _wrong ?? (_missed == null ? TripCue.otherBus : null);
    _switchTo(it, 0);
    if (it.startsAboard) _why = why;
    _watchStop(_motion.last ?? it.departAt);
  }

  /// The bus the rider at [p] is on, whichever trip it was for: a new plan
  /// begins on it. Null on foot, and on a vehicle that is not one of ours.
  Aboard? aboardAt(LatLng p) {
    final buses = this.buses;
    if (buses == null || !_motion.onWheels) return null;
    final found = buses.match([..._trail.places, p]);
    final ride = _rideOf(_step);
    // Of all that go by here, theirs is the one they took.
    final own = found.where((bus) => _isOwn(bus, ride)).firstOrNull;
    return Aboard.any(
      [?own, ...found.where((bus) => bus != own)],
      buses.graph.stops,
      sameCorner: buses.graph.config.sameCornerMeters,
    );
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
    // Of the bus they were already on, not even the line is certain.
    if (trip.startsAboard) rides.removeWhere((r) => r.legIndex == 0);
    if (rides.isNotEmpty) _rides.add((trip: trip, rides: rides));
  }

  void _forgetLeft() {
    if (_left case final left?) _collect(left.trip, left.tracker);
    _left = null;
  }

  void _switchTo(Itinerary it, int step, {TripTracker? tracker}) {
    _itinerary = it;
    _plan = TripPlan(it);
    _sure = _step = step.clamp(0, plan.length);
    _anchor = null;
    _tracker = tracker ?? TripTracker(it, from: current?.legIndex ?? 0);
    _alongTarget.clear();
    _here = null;
    _aheadSince = _beyondSince = _farSince = null;
    _lost = false;
    _wrong = _why = null;
    _toStop = _due = null;
    _since = null;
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
        _motion.onWheels &&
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
        now.joined &&
        now.legIndex > step.legIndex;
    _aheadSince = ahead ? _aheadSince ?? at : null;
    final beyond = detour && now!.metersLeftInLeg < 1;
    _beyondSince = beyond ? _beyondSince ?? at : null;
  }

  /// Notices the rider going on past the stop where they had to get off.
  void _watchMissed(LatLng p, DateTime at) {
    final step = current;
    if (step?.kind == TripStepKind.board &&
        _motion.onWheels &&
        GeoUtils.haversine(p, step!.target.position) < _atStop &&
        _motion.restedFor(at) >= _changed) {
      _motion.alight();
    }
    _gotOff = step?.kind != TripStepKind.ride && (_gotOff || !_motion.onWheels);
    if (_gotOff ||
        !_tracker.offRoute ||
        step == null ||
        step.kind == TripStepKind.ride) {
      _missed = null;
      return;
    }
    final ridden = plan.steps
        .take(_step)
        .where((s) => s.kind == TripStepKind.ride)
        .lastOrNull;
    // Buses stop a little after the stop, too.
    if (ridden != null &&
        speed > _wheels &&
        GeoUtils.haversine(p, ridden.target.position) > _missedMeters) {
      _missed = ridden.target;
    }
  }

  /// Notices the rider on a bus that does not go where the trip does, by the
  /// line whose route it follows. Without one it is a detour, or no bus.
  void _watchBus(LatLng p, double? accuracy) {
    if (!_motion.onWheels) {
      _trail.clear();
      _leftRouteAt = 0;
      _wrong = null;
      return;
    }
    final grew = _trail.add(p, accuracy: accuracy);
    final step = current, buses = this.buses;
    final riding = step?.kind == TripStepKind.ride;
    if (riding && _tracker.offSince == null) {
      _leftRouteAt = _trail.meters;
      _wrong = null;
      return;
    }
    final ride = step == null ? null : _rideOf(_step);
    if (!grew || buses == null || ride == null || _missed != null) return;
    if (riding
        ? _trail.meters - _leftRouteAt < _divergedFor ||
              _awayFrom(step!, p) < _divergedMeters
        // Getting on somewhere else is a lift to the stop, or another trip.
        : !_gotOff ||
              _trail.meters < _ownKnown ||
              GeoUtils.haversine(_trail.start!, ride.from.position) >
                  _boarding) {
      return;
    }
    final found = buses.match(_trail.places);
    if (found.isEmpty) return;
    if (found.any(_serves)) {
      _wrong = null;
    } else if (found.any((bus) => _isOwn(bus, ride))) {
      _wrong = TripCue.backwards;
    } else if (riding || _trail.meters >= _otherKnown) {
      _wrong = TripCue.otherBus;
    }
  }

  /// The ride of the step [i], or the one it leads to.
  Leg? _rideOf(int i) => done
      ? null
      : itinerary.legs
            .skip(plan.steps[i].legIndex)
            .where((leg) => leg.type == LegType.ride)
            .firstOrNull;

  bool _isOwn(RideMatch bus, Leg? ride) =>
      ride != null &&
      [
        ride.line!,
        ...ride.alternatives,
      ].any((l) => l.id == bus.pattern.line.id);

  /// Whether [bus] has yet to stop by a place of the rest of the trip, without
  /// going round half the city.
  bool _serves(RideMatch bus) {
    final left = itinerary.legs
        .skip(plan.steps[_step].legIndex)
        .fold(0.0, (sum, leg) => sum + leg.distanceMeters);
    final stops = buses!.graph.stops, p = bus.pattern;
    final goals = plan.steps.skip(_step).map((s) => s.target.position).toList();
    for (var i = 0; i < p.stops.length; i++) {
      final ahead = p.stopCum[i] - bus.along;
      if (ahead < 0 || ahead > 1000 + 1.5 * left) continue;
      final at = stops[p.stops[i]].position;
      if (goals.any((g) => GeoUtils.haversine(g, at) < _awayMeters)) {
        return true;
      }
    }
    return false;
  }

  /// Compares the trip with where the rider goes.
  void _keepUp(LatLng p, DateTime at) {
    final step = current;
    if (step == null || _tracker.offSince == null) {
      _lost = false;
      _farSince = null;
      return;
    }
    if (!_tracker.offRoute) return;
    // Looking at tomorrow's trip from the sofa.
    final early = itinerary.departAt.difference(at);
    if (early > soon) return;
    // On a bus that goes round a closed street or stands in a jam: it is the
    // same bus until it goes somewhere else.
    if (_motion.onWheels) {
      final far =
          _awayFrom(step, p) >
          (step.kind == TripStepKind.ride
              ? TripTracker.besideMeters
              : _farMeters);
      _farSince = far ? _farSince ?? at : null;
      _lost = far && at.difference(_farSince!) >= _awayFor;
      return;
    }
    _farSince = null;
    if (step.kind != TripStepKind.ride) {
      final waiting =
          step.kind == TripStepKind.board &&
          GeoUtils.haversine(p, step.target.position) < _atStop;
      if (!waiting) _lost = !_walkAgain(p, at);
      return;
    }
    if (at.difference(_tracker.offSince!) < _awayFor) return;
    _lost = _awayFrom(step, p) > _awayMeters;
  }

  /// Metres from [p] to the leg of [step] or, before a ride, to the ride: some
  /// get on the bus at another stop.
  double _awayFrom(TripStep step, LatLng p) {
    var least = double.infinity;
    for (final leg in itinerary.legs.skip(step.legIndex)) {
      final away = GeoUtils.snapToPolyline(p, leg.path)?.distance;
      if (away != null) least = math.min(least, away);
      if (leg.type == LegType.ride) break;
    }
    return least;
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
    final pieces = from.pieces(old.to.position);
    // Observations of the rides so far stay with the trip they were part of.
    _collect(_itinerary, _tracker);
    final trip = itinerary.withWalk(
      i,
      old.copyWith(
        from: Stop(id: 'origin', name: old.from.name, position: p),
        path: lineOf(pieces),
        duration: walk.duration,
        startTime: at,
        distanceMeters: walk.meters,
        climbMeters: climbOf(pieces),
        steps: walkSteps(pieces),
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
    if (GeoUtils.haversine(p, step.target.position) > 250 ||
        _motion.restedFor(at) < const Duration(minutes: 3)) {
      return false;
    }
    // Still at the stop: waiting for the rain to pass, not there yet.
    final before = step.legIndex - 1;
    return before < 0 ||
        GeoUtils.haversine(p, itinerary.legs[before].to.position) > 60;
  }

  /// Whether the trip is over though the plan still has the rider on the last
  /// bus: it went by another street, or they got off before.
  bool _thereAnyway(LatLng p, DateTime at) {
    final step = current;
    if (step == null ||
        step.kind != TripStepKind.ride ||
        plan.steps.last.kind != TripStepKind.walk ||
        plan.steps.skip(_step).any((s) => s.kind == TripStepKind.board)) {
      return false;
    }
    final away = GeoUtils.haversine(p, plan.steps.last.target.position);
    final rested = _motion.restedFor(at);
    if (!_motion.onWheels) {
      return away < 60 || away < 250 && rested > const Duration(minutes: 3);
    }
    // The bus itself can stand by the door, on its way to the stop.
    final riding = _tracker.offSince == null && live?.legIndex == step.legIndex;
    return !riding && away < 60 && rested > const Duration(minutes: 1);
  }

  /// Whether the rider at [p] has already reached the current step.
  bool _passed(LatLng p, DateTime at) {
    final step = plan.steps[_step];
    const settled = Duration(seconds: 10);
    // Nobody walks to the end of a ride they are still on: the tracker saw
    // the rider get off, though no fix proved each stop.
    if (_aheadSince case final since?
        when live!.legIndex > step.legIndex &&
            at.difference(since) >= settled) {
      return true;
    }
    if (step.kind == TripStepKind.board) {
      return live?.legIndex == step.legIndex && live!.aboard;
    }
    final near = GeoUtils.haversine(p, step.target.position) < 60;
    if (_step == plan.length - 1 && step.kind == TripStepKind.walk) {
      // Passing by the door on the bus is not arriving.
      return near && !(_motion.onWheels && speed > _wheels) ||
          _settled(step, p, at);
    }
    if (near) return true;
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
    if (now == null || now.estimated || now.legIndex != leg) return false;
    final target = _alongOf(_step, leg: leg);
    if (!now.onRoute) {
      // By another street, with the stop behind.
      if (!detour) return false;
      if (step.remainingInLeg > 1) return now.alongLeg >= target + 50;
      return _beyondSince != null && at.difference(_beyondSince!) >= settled;
    }
    // On the bus a stop counts once the rider is beyond it along the
    // route, even if no fix landed within 60 m of it.
    return step.kind == TripStepKind.ride
        ? now.alongLeg >= target - 20
        : now.joined && now.alongLeg >= target + 100;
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
