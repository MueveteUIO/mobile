import 'dart:convert';
import 'dart:typed_data';

import 'package:latlong2/latlong.dart';
import 'package:muevete_uio/features/routing/domain/routing.dart';

/// A junction, [north] and [east] of the origin in steps of 1e-5 degrees
/// (1.11 m), [height] metres up.
typedef Corner = ({int north, int east, double height});

/// A piece of street between two corners, by index.
typedef Piece = ({int a, int b, StreetKind kind});

/// What pieces are called, or what there is at corners, by their index in the
/// list.
typedef Named = Map<int, String>;

const int _lat0 = -20000, _lng0 = -7850000;

/// The position [north] and [east] steps from the origin.
LatLng spot(num north, num east) =>
    LatLng((_lat0 + north) / 1e5, (_lng0 + east) / 1e5);

/// A streets file as `tools/build_walk.py` writes it (database repository).
Uint8List streetsFile(
  List<Corner> corners,
  List<Piece> pieces, {
  Named names = const {},
  Named landmarks = const {},
  Set<int> footbridges = const {},
  Set<int> avenues = const {},
  Set<int> hidden = const {},
}) {
  final out = BytesBuilder();
  void number(int v) {
    while (v > 127) {
      out.addByte(v & 127 | 128);
      v >>= 7;
    }
    out.addByte(v);
  }

  void signed(int v) => number(v >= 0 ? v << 1 : -v * 2 - 1);

  out
    ..add(ascii.encode('WALK'))
    ..addByte(4);
  void text(String s) {
    final bytes = utf8.encode(s);
    number(bytes.length);
    out.add(bytes);
  }

  text('2026-12-21');
  number(corners.length);
  number(pieces.length);
  final called = {...names.values}.toList();
  number(called.length);
  called.forEach(text);
  var y = 0, x = 0, h = 0;
  for (final c in corners) {
    final lat = _lat0 + c.north, lng = _lng0 + c.east;
    final height = (c.height * 10).round();
    signed(lat - y);
    signed(lng - x);
    signed(height - h);
    (y, x, h) = (lat, lng, height);
  }
  var a = 0;
  final order = [for (var i = 0; i < pieces.length; i++) i]
    ..sort((i, j) => pieces[i].a.compareTo(pieces[j].a));
  for (final i in order) {
    final p = pieces[i];
    number(p.a - a);
    signed(p.b - p.a);
    number(
      p.kind.index |
          (footbridges.contains(i) ? 4 : 0) |
          (avenues.contains(i) ? 8 : 0) |
          (hidden.contains(i) ? 16 : 0),
    );
    number(called.indexOf(names[i] ?? '') + 1);
    number(0);
    a = p.a;
  }
  final marks = {...landmarks.values}.toList();
  number(marks.length);
  marks.forEach(text);
  number(landmarks.length);
  var before = 0;
  for (final corner in landmarks.keys.toList()..sort()) {
    number(corner - before);
    number(marks.indexOf(landmarks[corner]!));
    before = corner;
  }
  return out.toBytes();
}

/// The streets of [corners] and [pieces], ready to walk.
StreetGraph streets(
  List<Corner> corners,
  List<Piece> pieces, {
  Named names = const {},
  Named landmarks = const {},
  Set<int> footbridges = const {},
  Set<int> avenues = const {},
  Set<int> hidden = const {},
}) => StreetGraph.parse(
  streetsFile(
    corners,
    pieces,
    names: names,
    landmarks: landmarks,
    footbridges: footbridges,
    avenues: avenues,
    hidden: hidden,
  ),
);
