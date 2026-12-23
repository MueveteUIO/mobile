import 'dart:math' as math;
import 'dart:typed_data';

import 'package:latlong2/latlong.dart';

/// A patch of land: its edge, counterclockwise and closed, and the edges of
/// the holes in it, clockwise.
typedef Area = ({List<LatLng> edge, List<List<LatLng>> holes});

/// The areas where a grid of [values] stays under [limit], by marching
/// squares: each cell is cut in a straight line, and the cuts join up into
/// rings.
///
/// Between a point inside and one outside the line passes where the value
/// would be [limit]. A value never grows by more than [steepest] from one
/// point to the next, so that one with nothing known around it does not pull
/// the line. Specks of less than [least] cells are left out, and so are holes
/// of less than [leastHole].
List<Area> areasUnder(
  Float32List values, {
  required int rows,
  required int cols,
  required double limit,
  required double steepest,
  required LatLng Function(double row, double col) place,
  double least = 20,
  double leastHole = 20,
}) {
  double value(int r, int c) => r < 0 || c < 0 || r >= rows || c >= cols
      ? double.infinity
      : values[r * cols + c];

  // The sides of the cells, with a margin of one: the one to the east of a
  // point is even, the one to its north is odd.
  final wide = cols + 2;
  int east(int r, int c) => 2 * ((r + 1) * wide + c + 1);
  int north(int r, int c) => east(r, c) + 1;

  // Where a line that enters by one side leaves. Land stays on the left.
  final next = <int, int>{};
  for (var r = -1; r < rows; r++) {
    for (var c = -1; c < cols; c++) {
      final sw = value(r, c) <= limit, se = value(r, c + 1) <= limit;
      final nw = value(r + 1, c) <= limit, ne = value(r + 1, c + 1) <= limit;
      final kind = (sw ? 1 : 0) | (se ? 2 : 0) | (ne ? 4 : 0) | (nw ? 8 : 0);
      if (kind == 0 || kind == 15) continue;
      final south = east(r, c), top = east(r + 1, c);
      final west = north(r, c), right = north(r, c + 1);
      switch (kind) {
        case 1:
          next[south] = west;
        case 2:
          next[right] = south;
        case 3:
          next[right] = west;
        case 4:
          next[top] = right;
        case 5: // two corners that do not touch
          next[south] = west;
          next[top] = right;
        case 6:
          next[top] = south;
        case 7:
          next[top] = west;
        case 8:
          next[west] = top;
        case 9:
          next[south] = top;
        case 10:
          next[right] = south;
          next[west] = top;
        case 11:
          next[right] = top;
        case 12:
          next[west] = right;
        case 13:
          next[south] = right;
        case 14:
          next[west] = south;
      }
    }
  }

  (double, double) cut(int side) {
    final r = side ~/ 2 ~/ wide - 1, c = side ~/ 2 % wide - 1;
    final up = side.isOdd;
    final a = value(r, c), b = up ? value(r + 1, c) : value(r, c + 1);
    final low = math.min(a, b);
    final rise = math.min(math.max(a, b) - low, steepest);
    final t = rise <= 0 ? 0.5 : ((limit - low) / rise).clamp(0.05, 0.95);
    final along = a <= b ? t : 1 - t;
    return up ? (r + along, c.toDouble()) : (r.toDouble(), c + along);
  }

  final edges = <(double, List<(double, double)>)>[];
  final holes = <(double, List<(double, double)>)>[];
  while (next.isNotEmpty) {
    final first = next.keys.first;
    final ring = <(double, double)>[];
    int? side = first;
    while (side != null) {
      ring.add(cut(side));
      side = next.remove(side);
      if (side == first) break;
    }
    final area = _area(ring);
    if (area >= least) edges.add((area, ring));
    if (area <= -leastHole) holes.add((-area, ring));
  }

  List<LatLng> drawn(List<(double, double)> ring) {
    final line = _simplified([...ring, ring.first], 0.12);
    return [for (final (r, c) in line) place(r, c)];
  }

  // A hole belongs to the smallest area around it.
  edges.sort((a, b) => a.$1.compareTo(b.$1));
  final inside = List.generate(edges.length, (_) => <List<LatLng>>[]);
  for (final (size, hole) in holes) {
    for (var i = 0; i < edges.length; i++) {
      if (edges[i].$1 > size && _contains(edges[i].$2, hole.first)) {
        inside[i].add(drawn(hole));
        break;
      }
    }
  }
  return [
    for (var i = edges.length - 1; i >= 0; i--)
      (edge: drawn(edges[i].$2), holes: inside[i]),
  ];
}

/// Cells inside [ring]; negative when it goes round clockwise.
double _area(List<(double, double)> ring) {
  var twice = 0.0;
  for (var i = 0; i < ring.length; i++) {
    final (y0, x0) = ring[i];
    final (y1, x1) = ring[(i + 1) % ring.length];
    twice += x0 * y1 - x1 * y0;
  }
  return twice / 2;
}

bool _contains(List<(double, double)> ring, (double, double) p) {
  final (y, x) = p;
  var inside = false;
  for (var i = 0, j = ring.length - 1; i < ring.length; j = i++) {
    final (yi, xi) = ring[i];
    final (yj, xj) = ring[j];
    if ((yi > y) != (yj > y) && x < (xj - xi) * (y - yi) / (yj - yi) + xi) {
      inside = !inside;
    }
  }
  return inside;
}

/// [line] without the points that leave it within [slack] (Douglas-Peucker).
List<(double, double)> _simplified(List<(double, double)> line, double slack) {
  final keep = Uint8List(line.length);
  keep[0] = keep[line.length - 1] = 1;
  // A ring starts where it ends: split it in two to have a direction.
  final middle = line.length ~/ 2;
  keep[middle] = 1;
  final pending = [(0, middle), (middle, line.length - 1)];
  while (pending.isNotEmpty) {
    final (from, to) = pending.removeLast();
    final (y0, x0) = line[from];
    final (y1, x1) = line[to];
    final dy = y1 - y0, dx = x1 - x0;
    final length = math.sqrt(dx * dx + dy * dy);
    var worst = slack;
    int? at;
    for (var i = from + 1; i < to; i++) {
      final (y, x) = line[i];
      final off = length == 0
          ? math.sqrt((x - x0) * (x - x0) + (y - y0) * (y - y0))
          : ((x - x0) * dy - (y - y0) * dx).abs() / length;
      if (off > worst) {
        worst = off;
        at = i;
      }
    }
    if (at == null) continue;
    keep[at] = 1;
    pending
      ..add((from, at))
      ..add((at, to));
  }
  return [
    for (var i = 0; i < line.length; i++)
      if (keep[i] == 1) line[i],
  ];
}
