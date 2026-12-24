import 'dart:math' as math;

import 'package:latlong2/latlong.dart';

/// Mean Earth radius in meters (IUGG).
const double earthRadiusMeters = 6371008.8;

/// Pure geographic helpers used across the app (routing, map, reports).
///
/// All distances are in meters and all angles in degrees unless stated.
abstract final class GeoUtils {
  static double _rad(double deg) => deg * math.pi / 180.0;
  static double _deg(double rad) => rad * 180.0 / math.pi;

  /// Great-circle distance between [a] and [b] using the haversine formula.
  static double haversine(LatLng a, LatLng b) {
    final dLat = _rad(b.latitude - a.latitude);
    final dLng = _rad(b.longitude - a.longitude);
    final lat1 = _rad(a.latitude);
    final lat2 = _rad(b.latitude);
    final h =
        math.sin(dLat / 2) * math.sin(dLat / 2) +
        math.cos(lat1) *
            math.cos(lat2) *
            math.sin(dLng / 2) *
            math.sin(dLng / 2);
    return 2 * earthRadiusMeters * math.asin(math.min(1.0, math.sqrt(h)));
  }

  /// Initial bearing from [from] to [to] in degrees, normalized to `[0, 360)`.
  static double bearing(LatLng from, LatLng to) {
    final lat1 = _rad(from.latitude);
    final lat2 = _rad(to.latitude);
    final dLng = _rad(to.longitude - from.longitude);
    final y = math.sin(dLng) * math.cos(lat2);
    final x =
        math.cos(lat1) * math.sin(lat2) -
        math.sin(lat1) * math.cos(lat2) * math.cos(dLng);
    return (_deg(math.atan2(y, x)) + 360.0) % 360.0;
  }

  /// Total length of a polyline in meters (0 for fewer than two points).
  static double polylineLength(List<LatLng> points) {
    var total = 0.0;
    for (var i = 1; i < points.length; i++) {
      total += haversine(points[i - 1], points[i]);
    }
    return total;
  }

  /// Cumulative distance (meters) at each vertex; first value is always 0.
  static List<double> cumulativeDistances(List<LatLng> points) {
    final out = List<double>.filled(points.length, 0);
    for (var i = 1; i < points.length; i++) {
      out[i] = out[i - 1] + haversine(points[i - 1], points[i]);
    }
    return out;
  }

  /// Linear interpolation between two coordinates (fine for short segments).
  static LatLng lerp(LatLng a, LatLng b, double t) => LatLng(
    a.latitude + (b.latitude - a.latitude) * t,
    a.longitude + (b.longitude - a.longitude) * t,
  );

  /// Returns the prefix of [points] covering [fraction] (0..1) of its length,
  /// ending with an interpolated point. [cumulative] may be supplied to avoid
  /// recomputing [cumulativeDistances].
  static List<LatLng> polylinePrefix(
    List<LatLng> points,
    double fraction, {
    List<double>? cumulative,
  }) {
    if (points.length < 2 || fraction >= 1) return List.of(points);
    if (fraction <= 0) return [points.first];
    final cum = cumulative ?? cumulativeDistances(points);
    final target = cum.last * fraction;
    // Binary search for the first vertex whose cumulative distance >= target.
    var lo = 1, hi = cum.length - 1;
    while (lo < hi) {
      final mid = (lo + hi) >> 1;
      if (cum[mid] < target) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    final segLen = cum[lo] - cum[lo - 1];
    final t = segLen <= 0 ? 1.0 : (target - cum[lo - 1]) / segLen;
    return [...points.sublist(0, lo), lerp(points[lo - 1], points[lo], t)];
  }

  /// Local equirectangular projection to meters around [origin] (x east, y north).
  static math.Point<double> toLocalMeters(LatLng p, LatLng origin) {
    final x =
        _rad(p.longitude - origin.longitude) *
        math.cos(_rad(origin.latitude)) *
        earthRadiusMeters;
    final y = _rad(p.latitude - origin.latitude) * earthRadiusMeters;
    return math.Point(x, y);
  }

  /// Projects [p] onto segment [a]-[b]. Returns the clamped parameter `t`
  /// (0..1) and the perpendicular distance in meters.
  static ({double t, double distance}) projectOnSegment(
    LatLng p,
    LatLng a,
    LatLng b,
  ) {
    final pb = toLocalMeters(b, a);
    final pp = toLocalMeters(p, a);
    final len2 = pb.x * pb.x + pb.y * pb.y;
    var t = len2 == 0 ? 0.0 : (pp.x * pb.x + pp.y * pb.y) / len2;
    t = t.clamp(0.0, 1.0);
    final dx = pp.x - pb.x * t;
    final dy = pp.y - pb.y * t;
    return (t: t, distance: math.sqrt(dx * dx + dy * dy));
  }

  /// Nearest point of polyline [line] to [p]: the snapped [point], its
  /// perpendicular [distance] (m) and how far along the line it lies
  /// ([along], m from the first vertex). Null for an empty line.
  static ({LatLng point, double distance, double along})? snapToPolyline(
    LatLng p,
    List<LatLng> line, {
    double from = 0,
    double to = double.infinity,
  }) {
    if (line.isEmpty) return null;
    if (line.length == 1) {
      return (point: line.first, distance: haversine(p, line.first), along: 0);
    }
    var best = double.infinity;
    var bestPoint = line.first;
    var bestAlong = 0.0;
    var walked = 0.0;
    for (var i = 1; i < line.length; i++) {
      final a = line[i - 1], b = line[i];
      final seg = haversine(a, b);
      if (walked <= to && walked + seg >= from) {
        var (:t, :distance) = projectOnSegment(p, a, b);
        final along = walked + seg * t;
        final kept = along.clamp(from, to);
        if (kept != along && seg > 0) {
          t = (kept - walked) / seg;
          distance = haversine(p, lerp(a, b, t));
        }
        if (distance < best) {
          best = distance;
          bestPoint = lerp(a, b, t);
          bestAlong = kept;
        }
      }
      walked += seg;
    }
    return (point: bestPoint, distance: best, along: bestAlong);
  }

  /// Douglas–Peucker simplification with a tolerance in meters.
  ///
  /// Keeps the first and last points; returns a copy for short inputs.
  static List<LatLng> simplify(List<LatLng> points, double toleranceMeters) {
    if (points.length < 3 || toleranceMeters <= 0) return List.of(points);
    final keep = List<bool>.filled(points.length, false);
    keep[0] = true;
    keep[points.length - 1] = true;
    final stack = <(int, int)>[(0, points.length - 1)];
    while (stack.isNotEmpty) {
      final (start, end) = stack.removeLast();
      var maxDist = -1.0;
      var index = -1;
      for (var i = start + 1; i < end; i++) {
        final d = projectOnSegment(
          points[i],
          points[start],
          points[end],
        ).distance;
        if (d > maxDist) {
          maxDist = d;
          index = i;
        }
      }
      if (index != -1 && maxDist > toleranceMeters) {
        keep[index] = true;
        stack
          ..add((start, index))
          ..add((index, end));
      }
    }
    return [
      for (var i = 0; i < points.length; i++)
        if (keep[i]) points[i],
    ];
  }

  /// Formats a distance for Spanish UI ("850 m", "1,2 km").
  static String formatDistance(double meters) {
    if (meters < 1000) return '${(meters / 10).round() * 10} m';
    return '${(meters / 1000).toStringAsFixed(1).replaceAll('.', ',')} km';
  }
}
