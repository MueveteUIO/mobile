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
    required this.arrived,
  });

  final int legIndex;

  /// Metres from the start of the leg.
  final double alongLeg;

  /// Stops until getting off (ride legs), including the last one.
  final int stopsLeft;
  final LatLng point;
  final bool onRoute;

  /// Expected arrival at the destination.
  final DateTime arrival;
  final double metersLeftInLeg;
  final bool arrived;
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
  TripTracker(this.itinerary) : _matcher = RouteMatcher(itinerary.legs) {
    for (final leg in itinerary.legs) {
      final path = leg.path.length > 1
          ? leg.path
          : [leg.from.position, leg.to.position];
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
  double _along = 0;
  double _legFrom = 0;
  DateTime? _legSince;
  DateTime? _atStopSince;
  DateTime? _lastAt;
  int _offRouteFixes = 0;

  /// Finished rides, each reported once.
  List<RideObservation> takeObservations() {
    final out = List.of(_rides);
    _rides.clear();
    return out;
  }

  /// Consecutive off-route fixes before saying so: one bad fix in the
  /// Centro Histórico must not trigger a new plan.
  static const offRouteAfter = 6;

  TripUpdate? add(LatLng fix, {double? accuracy, required DateTime at}) {
    final m = _matcher.add(fix, accuracy: accuracy, at: at);
    final on = m != null && m.onRoute;
    _offRouteFixes = on ? 0 : _offRouteFixes + 1;
    if (on) _progress(m, at);
    // Not on the route yet: nothing to say until the trip starts.
    if (_leg < 0) return null;
    final leg = itinerary.legs[_leg];
    final left = (_length[_leg] - _along).clamp(0.0, double.infinity);
    var remaining = _pace!.timeFor(left);
    for (var i = _leg + 1; i < itinerary.legs.length; i++) {
      remaining += itinerary.legs[i].duration;
    }
    return TripUpdate(
      legIndex: _leg,
      alongLeg: _along,
      stopsLeft: leg.type == LegType.ride
          ? _stopsAt[_leg].where((s) => s > _along + 15).length
          : 0,
      point: on ? m.point : fix,
      onRoute: _offRouteFixes < offRouteAfter,
      arrival: at.add(remaining),
      metersLeftInLeg: left,
      arrived: _leg == itinerary.legs.length - 1 && left < 30,
    );
  }

  void _progress(RouteMatch m, DateTime at) {
    if (m.legIndex != _leg) {
      _finishLeg();
      _atStopSince = _leg >= 0 && m.alongLeg < 60 ? at : null;
      _leg = m.legIndex;
      final leg = itinerary.legs[_leg];
      final moving = (leg.duration - leg.wait).inMilliseconds / 1000;
      _pace = PaceEstimator(
        plannedPace: moving > 0 && _length[_leg] > 0
            ? moving / _length[_leg]
            : 0.72, // 5 km/h
      );
      _along = _legFrom = m.alongLeg;
      _legSince = null;
    } else {
      final step = m.alongLeg - _along;
      // Waiting at the stop is not the pace of the bus: the clock starts
      // when it moves.
      if (_legSince == null) {
        if (m.alongLeg - _legFrom > 40) _legSince = _lastAt ?? at;
      }
      if (_legSince != null || itinerary.legs[_leg].type == LegType.walk) {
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
  void finish() => _finishLeg();
}
