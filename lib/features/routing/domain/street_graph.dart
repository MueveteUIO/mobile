import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:latlong2/latlong.dart';

/// What a piece of street is, in the order of `tools/build_walk.py`.
enum StreetKind {
  /// A street, a path or a square.
  street,

  /// Steps.
  steps,

  /// A highway without pavement: people walk along it, nobody likes it.
  highway,

  /// Behind a gate: only for who lives or works there.
  private,
}

/// Where a point meets the streets: [offset] metres from [edge], at the share
/// [at] of its length.
typedef Snap = ({int edge, double at, double offset});

/// Where a [StreetGraph] file is wrong.
class StreetFormatException extends FormatException {
  /// Creates the exception.
  const StreetFormatException(super.message);
}

/// The streets and paths around the stops, with their height, as exported by
/// `tools/build_walk.py` in the database repository. Kept in typed arrays: a
/// hundred thousand objects would cost a phone far more than the numbers.
class StreetGraph {
  StreetGraph._({
    required this.version,
    required this._lat,
    required this._lng,
    required this._height,
    required this._first,
    required this._second,
    required this._kind,
    required this._names,
    required this._name,
    required this._inner,
    required this._innerLat,
    required this._innerLng,
    required this._landmarks,
    required this._landmark,
  }) : _meters = Float32List(_first.length) {
    for (var e = 0; e < edges; e++) {
      _meters[e] = _measure(e);
    }
    _joinEdges();
    _fillGrid();
  }

  /// Reads the file.
  factory StreetGraph.parse(Uint8List bytes) {
    if (bytes.length < 6 || String.fromCharCodes(bytes, 0, 4) != 'WALK') {
      throw const StreetFormatException('Not a streets file');
    }
    if (bytes[4] != 4) {
      throw StreetFormatException('Unknown streets version ${bytes[4]}');
    }
    final r = _Reader(bytes, 5);
    final version = r.text();
    final nodes = r.next(), edges = r.next();
    final names = [for (var left = r.next(); left > 0; left--) r.text()];
    final lat = Int32List(nodes), lng = Int32List(nodes);
    final height = Int32List(nodes);
    var y = 0, x = 0, h = 0;
    for (var i = 0; i < nodes; i++) {
      lat[i] = y += r.signed();
      lng[i] = x += r.signed();
      height[i] = h += r.signed();
    }
    final first = Int32List(edges), second = Int32List(edges);
    final kind = Uint8List(edges), inner = Int32List(edges + 1);
    final name = Uint16List(edges);
    final innerLat = <int>[], innerLng = <int>[];
    var a = 0;
    for (var e = 0; e < edges; e++) {
      first[e] = a += r.next();
      second[e] = a + r.signed();
      kind[e] = r.next();
      final called = r.next();
      if (a >= nodes ||
          second[e] < 0 ||
          second[e] >= nodes ||
          kind[e] > (_footbridge | _avenue | _hidden | 3) ||
          called > names.length) {
        throw StreetFormatException('Street $e makes no sense');
      }
      name[e] = called;
      y = lat[a];
      x = lng[a];
      for (var left = r.next(); left > 0; left--) {
        innerLat.add(y += r.signed());
        innerLng.add(x += r.signed());
      }
      inner[e + 1] = innerLat.length;
    }
    final landmarks = [for (var left = r.next(); left > 0; left--) r.text()];
    final landmark = Uint16List(nodes);
    var n = 0;
    for (var left = r.next(); left > 0; left--) {
      n += r.next();
      final mark = r.next();
      if (n >= nodes || mark >= landmarks.length) {
        throw StreetFormatException('The landmark of corner $n makes no sense');
      }
      landmark[n] = mark + 1;
    }
    if (r.at != bytes.length) {
      throw const StreetFormatException('The streets file is cut or too long');
    }
    return StreetGraph._(
      version: version,
      lat: lat,
      lng: lng,
      height: height,
      first: first,
      second: second,
      kind: kind,
      names: names,
      name: name,
      inner: inner,
      innerLat: Int32List.fromList(innerLat),
      innerLng: Int32List.fromList(innerLng),
      landmarks: landmarks,
      landmark: landmark,
    );
  }

  /// OSM snapshot date (yyyy-mm-dd).
  final String version;

  final Int32List _lat, _lng; // 1e-5 degrees
  final Int32List _height; // decimetres
  final Int32List _first, _second;
  final Uint8List _kind; // of StreetKind, plus the flags below
  final List<String> _names; // the most used first
  final Uint16List _name; // 0, none; 1, the first of _names
  final Int32List _inner, _innerLat, _innerLng;
  final List<String> _landmarks; // the most used first
  final Uint16List _landmark; // 0, none; 1, the first of _landmarks
  final Float32List _meters;

