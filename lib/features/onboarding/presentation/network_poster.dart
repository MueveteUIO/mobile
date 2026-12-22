import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart' hide Path;

import '../../../core/theme/app_theme.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/mode_ui.dart';
import '../../../data/models/models.dart';

/// Quito drawn by its own transport: every street bus as a thread and, over
/// them, the Metro, the Trole, the Ecovía and the corridors tracing
/// themselves. It is the real network, not an illustration.
class NetworkPoster extends StatelessWidget {
  const NetworkPoster({super.key, required this.network});

  final TransitNetwork network;

  static const _trunk = {
    TransitMode.corredor,
    TransitMode.ecovia,
    TransitMode.trolebus,
    TransitMode.metro,
  };

  @override
  Widget build(BuildContext context) {
    final brightness = Theme.of(context).brightness;
    final cs = Theme.of(context).colorScheme;
    final trunk = [
      for (final m in _trunk)
        for (final l in network.lines)
          if (l.mode == m) l,
    ];
    return ExcludeSemantics(
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1),
        duration: AppMotion.of(context, const Duration(milliseconds: 2200)),
        curve: Curves.easeInOutCubic,
        builder: (context, t, _) => CustomPaint(
          size: Size.infinite,
          isComplex: true,
          painter: _PosterPainter(
            streets: [
              for (final l in network.lines)
                if (!_trunk.contains(l.mode)) l.shape,
            ],
            trunk: [
              for (final l in trunk)
                (
                  l.shape,
                  TransitModeStyle.of(
                    l.mode.styleKey,
                    brightness: brightness,
                  ).color,
                ),
            ],
            street: cs.outlineVariant,
            surface: cs.surface,
            progress: t,
          ),
        ),
      ),
    );
  }
}

class _PosterPainter extends CustomPainter {
  _PosterPainter({
    required this.streets,
    required this.trunk,
    required this.street,
    required this.surface,
    required this.progress,
  });

  final List<List<LatLng>> streets;
  final List<(List<LatLng>, Color)> trunk;
  final Color street;
  final Color surface;
  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    var south = 90.0, north = -90.0, west = 180.0, east = -180.0;
    for (final (shape, _) in trunk) {
      for (final p in shape) {
        south = math.min(south, p.latitude);
        north = math.max(north, p.latitude);
        west = math.min(west, p.longitude);
        east = math.max(east, p.longitude);
      }
    }
    if (north <= south) return;
    // On the equator a degree is the same both ways.
    final scale = math.min(
      size.height * 0.9 / (north - south),
      size.width * 0.9 / (east - west),
    );
    final center = LatLng((north + south) / 2, (east + west) / 2);
    Path project(List<LatLng> shape) {
      final path = Path();
      for (final (i, p) in shape.indexed) {
        final x = size.width / 2 + (p.longitude - center.longitude) * scale;
        final y = size.height / 2 - (p.latitude - center.latitude) * scale;
        i == 0 ? path.moveTo(x, y) : path.lineTo(x, y);
      }
      return path;
    }

    canvas.clipRect(Offset.zero & size);
    final thread = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = street;
    for (final s in streets) {
      canvas.drawPath(project(s), thread);
    }
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    for (final (shape, color) in trunk) {
      for (final m in project(shape).computeMetrics()) {
        final drawn = m.extractPath(0, m.length * progress);
        canvas
          ..drawPath(
            drawn,
            line
              ..strokeWidth = 7
              ..color = surface,
          )
          ..drawPath(
            drawn,
            line
              ..strokeWidth = 4
              ..color = color,
          );
        if (m.getTangentForOffset(m.length * progress) case final tip?) {
          canvas
            ..drawCircle(tip.position, 5, Paint()..color = color)
            ..drawCircle(tip.position, 2.5, Paint()..color = surface);
        }
      }
    }
  }

  @override
  bool shouldRepaint(_PosterPainter old) =>
      old.progress != progress ||
      old.street != street ||
      old.surface != surface ||
      old.trunk.length != trunk.length;
}
