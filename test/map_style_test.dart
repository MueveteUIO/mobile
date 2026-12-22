import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:movilidad_uio/features/map/vector/map_style.dart';

double _contrast(Color a, Color b) {
  final x = a.computeLuminance() + 0.05, y = b.computeLuminance() + 0.05;
  return x > y ? x / y : y / x;
}

void main() {
  for (final dark in [false, true]) {
    final style = jsonDecode(mapStyle(dark: dark)) as Map<String, Object?>;
    final layers = (style['layers']! as List).cast<Map<String, Object?>>();
    final p = dark ? MapPalette.night : MapPalette.day;

    test('${dark ? 'night' : 'day'} style is well formed', () {
      final ids = [for (final l in layers) l['id']];
      expect(ids.toSet(), hasLength(ids.length));
      final sources = (style['sources']! as Map).keys.toSet();
      for (final l in layers.where((l) => l['type'] != 'background')) {
        expect(sources, contains(l['source']), reason: '${l['id']}');
      }
      // Paints before any tile arrives, and names stay over the routes.
      expect(layers.first['type'], 'background');
      final cut = ids.indexOf(firstLabelLayer);
      expect(layers.skip(cut).every((l) => l['type'] == 'symbol'), isTrue);
      expect(layers.take(cut).any((l) => l['type'] == 'symbol'), isFalse);
    });

    test('${dark ? 'night' : 'day'} labels are readable', () {
      for (final ground in [p.land, p.block, p.campus]) {
        expect(_contrast(p.label, ground), greaterThan(7));
        expect(_contrast(p.labelQuiet, ground), greaterThan(4.5));
      }
      expect(_contrast(p.labelGreen, p.green), greaterThan(4.5));
    });
  }
}