  static const int _footbridge = 4, _avenue = 8, _hidden = 16;

  /// Number of junctions.
  int get nodes => _lat.length;

  /// Number of pieces of street.
  int get edges => _first.length;

  /// The junction a piece starts at.
  int firstOf(int edge) => _first[edge];

  /// The junction it ends at.
  int secondOf(int edge) => _second[edge];

  /// What it is.
  StreetKind kindOf(int edge) => StreetKind.values[_kind[edge] & 3];

  /// Whether it goes over an avenue, for people on foot.
  bool isFootbridge(int edge) => _kind[edge] & _footbridge != 0;

  /// Whether there are people and light: an avenue or its pavement.
  bool isAvenue(int edge) => _kind[edge] & _avenue != 0;

  /// Whether nobody sees who walks it: a trail, an alley or an underpass.
  bool isHidden(int edge) => _kind[edge] & _hidden != 0;

  /// The names of the streets, the most used first.
  List<String> get names => _names;

  /// Which of [names] the street of [edge] has; -1 when it has none.
  int nameAt(int edge) => _name[edge] - 1;

  /// How its street is called; null when nobody wrote it down.
  String? nameOf(int edge) => switch (_name[edge]) {
    0 => null,
    final i => _names[i - 1],
  };

  /// What there is to go by at a junction, as people call it: "la iglesia San
  /// Blas"; null when there is nothing anybody would know.
  String? landmarkOf(int node) => switch (_landmark[node]) {
    0 => null,
    final i => _landmarks[i - 1],
  };

  /// Its length.
  double metersOf(int edge) => _meters[edge];

  /// Metres it goes up from its first end to its second.
  double riseOf(int edge) =>
      (_height[_second[edge]] - _height[_first[edge]]) / 10;

  // --- Which pieces meet at a junction -------------------------------------

  late final Int32List _firstEdge;
  late final Int32List _edgesAt;

  void _joinEdges() {
    final start = Int32List(nodes + 1);
    for (var e = 0; e < edges; e++) {
      start[_first[e] + 1]++;
      if (_second[e] != _first[e]) start[_second[e] + 1]++;
    }
    for (var i = 0; i < nodes; i++) {
      start[i + 1] += start[i];
    }
    final next = Int32List.fromList(start);
    final all = Int32List(start[nodes]);
    for (var e = 0; e < edges; e++) {
      all[next[_first[e]]++] = e;
      if (_second[e] != _first[e]) all[next[_second[e]]++] = e;
    }
    _firstEdge = start;
    _edgesAt = all;
  }

  /// The pieces that meet at [node].
  Iterable<int> edgesAt(int node) =>
      Int32List.sublistView(_edgesAt, _firstEdge[node], _firstEdge[node + 1]);

  // --- Shape ---------------------------------------------------------------

  /// Metres per 1e-5 degrees. Quito lies on the equator, where a flat map is
  /// right to a few millimetres per street.
  static const double metersPerLat = 1.10574, metersPerLng = 1.11319;
  static const double _ky = metersPerLat, _kx = metersPerLng;

  /// Where [node] is, in 1e-5 degrees.
  (int lat, int lng) positionOf(int node) => (_lat[node], _lng[node]);

  /// Goes over the inside of [edge] every [step] metres or less, ends left
  /// out: where each point is (1e-5 degrees) and its share of the length.
  void inside(
    int edge,
    double step,
    void Function(double lat, double lng, double share) visit,
  ) {
    final length = _meters[edge];
    final parts = (length / step).ceil();
    var i = 0;
    var done = 0.0, piece = _step(edge, 0);
    for (var k = 1; k < parts; k++) {
      final at = length * k / parts;
      while (done + piece < at && i < _points(edge) - 2) {
        done += piece;
        piece = _step(edge, ++i);
      }
      final t = piece <= 0 ? 0.0 : ((at - done) / piece).clamp(0.0, 1.0);
      visit(
        _latAt(edge, i) + (_latAt(edge, i + 1) - _latAt(edge, i)) * t,
        _lngAt(edge, i) + (_lngAt(edge, i + 1) - _lngAt(edge, i)) * t,
        k / parts,
      );
    }
  }

  /// Number of points of a piece, ends included.
  int _points(int edge) => _inner[edge + 1] - _inner[edge] + 2;

  int _latAt(int edge, int i) {
    if (i == 0) return _lat[_first[edge]];
    final k = _inner[edge] + i - 1;
    return k < _inner[edge + 1] ? _innerLat[k] : _lat[_second[edge]];
  }

