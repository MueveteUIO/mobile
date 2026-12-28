import 'dart:math' as math;
import 'dart:typed_data';

import 'package:latlong2/latlong.dart';

import '../../../core/widgets/formatters.dart';
import '../../map/traffic/road_network.dart';
import '../domain/routing.dart' show StreetGraph;
import 'place_index.dart';
import 'place_words.dart';
import 'places.dart';

final _cornerRe = RegExp(r'^(.+?)\s+(?:y|e|con|esq|esquina|&)\s+(.+)$');

final _roadNames = Expando<Map<String, List<String>>>();
final _streetNames = Expando<List<List<String>>>();

bool _covers(List<String> query, List<String> name) =>
    query.every((q) => name.any((n) => n.startsWith(q)));

String _pretty(String raw) {
  final words = raw.trim().split(RegExp(r'\s+'));
  return [
    for (var i = 0; i < words.length; i++)
      i > 0 && stopwords.contains(words[i])
          ? words[i]
          : words[i].isEmpty
          ? ''
          : words[i][0].toUpperCase() + words[i].substring(1),
  ].join(' ');
}

/// How a rider names a corner: "Amazonas y Colón", not "Avenida Amazonas y
/// Avenida Colón".
String cornerName(String a, String b) => '${_street(a)} y ${_street(b)}';

String _street(String name) {
  final short = name.replaceFirst(RegExp(r'^(?:Avenida|Av\.|Calle) '), '');
  return short[0].toUpperCase() + short.substring(1);
}

/// Closest approach between two polylines: (meters, point).
(double, LatLng)? closestApproach(List<LatLng> a, List<LatLng> b) {
  double? best;
  LatLng? at;
  final lat0 = a.first.latitude;
  final kx = math.cos(lat0 * math.pi / 180) * 111320;
  const ky = 110574.0;
  double px(LatLng p) => p.longitude * kx;
  double py(LatLng p) => p.latitude * ky;
  for (var i = 0; i + 1 < a.length; i++) {
    final ax = px(a[i]), ay = py(a[i]);
    final bx = px(a[i + 1]), by = py(a[i + 1]);
    for (var j = 0; j + 1 < b.length; j++) {
      final cx = px(b[j]), cy = py(b[j]);
      final dx = px(b[j + 1]), dy = py(b[j + 1]);
      // Proper crossing: solve the two parametric lines.
      final den = (bx - ax) * (dy - cy) - (by - ay) * (dx - cx);
      if (den.abs() > 1e-9) {
        final t = ((cx - ax) * (dy - cy) - (cy - ay) * (dx - cx)) / den;
        final u = ((cx - ax) * (by - ay) - (cy - ay) * (bx - ax)) / den;
        if (t >= 0 && t <= 1 && u >= 0 && u <= 1) {
          return (
            0,
            LatLng((ay + t * (by - ay)) / ky, (ax + t * (bx - ax)) / kx),
          );
        }
      }
      // Otherwise the nearest endpoint-to-segment gap (streets that meet
      // in a T or are split in the data).
      for (final (qx, qy, sx, sy, ex, ey) in [
        (ax, ay, cx, cy, dx, dy),
        (bx, by, cx, cy, dx, dy),
        (cx, cy, ax, ay, bx, by),
        (dx, dy, ax, ay, bx, by),
      ]) {
        final vx = ex - sx, vy = ey - sy;
        final len2 = vx * vx + vy * vy;
        final t = len2 == 0
            ? 0.0
            : (((qx - sx) * vx + (qy - sy) * vy) / len2).clamp(0.0, 1.0);
        final fx = sx + t * vx, fy = sy + t * vy;
        final d = math.sqrt((qx - fx) * (qx - fx) + (qy - fy) * (qy - fy));
        if (best == null || d < best) {
          best = d;
          at = LatLng((qy + fy) / 2 / ky, (qx + fx) / 2 / kx);
        }
      }
    }
  }
  return best == null ? null : (best, at!);
}

