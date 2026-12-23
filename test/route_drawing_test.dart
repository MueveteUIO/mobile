import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:muevete_uio/core/geo/geo.dart';
import 'package:muevete_uio/features/map/presentation/widgets/map_layers.dart';

/// Farthest [drawn] gets from the road [shape].
double _strays(List<LatLng> drawn, List<LatLng> shape) => drawn
    .map((p) => GeoUtils.snapToPolyline(p, shape)!.distance)
    .reduce(math.max);

void main() {
  const quito = LatLng(-0.18, -78.48);
  LatLng at(double x, double y) =>
      LatLng(quito.latitude + y / 111195, quito.longitude + x / 111195);

  test('a turn after a long avenue does not cut the block', () {
    final corner = [at(0, 0), at(1000, 0), at(1000, 800)];
    expect(_strays(smoothShape(corner), corner), lessThan(5));
  });

  test('every line of the network is drawn on its street', () {
    final json = jsonDecode(
      File('assets/data/transit_uio.json').readAsStringSync(),
    );
    var worst = 0.0;
    var id = '';
    for (final l in json['lines'] as List) {
      for (final k in ['shape', 'returnShape']) {
        final shape = [
          for (final p in (l[k] as List?) ?? const [])
            LatLng((p[0] as num).toDouble(), (p[1] as num).toDouble()),
        ];
        if (shape.length < 2) continue;
        final d = _strays(smoothShape(shape), shape);
        if (d > worst) (worst, id) = (d, l['id'] as String);
      }
    }
    expect(worst, lessThan(5), reason: id);
  });
}
