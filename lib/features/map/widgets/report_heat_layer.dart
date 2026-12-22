import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';

import '../../../data/models/models.dart';

/// Heat-like visualization of rider reports: each report is a halo + core
/// circle (radius in meters) whose opacity
/// fades with age (fully transparent at [ttl]).
class ReportHeatLayer extends StatelessWidget {
  /// Creates the layer.
  const ReportHeatLayer({
    super.key,
    required this.reports,
    required this.colorForType,
    this.now,
    this.ttl = const Duration(minutes: 30),
    this.radiusMeters = 90,
  });

  /// Reports to draw.
  final List<UserReport> reports;

  /// Color per report type (take it from the app theme).
  final Color Function(ReportType type) colorForType;

  /// Reference time (default: `DateTime.now()`).
  final DateTime? now;

  /// Report lifetime used to compute the fade.
  final Duration ttl;

  /// Radius of the halo.
  final double radiusMeters;

  /// Opacity factor (0..1) for a report: how recent it is.
  static double intensity(UserReport r, DateTime now, Duration ttl) {
    final age = r.ageAt(now).inSeconds / ttl.inSeconds;
    return (1 - age).clamp(0.0, 1.0) * 0.7;
  }

  @override
  Widget build(BuildContext context) {
    final t = now ?? DateTime.now();
    final circles = <CircleMarker>[];
    // Draw oldest first so fresh reports stay on top.
    final sorted = [...reports]
      ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
    for (final r in sorted) {
      final k = intensity(r, t, ttl);
      if (k <= 0.01) continue;
      final color = colorForType(r.type);
      circles
        ..add(
          CircleMarker(
            point: r.position,
            radius: radiusMeters,
            useRadiusInMeter: true,
            color: color.withValues(alpha: 0.18 * k),
          ),
        )
        ..add(
          CircleMarker(
            point: r.position,
            radius: radiusMeters * 0.4,
            useRadiusInMeter: true,
            color: color.withValues(alpha: 0.55 * k),
            borderColor: color.withValues(alpha: 0.9 * k),
            borderStrokeWidth: 1.5,
          ),
        );
    }
    return CircleLayer(circles: circles);
  }
}
