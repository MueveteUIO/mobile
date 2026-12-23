import 'dart:math' as math;
import 'dart:typed_data';

import 'package:latlong2/latlong.dart';

import 'contours.dart';
import 'min_heap.dart';
import 'network_graph.dart';
import 'service_times.dart';
import 'soonest_rides.dart';
import 'street_graph.dart';
import 'walking.dart';

/// A place one walks from: at [seconds] from leaving, for [reach] metres of
/// street at most.
typedef ReachStart = ({LatLng from, double seconds, double reach});

/// Where one is on foot when leaving [from] at [departAt]: there, and at the
/// stops where some bus leaves them within [limit].
List<ReachStart> reachStarts(
  NetworkGraph graph, {
  required LatLng from,
  required DateTime departAt,
  Duration limit = const Duration(hours: 1),
  ServiceTimes times = const TimetableTimes(),
}) {
  final config = graph.config;
  final rides = SoonestRides(
    graph,
    access: graph.accessStops(from).stops,
    departAt: departAt,
    limit: limit.inSeconds.toDouble(),
    times: times,
  );
  return [
    (
      from: from,
      seconds: 0,
      reach: config.walkOnlyMaxMeters * config.walkReachFactor,
    ),
    for (var s = 0; s < graph.stops.length; s++)
      if (rides.off(s) < double.infinity)
        (
          from: graph.stops[s].position,
          seconds: rides.off(s),
          reach: config.maxAccessMeters * config.walkReachFactor,
        ),
  ];
}

/// Seconds to get to anywhere in the city, on a grid. Infinity where nobody
/// gets.
class ReachField {
  /// Creates a field.
  const ReachField({
    required this.south,
    required this.west,
    required this.rows,
    required this.cols,
    required this.seconds,
    this.corners,
  });

  /// Distance between points of the grid, in 1e-5 degrees: some 75 m.
  static const int cell = 68;

  /// The first point of the grid, in 1e-5 degrees.
  final int south, west;

  /// Size of the grid.
  final int rows, cols;

  /// Seconds at each point, from the south and row by row.
  final Float32List seconds;

  /// Seconds at each corner of the streets and the metres one would still walk
  /// from it; null when the streets are not known.
  final ({Float64List seconds, Float32List left})? corners;

  /// How long to [p]; null when it is not reached.
  ///
  /// With the [streets] walked it is exact. Without them, what the grid says:
  /// across a ravine, too little.
  Duration? at(
    LatLng p, {
    StreetGraph? streets,
    WalkPace pace = const WalkPace(),
  }) {
    final known = corners;
    if (known != null && streets != null) {
      final on = streets.snap(p);
      if (on == null) return null;
      final meters = streets.metersOf(on.edge);
      var best = double.infinity;
      for (final (corner, share, forward) in [
        (streets.firstOf(on.edge), on.at, true),
        (streets.secondOf(on.edge), 1 - on.at, false),
      ]) {
        if (meters * share + on.offset > known.left[corner]) continue;
        best = math.min(
          best,
          known.seconds[corner] +
              on.offset / pace.flatMs +
              _along(streets, pace, on.edge, share, forward: forward),
        );
      }
      return best == double.infinity ? null : Duration(seconds: best.round());
    }
    final y = (p.latitude * 1e5 - south) / cell;
    final x = (p.longitude * 1e5 - west) / cell;
    final r = y.floor(), c = x.floor();
    var sum = 0.0, weight = 0.0;
    for (final (i, wy) in [(r, 1 - (y - r)), (r + 1, y - r)]) {
      for (final (j, wx) in [(c, 1 - (x - c)), (c + 1, x - c)]) {
        if (i < 0 || j < 0 || i >= rows || j >= cols) continue;
        final v = seconds[i * cols + j];
        if (v == double.infinity) continue;
        sum += v * wy * wx;
        weight += wy * wx;
      }
    }
    return weight < 0.2 ? null : Duration(seconds: (sum / weight).round());
  }

  /// The area reached in [limit].
  List<Area> within(Duration limit) => areasUnder(
    seconds,
    rows: rows,
    cols: cols,
    limit: limit.inSeconds.toDouble(),
    // On foot nobody crosses a cell sooner than this.
    steepest: cell * StreetGraph.metersPerLat * 0.9,
    place: (row, col) =>
        LatLng((south + row * cell) / 1e5, (west + col * cell) / 1e5),
  );
}

double _along(
  StreetGraph g,
  WalkPace pace,
  int edge,
  double share, {
  required bool forward,
}) => pace.seconds(
  g.kindOf(edge),
  g.metersOf(edge) * share,
  g.riseOf(edge) * share * (forward ? 1 : -1),
);

/// Walks out of every one of [starts] at once, along [streets] when they are
/// known, until [limit] seconds.
ReachField spread(
  List<ReachStart> starts, {
  required StreetGraph? streets,
  required double limit,
  WalkPace pace = const WalkPace(),
  double detour = 1.3,
}) {
  final cells = _Cells(limit, detour / pace.flatMs);
  for (final s in starts) {
    if (s.seconds > limit) continue;
    cells.add(
      s.from.latitude * 1e5,
      s.from.longitude * 1e5,
      s.seconds,
      streets == null ? s.reach / detour : _Cells.around,
    );
  }
  return cells.field(
    streets == null ? null : _walk(streets, starts, limit, pace, cells),
  );
}

