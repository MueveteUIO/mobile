import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../../../core/geo/geo_utils.dart';

/// Strava-like progressive drawing of a route on a `flutter_map` map.
///
/// Draws a translucent wide "glow" polyline under the main stroke (with an
/// outline), revealing it from start to end over [duration]. A dot marks the
/// moving head while animating. When the platform requests reduced motion
/// (`MediaQuery.disableAnimations`) the full route is drawn immediately.
///
/// Must be placed inside a `FlutterMap` (e.g. in `UioMap.children`).
class AnimatedRoutePolyline extends StatefulWidget {
  /// Creates the layer.
  const AnimatedRoutePolyline({
    super.key,
    required this.points,
    required this.color,
    this.glowColor,
    this.outlineColor,
    this.strokeWidth = 5,
    this.duration = const Duration(milliseconds: 1400),
    this.delay = Duration.zero,
    this.curve = Curves.easeInOutCubic,
    this.dotted = false,
    this.showHead = true,
    this.glow = true,
    this.onCompleted,
  });

  /// Route geometry.
  final List<LatLng> points;

  /// Main stroke color.
  final Color color;

  /// Glow color (defaults to [color] at 35 % opacity).
  final Color? glowColor;

  /// Outline color around the main stroke (defaults to white 90 %).
  final Color? outlineColor;

  /// Main stroke width (logical pixels).
  final double strokeWidth;

  /// Drawing animation duration.
  final Duration duration;

  /// Delay before starting (to chain several legs).
  final Duration delay;

  /// Animation curve.
  final Curve curve;

  /// Dotted stroke (e.g. walking legs).
  final bool dotted;

  /// Show a dot at the drawing head while animating.
  final bool showHead;

  /// Draw the glow underlay.
  final bool glow;

  /// Called when the drawing completes.
  final VoidCallback? onCompleted;

  @override
  State<AnimatedRoutePolyline> createState() => _AnimatedRoutePolylineState();
}

class _AnimatedRoutePolylineState extends State<AnimatedRoutePolyline>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller =
      AnimationController(vsync: this, duration: widget.duration)
        ..addStatusListener((s) {
          if (s == AnimationStatus.completed) widget.onCompleted?.call();
        });
  late CurvedAnimation _anim = CurvedAnimation(
    parent: _controller,
    curve: widget.curve,
  );
  List<double> _cum = const [];
  bool _started = false;

  @override
  void initState() {
    super.initState();
    _cum = GeoUtils.cumulativeDistances(widget.points);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_started) {
      _started = true;
      _start();
    }
  }

  @override
  void didUpdateWidget(AnimatedRoutePolyline old) {
    super.didUpdateWidget(old);
    if (old.curve != widget.curve) {
      _anim.dispose();
      _anim = CurvedAnimation(parent: _controller, curve: widget.curve);
    }
    _controller.duration = widget.duration;
    if (!_samePoints(old.points, widget.points)) {
      _cum = GeoUtils.cumulativeDistances(widget.points);
      _start();
    }
  }

  static bool _samePoints(List<LatLng> a, List<LatLng> b) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  Future<void> _start() async {
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) {
      _controller.value = 1;
      return;
    }
    _controller.value = 0;
    if (widget.delay > Duration.zero) {
      await Future<void>.delayed(widget.delay);
      if (!mounted) return;
    }
    await _controller.forward(from: 0).orCancel.catchError((_) {});
  }

  @override
  void dispose() {
    _anim.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.points.length < 2) return const SizedBox.shrink();
    return AnimatedBuilder(
      animation: _anim,
      builder: (context, _) {
        final t = _anim.value;
        if (t <= 0) return const SizedBox.shrink();
        final pts = GeoUtils.polylinePrefix(widget.points, t, cumulative: _cum);
        final glowColor =
            widget.glowColor ?? widget.color.withValues(alpha: 0.35);
        final outline =
            widget.outlineColor ?? Colors.white.withValues(alpha: 0.9);
        final pattern = widget.dotted
            ? StrokePattern.dotted(spacingFactor: 1.8)
            : const StrokePattern.solid();
        return Stack(
          children: [
            PolylineLayer(
              simplificationTolerance: 0,
              polylines: [
                if (widget.glow && !widget.dotted)
                  Polyline(
                    points: pts,
                    color: glowColor,
                    strokeWidth: widget.strokeWidth * 2.8,
                  ),
                Polyline(
                  points: pts,
                  color: widget.color,
                  strokeWidth: widget.strokeWidth,
                  borderColor: widget.dotted ? Colors.transparent : outline,
                  borderStrokeWidth: widget.dotted ? 0 : 1.5,
                  pattern: pattern,
                ),
              ],
            ),
            if (widget.showHead && t < 1)
              CircleLayer(
                circles: [
                  CircleMarker(
                    point: pts.last,
                    radius: widget.strokeWidth * 1.3,
                    color: widget.color,
                    borderColor: outline,
                    borderStrokeWidth: 2,
                  ),
                ],
              ),
          ],
        );
      },
    );
  }
}
