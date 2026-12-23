import 'dart:ui' show Color;

import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:muevete_uio/core/geo/geo.dart';
import 'package:muevete_uio/data/models/models.dart';
import 'package:muevete_uio/features/map/vector/reach_vector_map.dart';
import 'package:muevete_uio/features/map/vector/route_vector_map.dart';
import 'package:muevete_uio/features/map/vector/vector_map.dart';
import 'package:muevete_uio/features/routing/domain/routing.dart';
import 'package:muevete_uio/features/routing/presentation/widgets/trip_vector_map.dart';

const _d = Distance();
const _a = LatLng(-0.2105, -78.4890);
final _b = _d.offset(_a, 400, 0); // 400 m north
final _c = _d.offset(_b, 400, 90); // then 400 m east

List<List<dynamic>> _coords(Map<String, Object> fc) => [
  for (final f in fc['features']! as List)
    ((f as Map)['geometry'] as Map)['coordinates'] as List<dynamic>,
];

void main() {
  test('colors drop the alpha byte', () {
    expect(cssHex(0xFF1A3E96), '#1a3e96');
    expect(cssHex(0x80000000), '#000000');
  });

  group('splitAlong', () {
    final path = [_a, _b, _c];

    test('cuts at the rider with no gap between the halves', () {
      final s = splitAlong(path, 600);
      expect(s.done.last, s.ahead.first);
      expect(GeoUtils.polylineLength(s.done), closeTo(600, 2));
      expect(GeoUtils.polylineLength(s.ahead), closeTo(200, 2));
    });

    test('before the start and past the end', () {
      expect(splitAlong(path, -5).done, isEmpty);
      expect(splitAlong(path, 9999).ahead, isEmpty);
    });
  });

  group('bearingAlong', () {
    final path = [_a, _b, _c];

    test('follows the street, north then east', () {
      expect(bearingAlong(path, 100)!, closeTo(0, 2));
      expect(bearingAlong(path, 600)!, closeTo(90, 2));
    });

    test('at the very end it still points the way the bus went', () {
      expect(bearingAlong(path, 800)!, closeTo(90, 2));
    });
  });

  group('routeFeatures', () {
    final parts = [
      RoutePart([_a, _b], const Color(0xFF5F6368), walk: true),
      RoutePart([_b, _c], const Color(0xFF007A4D)),
    ];
    List<Map> props(Map<String, Object> g) => [
      for (final f in g['features']! as List) (f as Map)['properties'] as Map,
    ];

    test('is traced from start to end', () {
      expect(routeFeatures(parts, drawn: 0)['features'], isEmpty);
      expect(props(routeFeatures(parts, drawn: 0.05)).single['walk'], isTrue);
      expect(props(routeFeatures(parts)), hasLength(2));
    });

    test('highlighting one part fades the others, never hides them', () {
      final a = [
        for (final p in props(routeFeatures(parts, highlighted: 1))) p['a'],
      ];
      expect(a.last, 1.0);
      expect(a.first, inInclusiveRange(0.2, 0.6));
    });
  });

  group('reachFeatures', () {
    const edge = [LatLng(0, 0), LatLng(0, 3), LatLng(3, 3), LatLng(0, 0)];
    const hole = [LatLng(1, 1), LatLng(1, 2), LatLng(2, 2), LatLng(1, 1)];
    const areas = [
      (edge: edge, holes: [hole]),
      (edge: hole, holes: <List<LatLng>>[]),
    ];

    test('the widest goes first, so that the nearest is on top', () {
      final f = reachFeatures([areas, areas, areas]);
      expect([for (final x in f) (x['properties']! as Map)['step']], [2, 1, 0]);
    });

    test('grows from the nearest, and skips what is not reached', () {
      final f = reachFeatures([const [], areas, areas], shown: 2);
      expect((f.single['properties']! as Map)['step'], 1);
      expect(reachFeatures([areas], shown: 0), isEmpty);
    });

    test('names go on the edge, apart from each other', () {
      final names = reachNames(edge.first, [const [], areas, areas]);
      expect(names.first, isNull);
      expect(names[1], isNot(names[2]));
      expect(edge, containsAll([names[1]!, names[2]!]));
    });

    test('an area is its edge and then its holes, longitude first', () {
      final g = Geo.areas(areas)['geometry']! as Map;
      expect(g['type'], 'MultiPolygon');
      final polygons = g['coordinates'] as List;
      expect(polygons, hasLength(2));
      expect(polygons.first as List, hasLength(2));
      expect(((polygons.first as List).first as List)[1], [3.0, 0.0]);
      expect(polygons.last as List, hasLength(1));
    });
  });

  group('tripGeometry', () {
    final line = TransitLine(
      id: 'l',
      code: 'C1',
      name: 'Prueba',
      mode: TransitMode.busUrbano,
      colorValue: 0xFFE65100,
      stopIds: const ['b', 'c'],
      shape: [_b, _c],
    );
    const sa = Stop(id: 'origin', name: 'Inicio', position: _a);
    final sb = Stop(id: 'b', name: 'B', position: _b);
    final sc = Stop(id: 'destination', name: 'C', position: _c);
    final t = DateTime(2026, 11, 19, 8);
    final it = Itinerary(
      legs: [
        Leg(
          type: LegType.walk,
          from: sa,
          to: sb,
          path: [_a, _b],
          duration: const Duration(minutes: 5),
          startTime: t,
        ),
        Leg(
          type: LegType.ride,
          line: line,
          from: sb,
          to: sc,
          path: [_b, _c],
          duration: const Duration(minutes: 3),
          startTime: t,
        ),
      ],
      duration: const Duration(minutes: 8),
      cost: 0.35,
      transfers: 0,
      walkMeters: 400,
      departAt: t,
    );

    test('on the bus: the walk and the ridden part are done, grey', () {
      final mid = _d.offset(_b, 150, 90);
      final g = tripGeometry(it, legIndex: 1, at: mid);
      final done = _coords(g.done);
      expect(done, hasLength(2)); // the walk + the traveled part
      final ahead = (g.ahead['features']! as List).single as Map;
      // The badge color of street buses, not the raw color of the dataset.
      expect((ahead['properties'] as Map)['color'], '#b35c00');
      expect((ahead['properties'] as Map)['walk'], isFalse);
      expect(g.bearing!, closeTo(90, 2));
    });

    test('far from the route nothing on the leg counts as done', () {
      final lost = _d.offset(_b, 500, 180);
      final g = tripGeometry(it, legIndex: 1, at: lost);
      expect(_coords(g.done), hasLength(1)); // only the walk
    });

    test('the tracker knows better than the nearest point', () {
      // Same place, but 150 m ahead along the leg according to the tracker.
      final g = tripGeometry(it, legIndex: 1, at: _b, along: 150);
      expect(_coords(g.done), hasLength(2));
    });

    test('arrived: the whole trip is done', () {
      final g = tripGeometry(it, legIndex: null, at: _c);
      expect(_coords(g.done), hasLength(2));
      expect(g.ahead['features'], isEmpty);
    });
  });
}