/// Dijkstra from all the [starts], each with its own time and metres to go.
({Float64List seconds, Float32List left}) _walk(
  StreetGraph g,
  List<ReachStart> starts,
  double limit,
  WalkPace pace,
  _Cells cells,
) {
  final n = g.nodes;
  // Rounded to 32 bits, two corners at no distance would call each other sooner
  // for ever.
  final seconds = Float64List(n)..fillRange(0, n, double.infinity);
  final left = Float32List(n);
  final heap = MinHeap();

  void arrive(int node, double at, double metersLeft) {
    if (at > limit || metersLeft < 0 || at >= seconds[node]) return;
    seconds[node] = at;
    left[node] = metersLeft;
    heap.push(at, node);
  }

  double over(int edge, double share, {required bool forward}) =>
      _along(g, pace, edge, share, forward: forward);

  for (final s in starts) {
    if (s.seconds > limit) continue;
    final on = g.snap(s.from);
    if (on == null) continue;
    final at = s.seconds + on.offset / pace.flatMs;
    final meters = g.metersOf(on.edge);
    arrive(
      g.firstOf(on.edge),
      at + over(on.edge, on.at, forward: false),
      s.reach - on.offset - meters * on.at,
    );
    arrive(
      g.secondOf(on.edge),
      at + over(on.edge, 1 - on.at, forward: true),
      s.reach - on.offset - meters * (1 - on.at),
    );
  }
  while (heap.isNotEmpty) {
    final (at, node) = heap.pop();
    if (at > seconds[node]) continue;
    for (final edge in g.edgesAt(node)) {
      final forward = g.firstOf(edge) == node;
      arrive(
        forward ? g.secondOf(edge) : g.firstOf(edge),
        at + over(edge, 1, forward: forward),
        left[node] - g.metersOf(edge),
      );
    }
  }

  for (var node = 0; node < n; node++) {
    if (seconds[node] == double.infinity) continue;
    final (lat, lng) = g.positionOf(node);
    cells.add(lat.toDouble(), lng.toDouble(), seconds[node], _Cells.around);
  }
  // Long pieces of street, between one junction and the next.
  for (var edge = 0; edge < g.edges; edge++) {
    if (g.metersOf(edge) <= _Cells.around) continue;
    final a = g.firstOf(edge), b = g.secondOf(edge);
    if (seconds[a] == double.infinity && seconds[b] == double.infinity) {
      continue;
    }
    final meters = g.metersOf(edge);
    final there = over(edge, 1, forward: true);
    final back = over(edge, 1, forward: false);
    g.inside(edge, _Cells.around, (lat, lng, share) {
      final at = math.min(
        meters * share <= left[a]
            ? seconds[a] + there * share
            : double.infinity,
        meters * (1 - share) <= left[b]
            ? seconds[b] + back * (1 - share)
            : double.infinity,
      );
      if (at <= limit) cells.add(lat, lng, at, _Cells.around);
    });
  }
  return (seconds: seconds, left: left);
}

/// The grid while it is being filled, as big as the city.
class _Cells {
  _Cells(this.limit, this.perMeter);

  /// How far from a street one still counts as there, in metres.
  static const double around = 110;

  static const int _cell = ReachField.cell;
  static const int _south = -90000, _west = -7900000;
  static const int _rows = 160000 ~/ _cell, _cols = 90000 ~/ _cell;

  final double limit;

  /// Seconds per metre in a straight line.
  final double perMeter;

  final Float32List _seconds = Float32List(_rows * _cols)
    ..fillRange(0, _rows * _cols, double.infinity);
  int _top = 0, _bottom = _rows, _right = 0, _left = _cols;

  /// Lowers the time of the points within [radius] metres of a place reached
  /// at [at].
  void add(double lat, double lng, double at, double radius) {
    final y = (lat - _south) / _cell, x = (lng - _west) / _cell;
    final ry = radius / (_cell * StreetGraph.metersPerLat);
    final rx = radius / (_cell * StreetGraph.metersPerLng);
    final r0 = math.max(0, (y - ry).ceil());
    final r1 = math.min(_rows - 1, (y + ry).floor());
    final c0 = math.max(0, (x - rx).ceil());
    final c1 = math.min(_cols - 1, (x + rx).floor());
    for (var r = r0; r <= r1; r++) {
      final dy = (r - y) * _cell * StreetGraph.metersPerLat;
      for (var c = c0; c <= c1; c++) {
        final dx = (c - x) * _cell * StreetGraph.metersPerLng;
        final far = math.sqrt(dx * dx + dy * dy);
        if (far > radius) continue;
        final then = at + far * perMeter;
        final k = r * _cols + c;
        if (then > limit || then >= _seconds[k]) continue;
        _seconds[k] = then;
        _bottom = math.min(_bottom, r);
        _top = math.max(_top, r);
        _left = math.min(_left, c);
        _right = math.max(_right, c);
      }
    }
  }

  /// What was filled, cut to size.
  ReachField field(({Float64List seconds, Float32List left})? corners) {
    final rows = math.max(0, _top - _bottom + 1);
    final cols = math.max(0, _right - _left + 1);
    final out = Float32List(rows * cols);
    for (var r = 0; r < rows; r++) {
      final from = (_bottom + r) * _cols + _left;
      out.setRange(r * cols, (r + 1) * cols, _seconds, from);
    }
    return ReachField(
      south: _south + _bottom * _cell,
      west: _west + _left * _cell,
      rows: rows,
      cols: cols,
      seconds: out,
      corners: corners,
    );
  }
}
