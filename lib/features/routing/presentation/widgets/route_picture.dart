import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart' show LatLng;

import '../../../../core/brand/brand_mark.dart';
import '../../../../core/brand/mark_shape.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/app_tokens.dart';
import '../../../../core/widgets/widgets.dart';
import '../../../../data/models/models.dart';
import '../../application/in_words.dart';
import '../../application/places.dart';
import '../../domain/routing.dart';

/// A route as a picture, for someone who may not have the app nor know the
/// city: where it runs, what to take and where to get off.
class RoutePicture extends StatelessWidget {
  const RoutePicture({
    super.key,
    required this.itinerary,
    required this.from,
    required this.to,
    required this.now,
    required this.network,
    this.reduced = false,
  });

  final Itinerary itinerary;
  final Place from;
  final Place to;
  final DateTime now;
  final TransitNetwork? network;
  final bool reduced;

  static const width = 360.0;

  /// What of [it] is drawn: from the first stop to the last. Where somebody
  /// starts walking may be their home.
  static List<Leg> drawn(Itinerary it) {
    final first = it.legs.indexWhere((l) => l.type == LegType.ride);
    if (first < 0) return const [];
    final last = it.legs.lastIndexWhere((l) => l.type == LegType.ride);
    return it.legs.sublist(first, last + 1);
  }

