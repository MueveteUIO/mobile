import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:muevete_uio/features/map/vector/map_style.dart';

double _contrast(Color a, Color b) {
  final x = a.computeLuminance() + 0.05, y = b.computeLuminance() + 0.05;
  return x > y ? x / y : y / x;
}

Map<String, Object?> _json(String style) =>
    jsonDecode(style) as Map<String, Object?>;

List<Map<String, Object?>> _layers(Map<String, Object?> style) =>
    (style['layers']! as List).cast();

/// Everything written in quotes inside [value].
Iterable<String> _words(Object? value) sync* {
  switch (value) {
    case String():
      yield value;
    case List():
      for (final v in value) {
        yield* _words(v);
      }
  }
}

void main() {
  for (final dark in [false, true]) {
    final name = dark ? 'night' : 'day';
    final style = _json(mapStyle(dark: dark, files: '/map'));
    final layers = _layers(style);
    final p = dark ? MapPalette.night : MapPalette.day;

    test('the $name style is well formed', () {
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

    test('the names of the $name map are readable', () {
      for (final ground in [p.land, p.block, p.campus]) {
        expect(_contrast(p.label, ground), greaterThan(7));
        for (final ink in [p.labelQuiet, p.health, p.learning, p.shopping]) {
          expect(_contrast(ink, ground), greaterThan(4.5), reason: '$ink');
        }
      }
      expect(_contrast(p.labelGreen, p.green), greaterThan(4.5));
      expect(_contrast(p.labelWater, p.water), greaterThan(4.5));
    });
  }

  test('on a route its streets have the first pick of the room', () {
    List<Object?> names({required bool streetsFirst}) {
      final style = mapStyle(dark: false, streetsFirst: streetsFirst);
      final ids = [for (final l in _layers(_json(style))) l['id']];
      return ids.sublist(ids.indexOf(firstLabelLayer));
    }

    final city = names(streetsFirst: false);
    final route = names(streetsFirst: true);
    expect(route, unorderedEquals(city));
    expect(city.last, 'names-city');
    expect(route.sublist(route.length - 2), [streetNames, 'names-major']);
  });

  test('with its files, the city asks nothing of the network', () {
    final style = _json(mapStyle(dark: false, files: '/map'));
    final city = (style['sources']! as Map)[citySource] as Map;
    expect(city['url'], 'pmtiles://file:///map/map_uio.pmtiles');
    final relief = (style['sources']! as Map)['relief'] as Map;
    expect(relief['url'], 'pmtiles://file:///map/relief_uio.pmtiles');
    expect(style['glyphs'], startsWith('file:///map/'));
    expect(style['sprite'], startsWith('file:///map/'));
    expect(jsonEncode(style), isNot(contains('https://')));
    for (final file in ['map_uio', 'relief_uio']) {
      expect(File('assets/map/$file.pmtiles').existsSync(), isTrue);
    }
  });

  test('the letters and pictograms it asks for are there', () {
    final signs =
        jsonDecode(File('assets/map/signos.json').readAsStringSync()) as Map;
    final layers = _layers(_json(mapStyle(dark: false, files: '/map')));
    var signed = 0;
    for (final l in layers.where((l) => l['type'] == 'symbol')) {
      final layout = l['layout']! as Map;
      for (final font in _words(layout['text-font'])) {
        expect(
          Directory('assets/map/letras/$font').existsSync(),
          isTrue,
          reason: font,
        );
      }
      final icon = layout['icon-image'];
      if (icon is String) expect(signs, contains(icon));
      if (icon is List) signed++;
    }
    expect(signed, 1);
  });

  test('without them it is the same city, from OpenFreeMap', () {
    final own = _json(mapStyle(dark: false, files: '/map'));
    final far = _json(mapStyle(dark: false));
    expect(
      [for (final l in _layers(far)) l['id']],
      [for (final l in _layers(own)) l['id']],
    );
    expect(
      ((far['sources']! as Map)[citySource] as Map)['url'],
      contains('openfreemap'),
    );
    // No pictograms there: asking for one would log an error on every tile.
    expect(far, isNot(contains('sprite')));
    expect(jsonEncode(far), isNot(contains('icon-image')));
    expect(jsonEncode(far), isNot(contains('Barlow')));
  });

  test('the names grow with the letters of the phone', () {
    num size(double letters) {
      final l = _layers(
        _json(mapStyle(dark: false, files: '/map', letters: letters)),
      ).firstWhere((l) => l['id'] == 'names-major');
      return ((l['layout']! as Map)['text-size'] as List)[4] as num;
    }

    expect(size(1.5), size(1) * 1.5);
  });
}
