import 'dart:math' as math;

import 'package:latlong2/latlong.dart';

import '../../../core/geo/geo.dart';

const _distance = Distance();

/// Smooths raw GPS fixes before the blue dot, the camera and trip mode see
/// them. City canyons in the Centro Histórico bounce fixes tens of metres;
/// unfiltered, the dot jitters and trip mode can "pass" a stop it never
/// reached.
///
/// A 1D Kalman filter per axis in local metres (the variance is the fix's
/// accuracy squared), plus two rejections:
/// * a fix much worse than a recent good one (a cell-tower fix after GPS);
/// * a jump faster than any bus in Quito could go.
///
/// Three rejections in a row mean the rider really is elsewhere (out of a
/// tunnel, a new SIM fix): the filter starts over there.
///
/// Standing still (the receiver reports ~0 m/s and the fix lands inside its
/// own accuracy circle) the measurement counts for less: the dot settles
/// at the stop instead of wandering with the multipath noise. This is the
/// "stuck point" Strava strips from recorded tracks, handled live.
///
/// Between fixes the map's native puck interpolates, so the rider glides at
/// frame rate (see `HomeVectorMap`).
class LocationFilter {
  LocationFilter({
    this.maxSpeed = 40,
    this.processNoise = 3,
    this.staleAfter = const Duration(seconds: 30),
    this.stillDamping = 4,
  });

  /// Fastest believable ground speed (m/s). 40 m/s = 144 km/h.
  final double maxSpeed;

  /// How fast the true position may drift from the estimate (m/s).
  final double processNoise;

  /// A good fix older than this no longer vetoes a poor one.
  final Duration staleAfter;

  /// How much less a fix counts while the rider stands still.
  final double stillDamping;

  LatLng? _estimate;
  double _variance = 0;
  DateTime? _time;
  DateTime? _goodAt;
  double _goodAccuracy = double.infinity;
  int _rejected = 0;

  /// Current estimate (null before the first accepted fix).
  LatLng? get estimate => _estimate;

  /// Estimated accuracy radius of [estimate] (m).
  double? get accuracy => _estimate == null ? null : math.sqrt(_variance);

  void reset() {
    _estimate = null;
    _time = null;
    _goodAt = null;
    _goodAccuracy = double.infinity;
    _rejected = 0;
  }

  /// Feeds one raw fix; returns the filtered position, or null when the
  /// fix was rejected (the caller keeps showing the previous estimate).
  /// [speed] (m/s) and [heading] (degrees) let the prediction move with a
  /// bus instead of lagging metres behind it.
  LatLng? add(
    LatLng raw, {
    double? accuracy,
    double? speed,
    double? heading,
    required DateTime at,
  }) {
    final acc = (accuracy == null || accuracy <= 0) ? 25.0 : accuracy;
    final prev = _estimate;
    final prevAt = _time;
    if (prev == null || prevAt == null || _rejected >= 3) {
      reset();
      _accept(raw, acc * acc, at, acc);
      return raw;
    }
    final dt = math.max(0.001, at.difference(prevAt).inMilliseconds / 1000);
    final recentGood = _goodAt != null && at.difference(_goodAt!) < staleAfter;
    // A coarse fix right after a precise one is the network provider
    // talking, not the rider moving.
    if (recentGood && acc > math.max(60, _goodAccuracy * 4)) {
      _rejected++;
      return null;
    }
    final jump = GeoUtils.haversine(prev, raw);
    // Allow the jump the two accuracy circles explain, then cap the speed.
    final unexplained = math.max(0, jump - acc - math.sqrt(_variance));
    if (unexplained / dt > maxSpeed) {
      _rejected++;
      return null;
    }

    // Predict: dead-reckon along the reported course, and let the
    // uncertainty grow with time (faster when moving fast).
    final v = (speed ?? 0) > 0.5 ? speed! : 0.0;
    final ahead = v > 0 && heading != null && heading >= 0
        ? _distance.offset(prev, v * dt, heading)
        : prev;
    final q = processNoise + v * 0.5;
    final predicted = _variance + dt * q * q;
    final still = speed != null && speed >= 0 && speed < 0.5 && jump <= acc;
    final measured = acc * acc * (still ? stillDamping : 1);
    // Update: blend prediction and measurement by their variances.
    final k = predicted / (predicted + measured);
    final next = GeoUtils.lerp(ahead, raw, k);
    _accept(next, (1 - k) * predicted, at, acc);
    return next;
  }

  void _accept(LatLng p, double variance, DateTime at, double rawAccuracy) {
    _estimate = p;
    _variance = variance;
    _rejected = 0;
    _time = at;
    if (rawAccuracy <= 30) {
      _goodAt = at;
      _goodAccuracy = rawAccuracy;
    }
  }
}
