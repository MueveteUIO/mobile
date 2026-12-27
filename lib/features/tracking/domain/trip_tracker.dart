import 'dart:math' as math;

import 'package:latlong2/latlong.dart';

import '../../../core/geo/geo.dart';
import '../../routing/domain/itinerary.dart';
import 'pace_estimator.dart';
import 'route_matcher.dart';

/// Live state of a trip.
class TripUpdate {
  const TripUpdate({
    required this.legIndex,
    required this.alongLeg,
    required this.stopsLeft,
    required this.point,
    required this.onRoute,
    required this.arrival,
    required this.metersLeftInLeg,
    required this.timeLeftInLeg,
    required this.aboard,
    this.joined = true,
    this.beside = false,
    this.estimated = false,
  });

  final int legIndex;

  /// Metres from the start of the leg.
  final double alongLeg;

  /// Stops until getting off (ride legs), including the last one.
  final int stopsLeft;

  /// Where to draw the rider: on the street the vehicle follows or, on foot,
  /// where the phone says. People cross squares and change pavements.
  final LatLng point;
  final bool onRoute;

  /// Expected arrival at the destination.
  final DateTime arrival;
  final double metersLeftInLeg;

  /// The wait that is left included.
  final Duration timeLeftInLeg;

  /// On the vehicle of this leg. Standing at the stop is not.
  final bool aboard;

  /// Whether the rider came here by the trip: from an earlier leg, or moving
  /// on along this one. Someone who sets off from the destination, or whose
  /// bus crosses the route, is near the trip without doing it.
  final bool joined;

  /// Going along the ride by another street: [alongLeg] is the nearest point
  /// of the route.
  final bool beside;

  /// From the timetable, not from a fix.
  final bool estimated;
}

/// What one ride took, to learn from (see `TravelTimeModel`).
class RideObservation {
  const RideObservation({
    required this.legIndex,
    required this.startedAt,
    required this.planned,
    required this.observed,
    this.waited,
  });

  final int legIndex;
  final DateTime startedAt;

  /// Planned time for the stretch actually observed.
  final Duration planned;
  final Duration observed;

  /// Time at the stop before the vehicle left. Null when the rider was not
  /// followed from before the stop, so the wait was not seen whole.
  final Duration? waited;
}

/// Turns GPS fixes into "where am I on this trip and when do I arrive".
/// Pure Dart: no Flutter, no clock, so a recorded trace replays exactly.
class TripTracker {
  /// Follows [itinerary] from the leg [from] on.
  TripTracker(this.itinerary, {int from = 0})
    : _matcher = RouteMatcher(itinerary.legs, from: from) {
    for (final leg in itinerary.legs) {
      final path = _pathOf(leg);
      _length.add(GeoUtils.polylineLength(path));
      _stopsAt.add([
        for (final s in [...leg.intermediate, leg.to])
          GeoUtils.snapToPolyline(s.position, path)?.along ?? 0,
      ]);
    }
  }

  final Itinerary itinerary;
  final RouteMatcher _matcher;
  final List<double> _length = [];
  final List<List<double>> _stopsAt = [];
  final List<RideObservation> _rides = [];

  PaceEstimator? _pace;
  int _leg = -1;

  /// The earliest leg the rider was seen on.
  int _firstLeg = 1 << 30;
  double _along = 0;
  double _legFrom = 0;
  DateTime? _legAt;

  /// When and where the vehicle of this leg set off.
  DateTime? _legSince;
  double _setOffAt = 0;
  DateTime? _atStopSince;
  DateTime? _lastAt;

  /// Where the rider last was seen moving on, and when.
  double _stillAt = 0;
  DateTime? _stillSince;
  int _offRouteFixes = 0;
  DateTime? _offSince;

  /// Whether the last fixes were all away from the trip, also before the
  /// rider was ever seen on it.
  bool get offRoute => _offRouteFixes >= offRouteAfter;

  /// Time of the first of those fixes; null on the route.
  DateTime? get offSince => _offSince;

  /// Finished rides, each reported once.
  List<RideObservation> takeObservations() {
    final out = List.of(_rides);
    _rides.clear();
    return out;
  }

  /// Consecutive off-route fixes before saying so: one bad fix in the
  /// Centro Histórico must not trigger a new plan.
  static const offRouteAfter = 6;