  int _lngAt(int edge, int i) {
    if (i == 0) return _lng[_first[edge]];
    final k = _inner[edge] + i - 1;
    return k < _inner[edge + 1] ? _innerLng[k] : _lng[_second[edge]];
  }

  double _step(int edge, int i) {
    final dy = (_latAt(edge, i + 1) - _latAt(edge, i)) * _ky;
    final dx = (_lngAt(edge, i + 1) - _lngAt(edge, i)) * _kx;
    return math.sqrt(dx * dx + dy * dy);
  }

  double _measure(int edge) {
    var total = 0.0;
    for (var i = 0; i < _points(edge) - 1; i++) {
      total += _step(edge, i);
    }
    return total;
  }

  /// The line of [edge] between the shares [from] and [to] of its length, in
  /// that order.
  List<LatLng> along(int edge, double from, double to) {
    if (from > to) return along(edge, to, from).reversed.toList();
    final a = from * _meters[edge], b = to * _meters[edge];
    final out = <LatLng>[];
    var done = 0.0;
    LatLng between(int i, double t) => LatLng(
      (_latAt(edge, i) + (_latAt(edge, i + 1) - _latAt(edge, i)) * t) / 1e5,
      (_lngAt(edge, i) + (_lngAt(edge, i + 1) - _lngAt(edge, i)) * t) / 1e5,
    );
    final last = _points(edge) - 2;
    for (var i = 0; i <= last; i++) {
      final step = _step(edge, i);
      final end = done + step;
      // The ends are the junctions themselves, not a rounding away from them.
      LatLng at(double share, double meters) => switch (share) {
        <= 0 => between(0, 0),
        >= 1 => between(last, 1),
        _ => between(i, step <= 0 ? 0 : ((meters - done) / step).clamp(0, 1)),
      };
      if (out.isEmpty && (a <= end || i == last)) out.add(at(from, a));
      if (out.isNotEmpty) {
        if (b <= end || i == last) {
          out.add(at(to, b));
          break;
        }
        out.add(between(i, 1));
      }
      done = end;
    }
    return out;
  }

  // --- The street nearest to a point ---------------------------------------

  static const int _cell = 100; // 1e-5 degrees, some 111 m
  static const int _rings = 3; // cells looked at around the point

  late final int _south, _west, _rows, _cols;
  late final Int32List _firstInCell;
  late final Int32List _inCell;

  void _fillGrid() {
    if (nodes == 0) {
      _south = _west = _rows = _cols = 0;
      _firstInCell = Int32List(1);
      _inCell = Int32List(0);
      return;
    }
    var south = _lat[0], north = south, west = _lng[0], east = west;
    void cover(Int32List lat, Int32List lng) {
      for (var i = 0; i < lat.length; i++) {
        south = math.min(south, lat[i]);
        north = math.max(north, lat[i]);
        west = math.min(west, lng[i]);
        east = math.max(east, lng[i]);
      }
    }

    cover(_lat, _lng);
    cover(_innerLat, _innerLng);
    _south = south;
    _west = west;
    _rows = (north - south) ~/ _cell + 1;
    _cols = (east - west) ~/ _cell + 1;

    // A piece goes in every cell its bounding box touches; it is short.
    void each(void Function(int cell, int edge) visit) {
      for (var e = 0; e < edges; e++) {
        var y0 = _latAt(e, 0), y1 = y0, x0 = _lngAt(e, 0), x1 = x0;
        for (var i = 1; i < _points(e); i++) {
          final y = _latAt(e, i), x = _lngAt(e, i);
          y0 = math.min(y0, y);
          y1 = math.max(y1, y);
          x0 = math.min(x0, x);
          x1 = math.max(x1, x);
        }
        for (var r = (y0 - south) ~/ _cell; r <= (y1 - south) ~/ _cell; r++) {
          for (var c = (x0 - west) ~/ _cell; c <= (x1 - west) ~/ _cell; c++) {
            visit(r * _cols + c, e);
          }
        }
      }
    }

    final start = Int32List(_rows * _cols + 1);
    each((cell, _) => start[cell + 1]++);
    for (var i = 0; i < start.length - 1; i++) {
      start[i + 1] += start[i];
    }
    final next = Int32List.fromList(start);
    final all = Int32List(start.last);
    each((cell, e) => all[next[cell]++] = e);
    _firstInCell = start;
    _inCell = all;
  }

  /// Metres a worse street must be closer by to be chosen: a stop on an
  /// avenue is not inside the housing estate behind it.
  static double _handicap(StreetKind kind) => switch (kind) {
    StreetKind.private => 25,
    StreetKind.highway => 10,
    StreetKind.street || StreetKind.steps => 0,
  };

