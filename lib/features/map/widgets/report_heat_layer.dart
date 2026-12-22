import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';

import '../../../data/models/models.dart';

/// Heat-like visualization of rider reports: each report is a halo + core
/// circle (radius in meters) whose size grows with votes and whose opacity
/// fades with age (fully transparent at [ttl]).
class ReportHeatLayer extends StatelessWidget {
  /// Creates the layer.
  const ReportHeatLayer({
    super.key,
    required this.reports,
    required this.colorForType,
    this.now,
    this.ttl = const Duration(minutes: 30),
    this.baseRadiusMeters = 70,
    this.radiusPerVoteMeters = 25,
    this.maxRadiusMeters = 300,
  });

  /// Reports to draw.
  final List<UserReport> reports;

  /// Color per report type (take it from the app theme).
  final Color Function(ReportType type) colorForType;

  /// Reference time (default: `DateTime.now()`).
  final DateTime? now;

  /// Report lifetime used to compute the fade.
  final Duration ttl;

  /// Radius for a report without votes.
  final double baseRadiusMeters;

  /// Extra radius per positive vote.
  final double radiusPerVoteMeters;

  /// Radius cap.
  final double maxRadiusMeters;

  /// Opacity factor (0..1) for a report: recency × vote confidence.
  static double intensity(UserReport r, DateTime now, Duration ttl) {
    final age = r.ageAt(now).inSeconds / ttl.inSeconds;
    final recency = (1 - age).clamp(0.0, 1.0);
    final confidence = (0.45 + 0.11 * math.max(0, r.votes)).clamp(0.2, 1.0);
    return recency * confidence;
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
      final radius = math.min(
        maxRadiusMeters,
        baseRadiusMeters + radiusPerVoteMeters * math.max(0, r.votes),
      );
      circles
        ..add(
          CircleMarker(
            point: r.position,
            radius: radius,
            useRadiusInMeter: true,
            color: color.withValues(alpha: 0.18 * k),
          ),
        )
        ..add(
          CircleMarker(
            point: r.position,
            radius: radius * 0.4,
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
