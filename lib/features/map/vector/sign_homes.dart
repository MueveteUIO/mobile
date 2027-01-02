import 'dart:math' as math;
import 'dart:ui';

import 'package:latlong2/latlong.dart';

import '../../../core/geo/geo.dart';
import '../../../data/models/models.dart';
import 'signs.dart';

/// Where along its trace each line says its name first: 0 is its start and 1
/// its end. The lines come in the order in which they deserve the room.
///
/// The great lines cross the city side by side, some 40 px wide when it is
/// seen whole, and signs left to chance fall on each other: one line ended up
/// named three times and another not at all. Here they are handed out from the
/// farthest view inwards, one line of each mode at a time, and each goes where
/// it covers none of the ones before and, if it can, where its line runs alone.
Map<String, double> signHomes(
  Iterable<TransitLine> lines, {
  Map<String, Stop> stops = const {},
}) {
  final all = [
    for (final l in lines)
      if (l.hasExplicitShape && l.shape.length > 1) _Way(l, stops),
  ]..removeWhere((w) => w.length <= 0);
  final crowd = _Crowd(all);

  // The longest of each mode first, then the second of each, and so on. The
  // ones with no way of their own wait for the rest.
  final turns = <TransitMode, int>{};
  final waiting =
      [
        for (final w in all..sort((a, b) => b.length.compareTo(a.length)))
          (
            way: w,
            since: _since(w.line.mode),
            turn: turns.update(w.line.mode, (n) => n + 1, ifAbsent: () => 0),
          ),
      ]..sort((a, b) {
        final c = a.since.compareTo(b.since);
        if (c != 0) return c;
        final d = a.turn.compareTo(b.turn);
        return d != 0 ? d : a.way.line.mode.index - b.way.line.mode.index;
      });

  final homes = <String, double>{};
  final placed = <Rect Function(double)>[];
  for (var zoom = 10; zoom <= 15; zoom++) {
    final scale = _pxPerMeter(zoom);
    final taken = [for (final box in placed) box(scale)];
    waiting.removeWhere((w) {
      if (w.since > zoom) return false;
      ({double at, Offset point})? best;
      var least = double.infinity;
      for (final (at, point) in w.way.spots) {
        final cost =
            math.min(crowd.around(point, w.way), 4) + 3 * (at - 0.5).abs();
        if (cost >= least) continue;
        final box = w.way.box(point, scale);
        if (taken.any(box.overlaps)) continue;
        least = cost;
        best = (at: at, point: point);
      }
      if (best == null) return false;
      final home = best;
      homes[w.way.line.id] = home.at;
      placed.add((scale) => w.way.box(home.point, scale));
      taken.add(w.way.box(home.point, scale));
      return true;
    });
  }
  // No room even up close: the middle, and the map says who gives way.
  for (final w in waiting) {
    homes[w.way.line.id] = 0.5;
  }
  return homes;
}

final _known = Expando<Map<String, double>>();

/// The [signHomes] of the whole [net], worked out once.
Map<String, double> signHomesOf(TransitNetwork net) =>
    _known[net] ??= signHomes(net.lines, stops: net.stopById);

/// From which zoom a line may say its name: the neighbourhood ones are many.
int _since(TransitMode mode) => switch (mode) {
  TransitMode.interparroquial => 12,
  TransitMode.alimentador => 13,
  TransitMode.busUrbano => 14,
  _ => 10,
};

/// Logical pixels in a metre of Quito at [zoom].
double _pxPerMeter(int zoom) => 512 * math.pow(2, zoom) / 40075017;

/// Metres on a flat Quito, the north up.
Offset _flat(LatLng p) => Offset(p.longitude * 111320, -p.latitude * 110574);

/// A line and the places along it where its sign could go.
class _Way {
  _Way(this.line, Map<String, Stop> stops)
    : _along = GeoUtils.cumulativeDistances(line.shape),
      _size = signSize(line) * _letters + const Offset(_air * 2, _air * 2) {
    // Between two stops of the great lines, as [signSpots] does.
    final marks = [
      if (line.mode.isRapid)
        for (final id in line.stopIds)
          if (stops[id]?.position case final p?)
            ?GeoUtils.snapToPolyline(p, line.shape)?.along,
    ]..sort();
    final every = marks.length > 2
        ? [
            for (var i = 1; i < marks.length; i++)
              if (marks[i] - marks[i - 1] > 50) (marks[i] + marks[i - 1]) / 2,
          ]
        : [for (var d = _step / 2; d < length; d += _step) d];
    spots = [for (final d in every) (d / length, at(d))];
  }

  /// Letters a little larger than the usual ones, and the air between signs.
  static const _letters = 1.25, _air = 4.0;
  static const _step = 400.0;

  final TransitLine line;
  final List<double> _along;
  final Size _size;
  late final List<(double, Offset)> spots;

  double get length => _along.last;

  int _i = 1;

  /// The point at [d] metres; quicker asked for in order.
  Offset at(double d) {
    if (_along[_i - 1] > d) _i = 1;
    while (_i < _along.length - 1 && _along[_i] < d) {
      _i++;
    }
    final step = _along[_i] - _along[_i - 1];
    return Offset.lerp(
      _flat(line.shape[_i - 1]),
      _flat(line.shape[_i]),
      step == 0 ? 0 : ((d - _along[_i - 1]) / step).clamp(0.0, 1.0),
    )!;
  }

  Rect box(Offset point, double scale) => Rect.fromCenter(
    center: point * scale,
    width: _size.width,
    height: _size.height,
  );
}

/// Which lines go through each part of the city.
class _Crowd {
  _Crowd(List<_Way> ways) {
    for (final w in ways) {
      for (var d = 0.0; d <= w.length; d += _side / 2) {
        (_blocks[_block(w.at(d))] ??= {}).add(w);
      }
    }
  }

  static const _side = 300.0;
  final _blocks = <(int, int), Set<_Way>>{};

  (int, int) _block(Offset p) => (p.dx ~/ _side, p.dy ~/ _side);

  /// How many lines at least as important as [way] go by near [p].
  int around(Offset p, _Way way) {
    final (x, y) = _block(p);
    return {
      for (var i = -1; i <= 1; i++)
        for (var j = -1; j <= 1; j++)
          for (final w in _blocks[(x + i, y + j)] ?? const <_Way>{})
            if (w != way && _since(w.line.mode) <= _since(way.line.mode)) w,
    }.length;
  }
}
