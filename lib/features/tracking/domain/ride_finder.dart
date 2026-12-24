import 'dart:math' as math;

import 'package:latlong2/latlong.dart';

import '../../../core/geo/geo.dart';
import '../../routing/domain/network_graph.dart';

/// A direction of a line that goes where the rider has been going, and how far
/// along it they are.
typedef RideMatch = ({RoutePattern pattern, double along});

/// Tells which bus the rider is on from the way it takes: the lines whose
/// route goes by the same streets, in the same direction. Many share an
/// avenue, so the answer is all of them.
class RideFinder {
  RideFinder(this.graph)
    : _patterns = [
        for (final p in graph.patterns) (pattern: p, box: _boxOf(p)),
      ];

  final NetworkGraph graph;
  final List<({RoutePattern pattern, _Box box})> _patterns;

  /// How far from the route of its line a bus is seen: half an avenue and what
  /// the GPS gets wrong.
  static const _reach = 45.0;

  /// The buses that go by [trail], from its oldest place to the newest.
  List<RideMatch> match(List<LatLng> trail) {
    if (trail.length < 2) return const [];
    return [
      for (final (:pattern, :box) in _patterns)
        if (trail.every(box.holds))
          if (_follow(pattern, trail) case final along?)
            (pattern: pattern, along: along),
    ];
  }

  /// Where [trail] ends along [p], or null when [p] does not go by there. A
  /// route can pass twice by the same corner: the pass that explains the rest
  /// is the one.
  static double? _follow(RoutePattern p, List<LatLng> trail) {
    for (final start in _passes(p, trail.first)) {
      var along = start;
      var missed = 0;
      for (var i = 1; i < trail.length; i++) {
        final moved = GeoUtils.haversine(trail[i - 1], trail[i]);
        final near = GeoUtils.snapToPolyline(
          trail[i],
          p.shape,
          from: along - 30,
          to: along + 60 + 1.6 * moved * (missed + 1),
        );
        if (near == null || near.distance > _reach) {
          missed++;
          if (missed > 2) break;
          continue;
        }
        missed = 0;
        along = math.max(along, near.along);
      }
      if (missed > 0) continue;
      final gone = GeoUtils.polylineLength(trail);
      if (along - start >= 0.75 * gone) return along;
    }
    return null;
  }

  static List<double> _passes(RoutePattern p, LatLng at) {
    final out = <double>[];
    var best = double.infinity, along = 0.0;
    for (var i = 1; i < p.shape.length; i++) {
      final r = GeoUtils.projectOnSegment(at, p.shape[i - 1], p.shape[i]);
      if (r.distance <= _reach) {
        if (r.distance < best) {
          best = r.distance;
          along = p.shapeCum[i - 1] + (p.shapeCum[i] - p.shapeCum[i - 1]) * r.t;
        }
      } else if (best < double.infinity) {
        out.add(along);
        best = double.infinity;
      }
    }
    if (best < double.infinity) out.add(along);
    return out;
  }

  static _Box _boxOf(RoutePattern p) {
    var s = 90.0, w = 180.0, n = -90.0, e = -180.0;
    for (final q in p.shape) {
      s = math.min(s, q.latitude);
      n = math.max(n, q.latitude);
      w = math.min(w, q.longitude);
      e = math.max(e, q.longitude);
    }
    // A hundred metres or so, on the equator.
    return _Box(s - .001, w - .001, n + .001, e + .001);
  }
}

/// The way a vehicle has taken since the rider got on.
class RideTrail {
  /// The last kilometre and a half: what went before says little of the bus,
  /// and one wrong fix there would rule it out.
  final List<LatLng> places = [];

  /// Where the rider got on.
  LatLng? get start => _start;
  LatLng? _start;

  /// Metres since then.
  double get meters => _meters;
  double _meters = 0;

  static const _length = 1500.0;

  /// Takes a fix and says whether it adds to the trail. Closer places are the
  /// noise of the GPS, and vague ones are another street.
  bool add(LatLng p, {double? accuracy}) {
    if ((accuracy ?? 0) > 50) return false;
    final last = places.lastOrNull;
    if (last != null) {
      final moved = GeoUtils.haversine(last, p);
      if (moved < 40) return false;
      _meters += moved;
    }
    _start ??= p;
    places.add(p);
    while (places.length > 2 &&
        GeoUtils.polylineLength(places.sublist(1)) > _length) {
      places.removeAt(0);
    }
    return true;
  }

  void clear() {
    places.clear();
    _start = null;
    _meters = 0;
  }
}

class _Box {
  const _Box(this.south, this.west, this.north, this.east);

  final double south, west, north, east;

  bool holds(LatLng p) =>
      p.latitude >= south &&
      p.latitude <= north &&
      p.longitude >= west &&
      p.longitude <= east;
}
