import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:movilidad_uio/core/geo/geo.dart';

import 'fixtures/fixtures.dart';

void main() {
  group('GeoUtils', () {
    test('haversine: one degree of longitude at the equator ≈ 111.2 km', () {
      final d = GeoUtils.haversine(const LatLng(0, 0), const LatLng(0, 1));
      expect(d, closeTo(111195, 50));
    });

    test('haversine: El Recreo → EPN ≈ 5.96 km and symmetric', () {
      final d = GeoUtils.haversine(ccElRecreo, epn);
      expect(d, closeTo(5960, 60));
      expect(GeoUtils.haversine(epn, ccElRecreo), closeTo(d, 1e-6));
      expect(GeoUtils.haversine(epn, epn), 0);
    });

    test('bearing: cardinal directions', () {
      const o = LatLng(-0.2, -78.5);
      expect(GeoUtils.bearing(o, const LatLng(-0.1, -78.5)), closeTo(0, 0.01));
      expect(GeoUtils.bearing(o, const LatLng(-0.2, -78.4)), closeTo(90, 0.01));
      expect(
        GeoUtils.bearing(o, const LatLng(-0.3, -78.5)),
        closeTo(180, 0.01),
      );
      expect(
        GeoUtils.bearing(o, const LatLng(-0.2, -78.6)),
        closeTo(270, 0.01),
      );
    });

    test('polylineLength and cumulativeDistances', () {
      const pts = [LatLng(0, 0), LatLng(0, 0.01), LatLng(0.01, 0.01)];
      final len = GeoUtils.polylineLength(pts);
      expect(len, closeTo(2 * 1111.95, 1));
      final cum = GeoUtils.cumulativeDistances(pts);
      expect(cum.first, 0);
      expect(cum.last, closeTo(len, 1e-6));
      expect(GeoUtils.polylineLength(const [LatLng(0, 0)]), 0);
    });

    test('polylinePrefix returns half of the length', () {
      const pts = [LatLng(0, 0), LatLng(0, 0.01), LatLng(0, 0.02)];
      final half = GeoUtils.polylinePrefix(pts, 0.5);
      expect(
        GeoUtils.polylineLength(half),
        closeTo(GeoUtils.polylineLength(pts) / 2, 1),
      );
      expect(GeoUtils.polylinePrefix(pts, 0).length, 1);
      expect(GeoUtils.polylinePrefix(pts, 1), pts);
    });

    test('Douglas–Peucker removes near-collinear points', () {
      final pts = [
        for (var i = 0; i <= 10; i++) LatLng(0.00001 * (i % 2), 0.001 * i),
      ];
      final simplified = GeoUtils.simplify(pts, 5);
      expect(simplified.length, 2);
      expect(simplified.first, pts.first);
      expect(simplified.last, pts.last);
      // A real corner is kept.
      const corner = [LatLng(0, 0), LatLng(0, 0.01), LatLng(0.01, 0.01)];
      expect(GeoUtils.simplify(corner, 5).length, 3);
    });

    test('formatDistance in Spanish style', () {
      expect(GeoUtils.formatDistance(847), '850 m');
      expect(GeoUtils.formatDistance(1234), '1,2 km');
    });
  });

  group('SpatialIndex', () {
    final rnd = math.Random(7);
    final points = [
      for (var i = 0; i < 2000; i++)
        LatLng(-0.35 + rnd.nextDouble() * 0.3, -78.6 + rnd.nextDouble() * 0.2),
    ];
    final index = SpatialIndex<LatLng>(points, (p) => p, cellSizeMeters: 400);

    test('within() matches brute force', () {
      const q = LatLng(-0.22, -78.51);
      final expected = points
          .where((p) => GeoUtils.haversine(q, p) <= 900)
          .toSet();
      final hits = index.within(q, 900);
      expect(hits.map((h) => h.item).toSet(), expected);
      for (var i = 1; i < hits.length; i++) {
        expect(hits[i].distance, greaterThanOrEqualTo(hits[i - 1].distance));
      }
    });

    test('nearest() returns the k closest', () {
      const q = LatLng(-0.25, -78.52);
      final sorted = [...points]
        ..sort(
          (a, b) =>
              GeoUtils.haversine(q, a).compareTo(GeoUtils.haversine(q, b)),
        );
      final hits = index.nearest(q, k: 5);
      expect(hits.map((h) => h.item).toList(), sorted.take(5).toList());
    });

    test('QuitoGeo.contains', () {
      expect(QuitoGeo.contains(epn), isTrue);
      expect(
        QuitoGeo.contains(const LatLng(-2.17, -79.92)),
        isFalse,
      ); // Guayaquil
    });
  });
}
