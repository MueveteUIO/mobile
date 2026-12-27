import 'dart:math' as math;

import 'package:latlong2/latlong.dart';

import '../../../core/widgets/formatters.dart';
import '../../map/traffic/road_network.dart';
import 'place_index.dart';
import 'place_words.dart';
import 'places.dart';

final _cornerRe = RegExp(r'^(.+?)\s+(?:y|e|con|esq|esquina|&)\s+(.+)$');

final _roadNames = Expando<Map<String, List<String>>>();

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
  final short = name.replaceFirst(RegExp('^(?:Avenida|Calle) '), '');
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

/// Parses "A y B" (also "A con B", "A esquina B") and places the corner:
/// first on the road network (exact crossing of the two streets), else as
/// the consensus of business addresses that name both streets.
Place? findIntersection(String query, {RoadNetwork? roads, PlaceIndex? pois}) {
  final m = _cornerRe.firstMatch(normalizeForSearch(query));
  if (m == null) return null;
  final a = searchTokens(m.group(1)!);
  final b = searchTokens(m.group(2)!);
  if (a.isEmpty || b.isEmpty) return null;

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
