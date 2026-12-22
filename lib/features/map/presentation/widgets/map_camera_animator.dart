import 'package:flutter/animation.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

/// Smooth camera flights for flutter_map (it only has instant `move`).
///
/// Center, zoom and rotation are tweened together with an emphasized
/// ease, like Google Maps' recenter. A new flight interrupts the current
/// one from wherever the camera is. With [reduceMotion] the camera jumps.
class MapCameraAnimator {
  MapCameraAnimator(TickerProvider vsync, this.map)
    : _c = AnimationController(vsync: vsync);

  final MapController map;
  final AnimationController _c;
  VoidCallback? _tick;

  /// True while a programmatic flight is running (lets the screen tell
  /// its own moves apart from the user's gestures).
  bool get animating => _c.isAnimating;

  void animateTo({
    LatLng? center,
    double? zoom,
    double? rotation,
    Duration duration = const Duration(milliseconds: 650),
    bool reduceMotion = false,
    Curve curve = Curves.easeInOutCubic,
  }) {
    final MapCamera cam;
    try {
      cam = map.camera;
    } catch (_) {
      return; // Map not laid out yet.
    }
    final c1 = center ?? cam.center;
    final z1 = zoom ?? cam.zoom;
    var r1 = rotation ?? cam.rotation;
    final r0 = cam.rotation;
    // Rotate the short way round.
    while (r1 - r0 > 180) {
      r1 -= 360;
    }
    while (r1 - r0 < -180) {
      r1 += 360;
    }
    _stop();
    if (reduceMotion || duration == Duration.zero) {
      map.moveAndRotate(c1, z1, r1);
      return;
    }
    final lat = Tween(begin: cam.center.latitude, end: c1.latitude);
    final lng = Tween(begin: cam.center.longitude, end: c1.longitude);
    final zt = Tween(begin: cam.zoom, end: z1);
    final rt = Tween(begin: r0, end: r1);
    final eased = CurvedAnimation(parent: _c, curve: curve);
    _tick = () {
      final t = eased.value;
      map.moveAndRotate(
        LatLng(lat.transform(t), lng.transform(t)),
        zt.transform(t),
        rt.transform(t),
      );
    };
    _c
      ..duration = duration
      ..addListener(_tick!)
      ..forward(from: 0);
  }

  void _stop() {
    if (_tick != null) _c.removeListener(_tick!);
    _tick = null;
    _c.stop();
  }

  /// Stops any flight (the user grabbed the map).
  void cancel() => _stop();

  void dispose() {
    _stop();
    _c.dispose();
  }
}
