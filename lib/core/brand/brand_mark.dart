import 'package:flutter/material.dart';

import '../theme/app_tokens.dart';
import 'mark_shape.dart';

/// The mark of the app: a route that climbs the Pichincha, passes in front of
/// the sun the equator cuts in two and ends at a stop (docs/brand/README.md).
///
/// In color it only goes on [AppBrandColors.blue]. Anywhere else, one [ink].
class BrandMark extends StatelessWidget {
  const BrandMark({super.key, required this.height, this.ink})
    : _drawIn = Duration.zero;

  /// The route draws itself, once.
  const BrandMark.drawn({super.key, required this.height, this.ink})
    : _drawIn = AppDurations.routeDraw;

  final double height;
  final Color? ink;
  final Duration _drawIn;

  @override
  Widget build(BuildContext context) => _Drawing(
    duration: _drawIn,
    size: _Trace.mark.view.size * (height / _Trace.mark.view.height),
    painter: (progress) => _TracePainter(
      trace: _Trace.mark,
      route: ink ?? AppBrandColors.route,
      sun: ink ?? AppBrandColors.sun,
      stop: ink == null ? AppBrandColors.stop : null,
      progress: progress,
    ),
  );
}

/// The same journey on the surfaces of the app, ending at a stop that says
/// with an [icon] what this screen is about.
class RouteToStop extends StatelessWidget {
  const RouteToStop({super.key, required this.icon});

  final IconData icon;

  static const _scale = 2.0;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    const trace = _Trace.toIcon;
    final stop = (trace.stop - trace.view.topLeft) * _scale;
    const side = AppSizes.iconMd;
    return Stack(
      children: [
        _Drawing(
          duration: AppDurations.routeDraw,
          size: trace.view.size * _scale,
          painter: (progress) => _TracePainter(
            trace: trace,
            route: cs.primary,
            sun: cs.brightness == Brightness.dark
                ? cs.tertiary
                : cs.tertiaryContainer,
            stop: null,
            progress: progress,
          ),
        ),
        Positioned(
          left: stop.dx - side / 2,
          top: stop.dy - side / 2,
          child: Icon(icon, size: side, color: cs.primary),
        ),
      ],
    );
  }
}

class _Drawing extends StatelessWidget {
  const _Drawing({
    required this.duration,
    required this.size,
    required this.painter,
  });

  final Duration duration;
  final Size size;
  final CustomPainter Function(double progress) painter;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: RepaintBoundary(
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: duration == Duration.zero ? 1 : 0, end: 1),
        duration: AppMotion.of(context, duration),
        curve: AppCurves.routeDraw,
        builder: (context, t, _) =>
            CustomPaint(size: size, painter: painter(t)),
      ),
    ),
  );
}

/// What of the canvas is seen, and the stop where the route ends.
class _Trace {
  const _Trace({
    required this.view,
    required this.stop,
    required this.ring,
    required this.center,
  });

  static const mark = _Trace(
    view: Rect.fromLTRB(20, 27, 89, 77),
    stop: MarkShape.stop,
    ring: MarkShape.ring,
    center: MarkShape.center,
  );

  /// A wider stop, with room for an icon.
  static const toIcon = _Trace(
    view: Rect.fromLTRB(20, 27, 96, 83),
    stop: Offset(81, 68.5),
    ring: 13,
    center: 9.8,
  );

  final Rect view;
  final Offset stop;
  final double ring;
  final double center;
}

class _TracePainter extends CustomPainter {
  const _TracePainter({
    required this.trace,
    required this.route,
    required this.sun,
    required this.stop,
    required this.progress,
  });

  final _Trace trace;
  final Color route;
  final Color sun;

  /// Null leaves a hole.
  final Color? stop;
  final double progress;

  static final _route = Path()..addPolygon(MarkShape.route, false);

  /// The mountain: whatever is under the route hides the sun.
  static final _ground = Path()
    ..addPolygon([
      ...MarkShape.route,
      const Offset(90, 77.5),
      const Offset(108, 108),
      const Offset(0, 108),
      Offset(0, MarkShape.route.first.dy),
    ], true);

  @override
  void paint(Canvas canvas, Size size) {
    final view = trace.view;
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final cut = Paint()..blendMode = BlendMode.clear;
    canvas
      ..save()
      ..scale(size.width / view.width)
      ..translate(-view.left, -view.top)
      // What is cut out lets through whatever is behind.
      ..saveLayer(view, Paint())
      ..drawCircle(MarkShape.sun, MarkShape.sunRadius, Paint()..color = sun)
      ..drawPath(_ground, cut)
      ..drawPath(
        _route,
        line
          ..blendMode = BlendMode.clear
          ..strokeWidth = MarkShape.width + 2 * MarkShape.gap,
      )
      ..drawRect(
        Rect.fromLTRB(
          view.left,
          MarkShape.equator - MarkShape.equatorGap,
          view.right,
          MarkShape.equator + MarkShape.equatorGap,
        ),
        cut,
      );
    line
      ..blendMode = BlendMode.srcOver
      ..color = route
      ..strokeWidth = MarkShape.width;
    for (final m in _route.computeMetrics()) {
      canvas.drawPath(m.extractPath(0, m.length * progress), line);
    }
    // The stop opens when the route reaches it.
    final open = Curves.easeOutBack.transform(
      ((progress - 0.8) / 0.2).clamp(0, 1),
    );
    if (open > 0) {
      canvas
        ..drawCircle(trace.stop, trace.ring * open, Paint()..color = route)
        ..drawCircle(
          trace.stop,
          trace.center * open,
          stop == null ? cut : (Paint()..color = stop!),
        );
    }
    canvas
      ..restore()
      ..restore();
  }

  @override
  bool shouldRepaint(_TracePainter old) =>
      old.progress != progress ||
      old.route != route ||
      old.sun != sun ||
      old.stop != stop;
}