  @override
  Widget build(BuildContext context) => Theme(
    data: AppTheme.brand(),
    child: Builder(
      builder: (context) {
        final tt = Theme.of(context).textTheme;
        final cs = Theme.of(context).colorScheme;
        final origin = from.nameForOthers;
        final goal = to.nameForOthers;
        return Material(
          color: AppBrandColors.blue,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              CustomPaint(
                size: const Size(width, 210),
                painter: _TripPainter(legs: drawn(itinerary), network: network),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.gutter,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      goal == null ? 'Cómo llegar' : 'Cómo llegar a $goal',
                      style: tt.displaySmall,
                    ),
                    if (origin != null)
                      Text(
                        'desde $origin',
                        style: tt.titleMedium!.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    const SizedBox(height: AppSpacing.sm),
                    NumText(
                      routeFacts(itinerary, now: now, reduced: reduced),
                      style: tt.bodyLarge!,
                    ),
                    const SizedBox(height: AppSpacing.md),
                    ..._steps(tt, cs),
                    const SizedBox(height: AppSpacing.md),
                    const Divider(),
                    const SizedBox(height: AppSpacing.sm),
                    Row(
                      children: [
                        const BrandMark(height: 28),
                        const SizedBox(width: AppSpacing.sm),
                        Expanded(
                          child: Text('MuéveteUIO', style: tt.titleLarge),
                        ),
                        // The streets it follows are theirs.
                        Text(
                          '© OpenStreetMap',
                          style: tt.bodySmall!.copyWith(
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.md),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    ),
  );

  /// "Ecovía hacia La Marín, 14 min". A bus already says its name in the badge
  /// and goes by its whole route.
  static String _ride(Leg l) {
    final line = l.line!;
    final what = [
      if (line.badge == null) line.popularName ?? line.mode.label,
      if (line.badge != null && line.sign != null)
        line.sign!
      else if (l.towards != null)
        'hacia ${l.towards}',
    ].join(' ');
    return [if (what.isNotEmpty) what, Fmt.duration(l.inMotion)].join(', ');
  }

  List<Widget> _steps(TextTheme tt, ColorScheme cs) {
    final legs = itinerary.legs;
    final lastRide = legs.lastIndexWhere((l) => l.type == LegType.ride);
    final rows = <_Row>[];
    for (final (i, l) in legs.indexed) {
      final end = i == legs.length - 1;
      if (l.type == LegType.walk) {
        // The stop is at the door.
        if (l.distanceMeters < 15 && (i == 0 || end)) continue;
        rows.add((
          track: _Track.walk,
          node: null,
          child: NumText(
            'Camina ${Fmt.distance(l.distanceMeters)}'
            '${end ? ' hasta ${to.nameForOthers ?? 'el destino'}' : ''}',
            style: tt.bodyLarge!.copyWith(color: cs.onSurfaceVariant),
          ),
        ));
        continue;
      }
      if (i == 0 || legs[i - 1].type == LegType.walk) {
        rows.add((
          track: _Track.none,
          node: _Node.stop,
          child: NumText(l.from.name, style: tt.titleMedium!),
        ));
      }
      rows
        ..add((
          track: _Track.ride,
          node: null,
          child: Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.xs,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              ModeBadge.line(l.line!),
              NumText(_ride(l), style: tt.bodyLarge!),
            ],
          ),
        ))
        ..add((
          track: _Track.none,
          node: i == lastRide ? _Node.goal : _Node.stop,
          child: NumText('Bájate en ${l.to.name}', style: tt.titleMedium!),
        ));
    }
    return [
      for (final (i, r) in rows.indexed)
        Stack(
          children: [
            Positioned.fill(
              child: CustomPaint(
                painter: _RailPainter(
                  above: r.node == null
                      ? r.track
                      : (i == 0 ? _Track.none : rows[i - 1].track),
                  below: r.node == null
                      ? r.track
                      : (i == rows.length - 1
                            ? _Track.none
                            : rows[i + 1].track),
                  node: r.node,
                ),
              ),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(
                36,
                r.node == null ? AppSpacing.sm : 2,
                0,
                r.node == null ? AppSpacing.sm : 2,
              ),
              child: r.child,
            ),
          ],
        ),
    ];
  }
}

typedef _Row = ({_Track track, _Node? node, Widget child});

enum _Track { none, ride, walk }

enum _Node { stop, goal }

/// The line that joins the steps, drawn like the route above them.
class _RailPainter extends CustomPainter {
  const _RailPainter({
    required this.above,
    required this.below,
    required this.node,
  });

  final _Track above;
  final _Track below;
  final _Node? node;

  static const _x = 10.0, _y = 14.0;

  @override
  void paint(Canvas canvas, Size size) {
    if (node == null) {
      _track(canvas, above, 0, size.height);
      return;
    }
    _track(canvas, above, 0, _y);
    _track(canvas, below, _y, size.height);
    _drawNode(canvas, const Offset(_x, _y), node!);
  }

  void _track(Canvas canvas, _Track track, double from, double to) {
    switch (track) {
      case _Track.none:
        return;
      case _Track.ride:
        canvas.drawLine(
          Offset(_x, from),
          Offset(_x, to),
          Paint()
            ..color = AppBrandColors.route
            ..strokeWidth = 5,
        );
      case _Track.walk:
        final dot = Paint()..color = AppBrandColors.route;
        for (var y = from + 4; y < to; y += 8) {
          canvas.drawCircle(Offset(_x, y), 1.8, dot);
        }
    }
  }

  @override
  bool shouldRepaint(_RailPainter old) =>
      old.above != above || old.below != below || old.node != node;
}

void _drawNode(Canvas canvas, Offset at, _Node node) {
  final (ring, center, color) = switch (node) {
    _Node.stop => (7.0, 4.0, AppBrandColors.blue),
    // The stop of the mark.
    _Node.goal => (
      10.0,
      10 * MarkShape.center / MarkShape.ring,
      AppBrandColors.stop,
    ),
  };
  canvas
    ..drawCircle(at, ring, Paint()..color = AppBrandColors.route)
    ..drawCircle(at, center, Paint()..color = color);
}

/// The trip over the lines of the city: every trip draws its own mark.
class _TripPainter extends CustomPainter {
  const _TripPainter({required this.legs, required this.network});

  final List<Leg> legs;
  final TransitNetwork? network;

  /// Degrees across at the least: closer, two streets are not a city.
  static const _closest = 0.025;
  static const _margin = 30.0;

  @override
  void paint(Canvas canvas, Size size) {
    final points = [for (final l in legs) ...l.path];
    if (points.isEmpty) return;
    var (south, north) = (90.0, -90.0);
    var (west, east) = (180.0, -180.0);
    for (final p in points) {
      south = math.min(south, p.latitude);
      north = math.max(north, p.latitude);
      west = math.min(west, p.longitude);
      east = math.max(east, p.longitude);
    }
    final scale = math.min(
      (size.width - 2 * _margin) / math.max(_closest, east - west),
      (size.height - 2 * _margin) / math.max(_closest, north - south),
    );
    // On the equator a degree is the same both ways.
    Offset at(LatLng p) => size.center(
      Offset(
        (p.longitude - (east + west) / 2) * scale,
        ((north + south) / 2 - p.latitude) * scale,
      ),
    );
    Path draw(List<LatLng> shape) =>
        Path()..addPolygon([for (final p in shape) at(p)], false);

    canvas
      ..save()
      ..clipRect(Offset.zero & size);
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..color = AppBrandColors.route.withValues(alpha: 0.28);
    for (final l in network?.lines ?? const <TransitLine>[]) {
      canvas.drawPath(draw(l.shape), line);
    }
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
    for (final (width, color) in [
      (10.0, AppBrandColors.blue),
      (5.0, AppBrandColors.route),
    ]) {
      for (final l in legs) {
        if (l.type == LegType.walk || l.path.isEmpty) continue;
        canvas.drawPath(
          draw(l.path),
          line
            ..strokeWidth = width
            ..color = color,
        );
      }
    }
    // Changing stops, on foot.
    final dot = Paint()..color = AppBrandColors.route;
    for (final l in legs) {
      if (l.type != LegType.walk) continue;
      for (final m in draw(l.path).computeMetrics()) {
        for (var d = 0.0; d < m.length; d += 6) {
          canvas.drawCircle(m.getTangentForOffset(d)!.position, 1.6, dot);
        }
      }
    }
    final rides = [
      for (final l in legs)
        if (l.type == LegType.ride && l.path.isNotEmpty) l,
    ];
    for (final l in rides) {
      _drawNode(canvas, at(l.path.first), _Node.stop);
      _drawNode(canvas, at(l.path.last), _Node.stop);
    }
    _drawNode(canvas, at(rides.last.path.last), _Node.goal);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_TripPainter old) =>
      old.legs != legs || old.network != network;
}