/// The corner of the streets called [a] and [b], from [streets], or null when
/// they do not meet.
///
/// Every town has its Bolívar and its Sucre. A corner counts by how much of
/// both streets there is around it, so that of two avenues comes before that
/// of two lanes; between corners alike, the one nearest to [near].
({LatLng at, String a, String b})? cornerOf(
  List<String> a,
  List<String> b,
  StreetGraph streets, {
  LatLng? near,
}) {
  final names = _streetNames[streets] ??= [
    for (final n in streets.names) searchTokens(n),
  ];
  // Which of the two each name is: 1, 2, or 0 for neither (or for both).
  final side = Uint8List(names.length);
  for (final (i, name) in names.indexed) {
    final inA = _covers(a, name), inB = _covers(b, name);
    if (inA != inB) side[i] = inA ? 1 : 2;
  }
  int sideOf(int edge) => switch (streets.nameAt(edge)) {
    -1 => 0,
    final n => side[n],
  };
  final edges = [
    for (var e = 0; e < streets.edges; e++)
      if (sideOf(e) != 0) e,
  ];
  final ends = [<int>{}, <int>{}];
  for (final e in edges) {
    ends[sideOf(e) - 1].addAll([streets.firstOf(e), streets.secondOf(e)]);
  }
  LatLng at(int node) {
    final (lat, lng) = streets.positionOf(node);
    return LatLng(lat / 1e5, lng / 1e5);
  }

  double apart(LatLng p, LatLng q) =>
      quickMeters(p.latitude, p.longitude, q.latitude, q.longitude);

  // They share a corner or, with a lane for each way or a roundabout between
  // them, come this close.
  const reach = 40.0;
  var corners = [for (final n in ends[0].intersection(ends[1])) at(n)];
  if (corners.isEmpty) {
    final others = [for (final n in ends[1]) at(n)];
    corners = [
      for (final p in ends[0].map(at))
        for (final q in others)
          if (apart(p, q) < reach)
            LatLng(
              (p.latitude + q.latitude) / 2,
              (p.longitude + q.longitude) / 2,
            ),
    ];
  }
  if (corners.isEmpty) return null;

  // An avenue crosses another at up to four points: they are one corner.
  final groups = <List<LatLng>>[];
  for (final c in corners) {
    final group = groups.where((g) => apart(g.first, c) < 120).firstOrNull;
    group == null ? groups.add([c]) : group.add(c);
  }
  double middle(Iterable<double> xs) => xs.reduce((x, y) => x + y) / xs.length;
  final spots = [
    for (final g in groups)
      LatLng(
        middle(g.map((p) => p.latitude)),
        middle(g.map((p) => p.longitude)),
      ),
  ];
  final around = [
    for (final s in spots)
      edges.fold(
        0.0,
        (sum, e) => apart(s, at(streets.firstOf(e))) < 1000
            ? sum + streets.metersOf(e)
            : sum,
      ),
  ];
  final most = around.reduce(math.max);
  var best = around.indexOf(most);
  if (near != null) {
    for (final (i, s) in spots.indexed) {
      if (around[i] > most / 2 && apart(s, near) < apart(spots[best], near)) {
        best = i;
      }
    }
  }
  String called(int which) {
    final here = edges.where((e) => sideOf(e) == which).toList()
      ..sort(
        (x, y) => apart(
          spots[best],
          at(streets.firstOf(x)),
        ).compareTo(apart(spots[best], at(streets.firstOf(y)))),
      );
    return streets.nameOf(here.first)!;
  }

  return (at: spots[best], a: called(1), b: called(2));
}

/// Parses "A y B" (also "A con B", "A esquina B") and places the corner: on
/// [streets], which has them all, or on [roads] while those load; else as the
/// consensus of business addresses that name both streets.
Place? findIntersection(
  String query, {
  StreetGraph? streets,
  RoadNetwork? roads,
  PlaceIndex? pois,
  LatLng? near,
}) {
  final m = _cornerRe.firstMatch(normalizeForSearch(query));
  if (m == null) return null;
  final a = searchTokens(m.group(1)!);
  final b = searchTokens(m.group(2)!);
  if (a.isEmpty || b.isEmpty) return null;

  if (streets != null) {
    if (cornerOf(a, b, streets, near: near) case final c?) {
      return Place(
        name: cornerName(c.a, c.b),
        subtitle: 'Intersección',
        position: c.at,
        kind: PlaceKind.intersection,
      );
    }
  }

  if (roads != null) {
    final names = _roadNames[roads] ??= {
      for (final s in roads.segments)
        if (s.name != null) s.name!: searchTokens(s.name!),
    };
    final segA = <RoadSegment>[];
    final segB = <RoadSegment>[];
    for (final s in roads.segments) {
      final t = s.name == null ? null : names[s.name!];
      if (t == null) continue;
      final inA = _covers(a, t);
      final inB = _covers(b, t);
      if (inA && !inB) segA.add(s);
      if (inB && !inA) segB.add(s);
    }
    (double, LatLng, String, String)? best;
    for (final x in segA) {
      for (final y in segB) {
        // Cheap reject: midpoints more than ~3 km apart.
        if (quickMeters(
              x.mid.latitude,
              x.mid.longitude,
              y.mid.latitude,
              y.mid.longitude,
            ) >
            3000) {
          continue;
        }
        final c = closestApproach(x.points, y.points);
        if (c != null && (best == null || c.$1 < best.$1)) {
          best = (c.$1, c.$2, x.name!, y.name!);
          if (c.$1 == 0) break;
        }
      }
    }
    if (best != null && best.$1 < 60) {
      return Place(
        name: cornerName(best.$3, best.$4),
        subtitle: 'Intersección',
        position: best.$2,
        kind: PlaceKind.intersection,
      );
    }
  }

  if (pois != null) {
    final pts = pois.addressMatches([...a, ...b]);
    if (pts.length >= 2) {
      final lats = [for (final p in pts) p.latitude]..sort();
      final lngs = [for (final p in pts) p.longitude]..sort();
      final mLat = lats[lats.length ~/ 2];
      final mLng = lngs[lngs.length ~/ 2];
      final near = [
        for (final p in pts)
          if (quickMeters(mLat, mLng, p.latitude, p.longitude) < 350) p,
      ];
      if (near.length >= 2) {
        var lat = 0.0, lng = 0.0;
        for (final p in near) {
          lat += p.latitude;
          lng += p.longitude;
        }
        return Place(
          name: '${_pretty(m.group(1)!)} y ${_pretty(m.group(2)!)}',
          subtitle: 'Esquina aproximada, según ${near.length} direcciones',
          position: LatLng(lat / near.length, lng / near.length),
          kind: PlaceKind.intersection,
        );
      }
    }
  }
  return null;
}