  /// Someone on foot who stays within [_pauseMeters] this long has stopped.
  /// A red light is shorter, and the slowest walker gets farther.
  static const _pauseAfter = Duration(minutes: 1);
  static const _pauseMeters = 25.0;

  /// A bus that goes round a closed street is not farther than this from its
  /// route. Beyond, it is another bus.
  static const besideMeters = 400.0;

  /// Metres forward along a leg that are no accident.
  static const _joinedMeters = 100.0;

  TripUpdate? add(LatLng fix, {double? accuracy, required DateTime at}) {
    final m = _matcher.add(fix, accuracy: accuracy, at: at);
    final on = m != null && m.onRoute;
    _offRouteFixes = on ? 0 : _offRouteFixes + 1;
    _offSince = on ? null : _offSince ?? at;
    if (on) _progress(m, at);
    // Not on the route yet: nothing to say until the trip starts.
    if (_leg < 0) return null;
    final leg = itinerary.legs[_leg];
    final beside = offRoute && leg.type == LegType.ride ? _beside(fix) : null;
    final along = beside ?? _along;
    final left = (_length[_leg] - along).clamp(0.0, double.infinity);
    final inLeg = _waitLeft(leg, at) + _pace!.timeFor(left);
    return TripUpdate(
      legIndex: _leg,
      alongLeg: along,
      stopsLeft: leg.type == LegType.ride
          ? _stopsAt[_leg].where((s) => s > along + 15).length
          : 0,
      point: on && leg.type == LegType.ride ? m.point : fix,
      onRoute: !offRoute,
      arrival: _arrivalAfter(_leg, at.add(inLeg)),
      // Without streets the path is a straight line and the distance is not.
      metersLeftInLeg: leg.type == LegType.walk && _length[_leg] > 0
          ? left * leg.distanceMeters / _length[_leg]
          : left,
      timeLeftInLeg: inLeg,
      aboard: _aboard(leg, at),
      joined: _joined,
      beside: beside != null,
    );
  }

  /// Metres along the ride of its nearest point to [fix], ahead of where the
  /// rider left it. No farther ahead than they can have gone since: a route
  /// that turns back passes twice near the same place.
  double? _beside(LatLng fix) {
    final path = _pathOf(itinerary.legs[_leg]);
    final left = GeoUtils.polylinePrefix(
      path,
      _length[_leg] > 0 ? _along / _length[_leg] : 0,
    ).last;
    final near = GeoUtils.snapToPolyline(
      fix,
      path,
      from: _along,
      to: _along + 200 + 1.5 * GeoUtils.haversine(left, fix),
    );
    return near != null && near.distance <= besideMeters ? near.along : null;
  }

  /// Where the timetable has a train at [at] that was [from] metres into the
  /// ride [index] at [since], and never past its last station. Fixes and what
  /// they taught stay as they were.
  TripUpdate byTimetable(
    int index, {
    required double from,
    required DateTime since,
    required DateTime at,
  }) {
    final leg = itinerary.legs[index];
    final length = _length[index];
    final ride = leg.inMotion.inMilliseconds;
    final share = ride > 0 ? at.difference(since).inMilliseconds / ride : 1.0;
    final along = math.min(length, from + length * math.max(0, share));
    final done = length > 0 ? along / length : 1.0;
    final left = leg.inMotion * (1 - done);
    return TripUpdate(
      legIndex: index,
      alongLeg: along,
      stopsLeft: _stopsAt[index].where((s) => s > along + 15).length,
      point: GeoUtils.polylinePrefix(_pathOf(leg), done).last,
      onRoute: true,
      arrival: _arrivalAfter(index, at.add(left)),
      metersLeftInLeg: length - along,
      timeLeftInLeg: left,
      aboard: true,
      estimated: true,
    );
  }

  /// At the destination, after the leg [index] ends at [t].
  DateTime _arrivalAfter(int index, DateTime t) {
    for (final next in itinerary.legs.skip(index + 1)) {
      t = _whenRunning(next, t).add(next.duration);
    }
    return t;
  }

  static List<LatLng> _pathOf(Leg leg) =>
      leg.path.length > 1 ? leg.path : [leg.from.position, leg.to.position];