  /// The street [p] is on, or null when there is none within some 300 m.
  Snap? snap(LatLng p) {
    final y = p.latitude * 1e5, x = p.longitude * 1e5;
    final row = ((y - _south) / _cell).floor();
    final col = ((x - _west) / _cell).floor();
    Snap? best;
    var least = double.infinity;

    void look(int r, int c) {
      if (r < 0 || c < 0 || r >= _rows || c >= _cols) return;
      final cell = r * _cols + c;
      for (var k = _firstInCell[cell]; k < _firstInCell[cell + 1]; k++) {
        final e = _inCell[k];
        final handicap = _handicap(kindOf(e));
        var done = 0.0;
        for (var i = 0; i < _points(e) - 1; i++) {
          final ax = (_lngAt(e, i) - x) * _kx, ay = (_latAt(e, i) - y) * _ky;
          final bx = (_lngAt(e, i + 1) - x) * _kx;
          final by = (_latAt(e, i + 1) - y) * _ky;
          final dx = bx - ax, dy = by - ay;
          final square = dx * dx + dy * dy;
          final step = math.sqrt(square);
          final t = square <= 0
              ? 0.0
              : (-(ax * dx + ay * dy) / square).clamp(0.0, 1.0);
          final px = ax + dx * t, py = ay + dy * t;
          final offset = math.sqrt(px * px + py * py);
          if (offset + handicap < least) {
            least = offset + handicap;
            final meters = _meters[e];
            best = (
              edge: e,
              at: meters <= 0 ? 0 : ((done + step * t) / meters).clamp(0, 1),
              offset: offset,
            );
          }
          done += step;
        }
      }
    }

    for (var ring = 0; ring <= _rings; ring++) {
      // Everything outside the rings seen is at least this far.
      if (least <= (ring - 1) * _cell * _ky) break;
      for (var r = row - ring; r <= row + ring; r++) {
        final edge = r == row - ring || r == row + ring;
        for (var c = col - ring; c <= col + ring; c += edge ? 1 : 2 * ring) {
          look(r, c);
        }
      }
    }
    return best;
  }

  /// Whether the straight line from [a] to [b] goes over a highway.
  bool crossesHighway(LatLng a, LatLng b) {
    final ay = a.latitude * 1e5, ax = a.longitude * 1e5;
    final by = b.latitude * 1e5, bx = b.longitude * 1e5;
    int row(double y) => ((y - _south) / _cell).floor().clamp(0, _rows - 1);
    int col(double x) => ((x - _west) / _cell).floor().clamp(0, _cols - 1);
    // Which side of the line p-q the point r is on.
    double side(num py, num px, num qy, num qx, num ry, num rx) =>
        ((qx - px) * (ry - py) - (qy - py) * (rx - px)).toDouble();

    if (_rows == 0) return false;
    for (var r = row(math.min(ay, by)); r <= row(math.max(ay, by)); r++) {
      for (var c = col(math.min(ax, bx)); c <= col(math.max(ax, bx)); c++) {
        final cell = r * _cols + c;
        for (var k = _firstInCell[cell]; k < _firstInCell[cell + 1]; k++) {
          final e = _inCell[k];
          if (kindOf(e) != StreetKind.highway) continue;
          for (var i = 0; i < _points(e) - 1; i++) {
            final cy = _latAt(e, i), cx = _lngAt(e, i);
            final dy = _latAt(e, i + 1), dx = _lngAt(e, i + 1);
            if (side(ay, ax, by, bx, cy, cx) * side(ay, ax, by, bx, dy, dx) <=
                    0 &&
                side(cy, cx, dy, dx, ay, ax) * side(cy, cx, dy, dx, by, bx) <=
                    0) {
              return true;
            }
          }
        }
      }
    }
    return false;
  }
}

class _Reader {
  _Reader(this.bytes, this.at);

  final Uint8List bytes;
  int at;

  int next() {
    var value = 0, shift = 0;
    while (true) {
      if (at >= bytes.length) {
        throw const StreetFormatException('The streets file is cut');
      }
      final b = bytes[at++];
      value |= (b & 0x7f) << shift;
      if (b < 0x80) return value;
      shift += 7;
    }
  }

  String text() {
    final length = next();
    if (at + length > bytes.length) {
      throw const StreetFormatException('The streets file is cut');
    }
    return utf8.decode(Uint8List.sublistView(bytes, at, at += length));
  }

  int signed() {
    final v = next();
    return v.isEven ? v >> 1 : -(v >> 1) - 1;
  }
}
