import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart' hide Path;

import '../../../core/brand/mark_shape.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../data/models/models.dart';

/// Quito drawn by its own transport, hanging from the equator where it really
/// is: the sun of the mark sits on latitude 0, over the Mitad del Mundo, and
/// the Metro and the corridors trace themselves towards it. It is the real
/// network, not an illustration; the web opens with the same drawing.
class NetworkPoster extends StatelessWidget {
  const NetworkPoster({super.key, required this.network, this.top = 0});

  /// The sky is there before the network is read.
  final TransitNetwork? network;

  /// Covered by the clock and the battery: the sun stays under them.
  final double top;

  @override
  Widget build(BuildContext context) {
    final city = _City(network, top);
    return ExcludeSemantics(
      child: Stack(
        fit: StackFit.expand,
        children: [
          RepaintBoundary(
            child: CustomPaint(
              isComplex: true,
              painter: _StreetsPainter(
                city: city,
                label: Theme.of(context).textTheme.labelMedium!.copyWith(
                  fontFamily: AppTypography.displayFamily,
                  fontSize: 15,
                  color: AppBrandColors.soft,
                ),
                scaler: MediaQuery.textScalerOf(context)
                    .clamp(maxScaleFactor: 1.3),
              ),
            ),
          ),
          RepaintBoundary(
            child: TweenAnimationBuilder<double>(
              // It starts when there is something to trace.
              key: ValueKey(network == null),
              tween: Tween(begin: 0, end: 1),
              duration: AppMotion.of(
                context,
                const Duration(milliseconds: 2200),
              ),
              curve: AppCurves.routeDraw,
              builder: (context, t, _) => CustomPaint(
                painter: _TrunkPainter(city: city, progress: t),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The lines everybody knows; the Metro on top.
const _trunkModes = [
  TransitMode.corredor,
  TransitMode.ecovia,
  TransitMode.trolebus,
  TransitMode.metro,
];

/// Where the city goes in the box. On the equator a degree is the same both
/// ways, so nothing needs projecting.
class _City {
  _City(this.network, this.top);

  final TransitNetwork? network;
  final double top;

  /// In degrees: the radius of the sun, the end of the Metro and the Trole in
  /// the south, and what must fit from side to side.
  static const _sun = 0.027, _south = 0.342, _width = 0.24;
  static const _center = -78.462, _mitadDelMundo = -78.4558;

  Size _size = Size.zero;
  double _scale = 0;

  /// Measured once: the animation asks for it on every frame.
  late List<(ui.PathMetric, {bool metro})> trunk;

  void fit(Size size) {
    if (size == _size) return;
    _size = size;
    _scale = math.max(
      0,
      math.min(
        (size.height - top - AppSpacing.lg) / (_sun + _south),
        size.width / _width,
      ),
    );
    trunk = [
      for (final mode in _trunkModes)
        for (final line in network?.lines ?? const <TransitLine>[])
          if (line.mode == mode)
            for (final m in draw(line.shape).computeMetrics())
              (m, metro: mode == TransitMode.metro),
    ];
  }

  double get sunRadius => _sun * _scale;
  Offset get sun => _at(0, _mitadDelMundo);

  Offset _at(double latitude, double longitude) => Offset(
    _size.width / 2 + (longitude - _center) * _scale,
    top + AppSpacing.sm + sunRadius - latitude * _scale,
  );

  Path draw(List<LatLng> shape) => Path()
    ..addPolygon([for (final p in shape) _at(p.latitude, p.longitude)], false);
}

/// The sun, the equator and every street bus as a thread: where many share a
/// street, it shines.
class _StreetsPainter extends CustomPainter {
  _StreetsPainter({
    required this.city,
    required this.label,
    required this.scaler,
  });

  final _City city;
  final TextStyle label;
  final TextScaler scaler;

  @override
  void paint(Canvas canvas, Size size) {
    city.fit(size);
    final sun = city.sun, r = city.sunRadius;
    // The cut of the mark, at this size.
    final cut = r * MarkShape.equatorGap / MarkShape.sunRadius;
    final equator = Paint()
      ..color = AppBrandColors.route.withValues(alpha: 0.45)
      ..strokeWidth = 1;
    canvas
      // The equator does not end with the drawing.
      ..drawLine(
        Offset(-size.width, sun.dy),
        Offset(size.width * 2, sun.dy),
        equator,
      )
      ..clipRect(Offset.zero & size)
      ..drawCircle(sun, r, Paint()..color = AppBrandColors.sun)
      ..drawRect(
        Rect.fromLTRB(sun.dx - r, sun.dy - cut, sun.dx + r, sun.dy + cut),
        Paint()..color = AppBrandColors.blue,
      )
      ..drawLine(sun.translate(-r, 0), sun.translate(r, 0), equator);
    TextPainter(
        text: TextSpan(text: 'Latitud 0°', style: label),
        textDirection: TextDirection.ltr,
        textScaler: scaler,
      )
      ..layout()
      ..paint(canvas, Offset(sun.dx + r + AppSpacing.sm, sun.dy + 4))
      ..dispose();

    final thread = Paint()
      ..style = PaintingStyle.stroke
      ..strokeJoin = StrokeJoin.round
      ..color = AppBrandColors.route.withValues(alpha: 0.32);
    for (final line in city.network?.lines ?? const <TransitLine>[]) {
      if (_trunkModes.contains(line.mode)) continue;
      canvas.drawPath(city.draw(line.shape), thread);
    }
    // The valleys go on beyond the picture.
    final fade = Rect.fromLTRB(0, size.height - 40, size.width, size.height);
    canvas.drawRect(
      fade,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            AppBrandColors.blue.withValues(alpha: 0),
            AppBrandColors.blue,
          ],
        ).createShader(fade),
    );
  }

  @override
  bool shouldRepaint(_StreetsPainter old) =>
      old.city.top != city.top ||
      old.city.network != city.network ||
      old.label != label ||
      old.scaler != scaler;
}

class _TrunkPainter extends CustomPainter {
  _TrunkPainter({required this.city, required this.progress});

  final _City city;
  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    city.fit(size);
    canvas.clipRect(Offset.zero & size);
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    for (final (m, :metro) in city.trunk) {
      final drawn = m.extractPath(0, m.length * progress);
      final width = metro ? 4.0 : 2.0;
      canvas
        // A border of the city, so two lines of the same street stay two.
        ..drawPath(
          drawn,
          line
            ..strokeWidth = width + 3
            ..color = AppBrandColors.blue,
        )
        ..drawPath(
          drawn,
          line
            ..strokeWidth = width
            ..color = AppBrandColors.route,
        );
      // Only the Metro carries the stop of the mark.
      if (!metro) continue;
      final tip = m.getTangentForOffset(m.length * progress);
      if (tip == null) continue;
      const ring = 7.0;
      canvas
        ..drawCircle(tip.position, ring, Paint()..color = AppBrandColors.route)
        ..drawCircle(
          tip.position,
          ring * MarkShape.center / MarkShape.ring,
          Paint()..color = AppBrandColors.stop,
        );
    }
  }

  @override
  bool shouldRepaint(_TrunkPainter old) =>
      old.progress != progress || old.city != city;
}
