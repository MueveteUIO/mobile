import 'dart:math' as math;

import 'package:flutter/scheduler.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../../../../core/geo/geo.dart';
import '../../application/compass.dart';

/// Keeps the camera on the rider while following, frame by frame.
///
/// GPS fixes arrive about once a second and the compass ~15 times a
/// second. Restarting a tweened flight on each one makes the camera lurch
/// (it accelerates, brakes, accelerates). Instead each frame closes a fixed
/// fraction of the gap to the latest target (an exponential approach), so
/// the camera glides like Google Maps' navigation view and new targets
/// blend in mid-motion. The ticker stops once the camera has caught up.
class FollowCamera {
  FollowCamera(TickerProvider vsync, this.map, {required this.paused})
    : _vsync = vsync;

  final TickerProvider _vsync;
  final MapController map;

  /// True while another animation owns the camera (a recenter flight).
  final bool Function() paused;

  late final Ticker _ticker = _vsync.createTicker(_tick);
  LatLng? _center;
  double? _rotation;
  Duration _last = Duration.zero;

  /// Seconds for the camera to close ~63 % of the gap.
  static const _centerLag = 0.35;
  static const _rotationLag = 0.22;

  /// Sets where the camera should be. [rotation] is the map rotation in
  /// flutter_map degrees (heading-up uses `-heading`); null keeps it.
  /// [jump] moves at once (reduced motion).
  void follow({LatLng? center, double? rotation, bool jump = false}) {
    if (center != null) _center = center;
    if (rotation != null) _rotation = rotation;
    if (jump) {
      _stopTicker();
      _apply(1, 1);
      return;
    }
    if (!_ticker.isActive) {
      _last = Duration.zero;
      _ticker.start();
    }
  }

  /// Forgets the targets (the rider took the map).
  void stop() {
    _center = null;
    _rotation = null;
    _stopTicker();
  }

  /// Stops turning with the heading but keeps following the position.
  void clearRotation() => _rotation = null;

  void dispose() => _ticker.dispose();

  void _stopTicker() {
    if (_ticker.isActive) _ticker.stop();
  }

  void _tick(Duration elapsed) {
    final dt = _last == Duration.zero
        ? 1 / 60
        : (elapsed - _last).inMicroseconds / 1e6;
    _last = elapsed;
    if (paused()) return;
    final done = _apply(
      1 - math.exp(-dt / _centerLag),
      1 - math.exp(-dt / _rotationLag),
    );
    if (done) _stopTicker();
  }

  /// Moves a fraction of the way; true when nothing is left to do.
  bool _apply(double kCenter, double kRotation) {
    final MapCamera cam;
    try {
      cam = map.camera;
    } catch (_) {
      return true; // Map not laid out yet.
    }
    final c = _center;
    final r = _rotation;
    final toCenter = c == null ? 0.0 : GeoUtils.haversine(cam.center, c);
    final toRotation = r == null ? 0.0 : angleDelta(cam.rotation, r);
    if (toCenter < 0.2 && toRotation.abs() < 0.2) return true;
    final center = c == null || toCenter < 0.2
        ? cam.center
        : GeoUtils.lerp(cam.center, c, kCenter);
    final rotation = cam.rotation + toRotation * kRotation;
    map.moveAndRotate(center, cam.zoom, rotation);
    return false;
  }
}
