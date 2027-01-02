import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:muevete_uio/data/models/models.dart';
import 'package:muevete_uio/features/map/application/map_layers.dart';
import 'package:muevete_uio/features/map/vector/home_layers.dart';
import 'package:muevete_uio/features/map/vector/map_style.dart';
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
      expect(labels(MapBaseType.predeterminado), contains('© OpenMapTiles'));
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
    test('the normal map is the vector style of the app', () {
      expect(
        homeStyle(MapBaseType.predeterminado, dark: false),
        VectorStyle.make(dark: false),
      );
      expect(
        homeStyle(MapBaseType.predeterminado, dark: true),
        VectorStyle.make(dark: true),
      );
    });

    test('satellite is one photo with the names of the app over it', () {
      final style = homeStyle(MapBaseType.satelite, dark: false);
      final json = jsonDecode(style) as Map<String, dynamic>;
      expect(json['glyphs'], contains('{fontstack}'));
      final layers = [for (final l in json['layers'] as List) l as Map];
      final sources = json['sources'] as Map;
      expect([
        for (final l in layers)
          l['type'] == 'background' || sources.containsKey(l['source']),
      ], everyElement(isTrue));

      final photo = layers.indexWhere((l) => l['type'] == 'raster');
      // The streets under it are what shows without internet.
      expect(layers.first['type'], 'background');
      expect([for (final l in layers.take(photo)) l['type']], contains('line'));
      expect({for (final l in layers.skip(photo + 1)) l['type']}, {'symbol'});
      expect(layers[photo + 1]['id'], firstLabelLayer);
      expect(sources.keys, unorderedEquals([citySource, 'photo']));
    });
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

    // From afar only what moves the city, and the buses at the door: Quito has
    // over two hundred lines, and all at once none can be followed.
    expect((metro['fa'], faded.first['fa'], bus['fa']), (1, 1, 0));
    final feeder = _line('feeder', TransitMode.alimentador);
    expect(
      paints(homeLines([feeder], brightness: Brightness.light)).single['fa'],
      0,
    );
    // Out in the valleys the lines that reach them are the skeleton.
    final valley = _line('valley', TransitMode.interparroquial);
    final out = paints(homeLines([valley], brightness: Brightness.light))
        .single;
    expect(out['bus'], isFalse);
    expect(out['fa'] as num, allOf(greaterThan(0), lessThan(1)));
    expect(near['fa'], 1);
    expect(near['fw'] as num, lessThan(metro['fw'] as num));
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
