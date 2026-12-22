import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:movilidad_uio/data/models/models.dart';
import 'package:movilidad_uio/features/map/application/map_layers.dart';
import 'package:movilidad_uio/features/map/vector/home_layers.dart';
import 'package:movilidad_uio/features/map/vector/vector_map.dart';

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
      expect(isVectorStyle(VectorStyle.light), isTrue);
    });

    test('satellite keeps its label overlays as raster sources', () {
      final style = homeStyle(MapBaseType.satelite, dark: false);
      expect(isVectorStyle(style), isFalse);
      final json = jsonDecode(style) as Map<String, dynamic>;
      expect(json['version'], 8);
      expect(json['glyphs'], contains('{fontstack}'));
      expect((json['sources'] as Map), hasLength(3));
      expect((json['layers'] as List).first['type'], 'raster');
    });
  });

  test('dash patterns turn into line-width units', () {
    expect(dashArray('solid', 6), isNull);
    expect(dashArray('dash14.0_6.0', 2), [7, 3]);
    expect(dashArray('dot', 4), isNotNull);
  });

  test('lines near you are strong, street buses are hairlines', () {
    final fc = homeLines(
      [
        _line('metro', TransitMode.metro),
        _line('bus', TransitMode.busUrbano),
        _line('near', TransitMode.busUrbano),
      ],
      brightness: Brightness.light,
      emphasized: {'near'},
    );
    final byColorless = {
      for (final f in _features(fc))
        f['properties']['strong'] as bool
                ? 'strong'
                : (f['properties']['bus'] as bool ? 'bus' : 'transit'):
            f['properties'] as Map,
    };
    expect(byColorless['strong']!['a'], 1.0);
    expect(byColorless['bus']!['w'], 1.5);
    expect(byColorless['transit']!['bus'], isFalse);
    expect(
      byColorless['strong']!['z'] as int,
      greaterThan(byColorless['transit']!['z'] as int),
    );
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

  test('reports get their marker image and a heat weight', () {
    final fc = homeReports([
      UserReport(
        id: 'r1',
        type: ReportType.lleno,
        position: _a,
        createdAt: DateTime(2026, 11, 19, 8),
        votes: 2,
      ),
    ]);
    final f = _features(fc).single;
    expect(f['id'], 'r1');
    expect(f['properties']['icon'], reportIcon(ReportType.lleno));
    expect(f['properties']['weight'], 3);
  });
}
