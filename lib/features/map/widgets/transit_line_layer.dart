import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';

import '../../../data/models/models.dart';

/// Draws transit lines with their dataset `color`.
///
/// When [highlightedLineId] is set, other lines are drawn dimmed and thinner.
/// Pass a [hitNotifier] to detect taps (hit value = line id).
class TransitLineLayer extends StatelessWidget {
  /// Creates the layer.
  const TransitLineLayer({
    super.key,
    required this.lines,
    this.highlightedLineId,
    this.strokeWidth = 4,
    this.outlineColor,
    this.dimOpacity = 0.25,
    this.hitNotifier,
  });

  /// Lines to draw.
  final List<TransitLine> lines;

  /// Line to emphasize, if any.
  final String? highlightedLineId;

  /// Stroke width.
  final double strokeWidth;

  /// Optional outline color (e.g. white on dark basemaps).
  final Color? outlineColor;

  /// Opacity of non-highlighted lines.
  final double dimOpacity;

  /// Hit notifier for tap detection; hit values are line ids.
  final LayerHitNotifier<String>? hitNotifier;

  @override
  Widget build(BuildContext context) {
    final ordered = [
      for (final l in lines)
        if (l.id != highlightedLineId) l,
      for (final l in lines)
        if (l.id == highlightedLineId) l,
    ];
    return PolylineLayer<String>(
      hitNotifier: hitNotifier,
      polylines: [
        for (final l in ordered)
          if (l.shape.length >= 2)
            Polyline<String>(
              points: l.shape,
              hitValue: l.id,
              color: highlightedLineId == null || l.id == highlightedLineId
                  ? l.color
                  : l.color.withValues(alpha: dimOpacity),
              strokeWidth: l.id == highlightedLineId
                  ? strokeWidth * 1.6
                  : strokeWidth,
              borderColor: outlineColor ?? Colors.transparent,
              borderStrokeWidth: outlineColor == null ? 0 : 1,
              // Approximate geometry (joined stops) is drawn dashed.
              pattern: l.hasExplicitShape
                  ? const StrokePattern.solid()
                  : StrokePattern.dashed(segments: const [12, 6]),
            ),
      ],
    );
  }
}
