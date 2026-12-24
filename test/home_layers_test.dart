import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:muevete_uio/data/models/models.dart';
import 'package:muevete_uio/features/map/application/map_layers.dart';
import 'package:muevete_uio/features/map/vector/home_layers.dart';
import 'package:muevete_uio/features/map/vector/vector_map.dart';

const _a = LatLng(-0.2105, -78.4890);
const _b = LatLng(-0.2005, -78.4890);

List<Map<String, dynamic>> _features(Map<String, Object> fc) => [
  for (final f in fc['features']! as List) f as Map<String, dynamic>,
];

TransitLine _line(String id, TransitMode mode) => TransitLine(
  id: id,
  code: id,
  name: id,
  mode: mode,
  colorValue: 0xFF000000,
  stopIds: const [],
  shape: const [_a, _b],
);

void main() {
  group('credits', () {
    String onMap(MapBaseType base, {bool traffic = false}) =>
        [for (final c in homeCredits(base, liveTraffic: traffic)) ?c.onMap]
            .join(', ');

    test('each map names who made it, and OpenStreetMap always', () {
      expect(onMap(MapBaseType.predeterminado), 'OpenStreetMap');
      expect(
        onMap(MapBaseType.satelite),
        'Esri, Vantor, Earthstar Geographics, OpenStreetMap',
      );
      expect(onMap(MapBaseType.relieve), 'OpenTopoMap, OpenStreetMap');
      expect(onMap(MapBaseType.transporte), 'memomaps.de, OpenStreetMap');
      expect(
        onMap(MapBaseType.predeterminado, traffic: true),
        'OpenStreetMap, TomTom',
      );
    });

    test('the list has what the owners ask for, with their pages', () {
      List<String> labels(MapBaseType base) => [
        for (final c in homeCredits(base)) c.label,
      ];
      expect(labels(MapBaseType.satelite), contains('Powered by Esri'));
      expect(
        labels(MapBaseType.predeterminado),
        containsAll(['© OpenMapTiles', 'OpenFreeMap']),
      );
      // The photo has no relief under it.
      expect(labels(MapBaseType.satelite).join(), isNot(contains('Relieve')));
      for (final base in MapBaseType.values) {
        for (final c in homeCredits(base, liveTraffic: true)) {
          expect(Uri.parse(c.url).isScheme('https'), isTrue, reason: c.label);
        }
      }
    });
  });

  group('styles', () {
    test('the normal map is the OpenFreeMap vector style', () {
      expect(
        homeStyle(MapBaseType.predeterminado, dark: false),
        VectorStyle.light,
      );
      expect(
        homeStyle(MapBaseType.predeterminado, dark: true),
        VectorStyle.dark,
      );
      expect(hasOwnLabels(VectorStyle.light), isTrue);
    });

    test('satellite is one photo with the names of the app over it', () {
      final style = homeStyle(MapBaseType.satelite, dark: false);
      expect(hasOwnLabels(style), isTrue);
      final json = jsonDecode(style) as Map<String, dynamic>;
      expect(json['glyphs'], contains('{fontstack}'));
      final types = [for (final l in json['layers'] as List) l['type']];
      expect(types.first, 'raster');
      expect(types.skip(1).toSet(), {'symbol'});
      final sources = json['sources'] as Map;
      expect([
        for (final l in json['layers'] as List)
          sources.containsKey(l['source']),
      ], everyElement(isTrue));
    });

    test('relief and transport are one raster source', () {
      for (final base in [MapBaseType.relieve, MapBaseType.transporte]) {
        final style = homeStyle(base, dark: true);
        expect(hasOwnLabels(style), isFalse);
        final json = jsonDecode(style) as Map<String, dynamic>;
        expect(json['sources'] as Map, hasLength(1));
        expect((json['layers'] as List).single['type'], 'raster');
      }
    });
  });

  test('dash patterns turn into line-width units', () {
    expect(dashArray('solid', 6), isNull);
    expect(dashArray('dash14.0_6.0', 2), [7, 3]);
    expect(dashArray('dot', 4), isNotNull);
  });

  test('lines near you are strong, street buses are hairlines', () {
    final lines = [
      _line('metro', TransitMode.metro),
      _line('bus', TransitMode.busUrbano),
      _line('near', TransitMode.busUrbano),
    ];
    List<Map> paints(Map<String, Object> fc) => [
      for (final f in _features(fc)) f['properties'] as Map,
    ];
    final all = paints(homeLines(lines, brightness: Brightness.light));
    final [metro, bus, _] = all;
    expect(metro['bus'], isFalse);
    expect((bus['bus'], bus['w']), (true, 1.5));

    // Next to the strong ones the network steps back, but is all there:
    // panning changes only the few lines near the rider.
    final faded = paints(
      homeLines(lines, brightness: Brightness.light, faded: true),
    );
    expect(faded, hasLength(3));
    expect(faded.first['a'] as num, lessThan(metro['a'] as num));

    final near = paints(
      nearLines(lines, {'near'}, brightness: Brightness.light),
    ).single;
    expect((near['bus'], near['a']), (false, 1));
    expect(near['w'] as num, greaterThan(bus['w'] as num));
  });

  test('stops carry their id (taps) and whether they are stations', () {
    final fc = homeStops(
      const [
        Stop(
          id: 's1',
          name: 'Estación',
          position: _a,
          modes: [TransitMode.metro],
        ),
        Stop(
          id: 's2',
          name: 'Parada',
          position: _b,
          modes: [TransitMode.busUrbano],
        ),
      ],
      brightness: Brightness.light,
      fallback: Colors.blue,
    );
    final f = _features(fc);
    expect(f.map((e) => e['id']), ['s1', 's2']);
    expect(f.map((e) => e['properties']['station']), [true, false]);
  });

  test('reports get their marker image', () {
    final fc = homeReports([
      UserReport(
        id: 'r1',
        type: ReportType.lleno,
        position: _a,
        createdAt: DateTime(2026, 11, 19, 8),
      ),
    ]);
    final f = _features(fc).single;
    expect(f['id'], 'r1');
    expect(f['properties']['icon'], reportIcon(ReportType.lleno));
  });
}