  /// Before the first bus of the day, the plan knows when service begins.
  /// Someone who leaves early still waits for it.
  static DateTime _whenRunning(Leg leg, DateTime t) {
    final line = leg.line;
    return line != null &&
            leg.startTime.isAfter(t) &&
            !line.schedule.isOperating(t)
        ? leg.startTime
        : t;
  }

  /// What is left to wait for a bus that comes every H minutes and has not
  /// come in w: (H − w) / 2, with H twice the planned wait. A late bus is
  /// still expected soon, never "now".
  Duration _waitLeft(Leg leg, DateTime at) {
    if (leg.type != LegType.ride || _legSince != null || _along >= 60) {
      return Duration.zero;
    }
    final starts = _whenRunning(leg, at);
    if (starts.isAfter(at)) return starts.difference(at) + leg.wait;
    final left = leg.wait - at.difference(_legAt!) * 0.5;
    return left > leg.wait * 0.25 ? left : leg.wait * 0.25;
  }

  bool get _joined => _leg > _firstLeg || _along - _legFrom >= _joinedMeters;

  /// Faster than anyone walks along the avenue or, for someone seen at its
  /// start, too far down it to have walked. Being near the stop only means
  /// waiting there.
  bool _aboard(Leg leg, DateTime at) {
    if (leg.type != LegType.ride || _along < 100) return false;
    if (_along >= 400 && (_leg > _firstLeg || _legFrom < 100)) return true;
    final since = _legSince;
    if (since == null) return false;
    final seconds = at.difference(since).inMilliseconds / 1000;
    return seconds > 0 && (_along - _setOffAt) / seconds > 2.5;
  }

  void _progress(RouteMatch m, DateTime at) {
    if (m.legIndex != _leg) {
      _finishLeg();
      _atStopSince = _leg >= 0 && m.alongLeg < 60 ? at : null;
      _leg = m.legIndex;
      _firstLeg = math.min(_firstLeg, _leg);
      final leg = itinerary.legs[_leg];
      final moving = (leg.duration - leg.wait).inMilliseconds / 1000;
      _pace = PaceEstimator(
        plannedPace: moving > 0 && _length[_leg] > 0
            ? moving / _length[_leg]
            : 0.72, // 5 km/h
      );
      _along = _legFrom = m.alongLeg;
      _legAt = _stillSince = at;
      _stillAt = m.alongLeg;
      _legSince = null;
    } else {
      final step = m.alongLeg - _along;
      // Waiting at the stop is not the pace of the bus, nor is standing at
      // the door that of the walk: the clock starts with the movement.
      if (_legSince == null) {
        if (m.alongLeg - _legFrom > 40) {
          _legSince = _lastAt ?? at;
          _setOffAt = _along;
        }
      }
      if ((m.alongLeg - _stillAt).abs() > _pauseMeters) {
        _stillAt = m.alongLeg;
        _stillSince = at;
      }
      // A bus that stands still is in a jam; a person is doing something else.
      final paused =
          itinerary.legs[_leg].type == LegType.walk &&
          at.difference(_stillSince!) > _pauseAfter;
      if (_legSince != null && !paused) {
        final dt = at.difference(_lastAt ?? at);
        if (dt <= const Duration(minutes: 3)) {
          _pace!.observe(step, dt);
        }
      }
      // Never move the rider backwards for noise.
      if (step > 0 || step < -60) _along = m.alongLeg;
    }
    _lastAt = at;
  }

  void _finishLeg() {
    final since = _legSince, until = _lastAt;
    if (_leg < 0 || since == null || until == null) return;
    final leg = itinerary.legs[_leg];
    final covered = _along - _legFrom;
    // Short stretches say more about one traffic light than about the line.
    if (leg.type != LegType.ride || covered < 800) return;
    final moving = leg.duration - leg.wait;
    _rides.add(
      RideObservation(
        legIndex: _leg,
        startedAt: since,
        planned: moving * (covered / _length[_leg]),
        observed: until.difference(since),
        waited: _atStopSince == null ? null : since.difference(_atStopSince!),
      ),
    );
  }

  /// Call when the rider ends the trip, so the last ride counts too.
  void finish() {
    _finishLeg();
    _legSince = null;
  }
}
