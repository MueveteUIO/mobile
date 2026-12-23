import 'dart:convert';

import 'package:flutter/material.dart' show Color;

/// The basemap of MuéveteUIO: whitewashed blocks, andesite streets, the sun on
/// the main avenues and the green of Pichincha and the ravines, over real relief.
///
/// Built here instead of downloaded, so the map opens with its own background
/// at once (never black), looks the same in every screen and can be tested.
/// Data: OpenMapTiles schema served by OpenFreeMap (© OpenStreetMap), relief
/// from the public Terrain Tiles on AWS.
class MapPalette {
  const MapPalette({
    required this.land,
    required this.block,
    required this.green,
    required this.water,
    required this.campus,
    required this.building,
    required this.street,
    required this.streetEdge,
    required this.avenue,
    required this.avenueEdge,
    required this.path,
    required this.label,
    required this.labelQuiet,
    required this.labelGreen,
    required this.halo,
    required this.shade,
    required this.light,
    required this.reliefStrength,
  });

  final Color land, block, green, water, campus, building;
  final Color street, streetEdge, avenue, avenueEdge, path;
  final Color label, labelQuiet, labelGreen, halo, shade, light;
  final double reliefStrength;

  static const day = MapPalette(
    land: Color(0xFFEDEFF3),
    block: Color(0xFFF3F4F7),
    green: Color(0xFFCFE2CC),
    water: Color(0xFFB9D2EC),
    campus: Color(0xFFE3E7F3),
    building: Color(0xFFE0E4EB),
    street: Color(0xFFFFFFFF),
    streetEdge: Color(0xFFD5DAE3),
    avenue: Color(0xFFFFEDBD),
    avenueEdge: Color(0xFFE5CE8E),
    path: Color(0xFFC2C8D3),
    label: Color(0xFF3A3F49), // 9.2:1 on land
    labelQuiet: Color(0xFF5B616D), // 5.4:1 on land
    labelGreen: Color(0xFF2F5E36), // 5.6:1 on green
    halo: Color(0xFFFFFFFF),
    shade: Color(0xFF4A5468),
    light: Color(0xFFFFFFFF),
    reliefStrength: 0.32,
  );

  static const night = MapPalette(
    land: Color(0xFF14171E),
    block: Color(0xFF181C24),
    green: Color(0xFF1B2C22),
    water: Color(0xFF16283F),
    campus: Color(0xFF1D2331),
    building: Color(0xFF21252F),
    street: Color(0xFF2C313C),
    streetEdge: Color(0xFF0F1218),
    avenue: Color(0xFF4A4129),
    avenueEdge: Color(0xFF0F1218),
    path: Color(0xFF353B47),
    label: Color(0xFFD5D8E0), // 12.6:1 on land
    labelQuiet: Color(0xFFA3A8B4), // 7.5:1 on land
    labelGreen: Color(0xFF9CC4A3), // 7.6:1 on green
    halo: Color(0xFF12151C),
    shade: Color(0xFF000000),
    light: Color(0xFF3B4252),
    reliefStrength: 0.45,
  );
}

/// First layer that must stay above the transit lines: street names read over
/// a route, not under it.
const firstLabelLayer = 'names-minor';

String _hex(Color c) =>
    '#${(c.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';

/// `line-width` that grows with the zoom: pairs of (zoom, pixels).
List<Object> _grow(List<(num, num)> stops) => [
  'interpolate',
  ['exponential', 1.5],
  ['zoom'],
  for (final (z, w) in stops) ...[z, w],
];

List<Object> _is(String key, List<String> values) => [
  'in',
  ['get', key],
  ['literal', values],
];

/// The style as MapLibre JSON.
String mapStyle({required bool dark}) => _style(dark: dark);

/// Aerial photo with the app's own names over it. One layer of images: the
/// provider's own names would be two more, three times the download and the
/// drawing, and blurred on a phone screen.
String satelliteStyle({
  required String tiles,
  required int maxzoom,
  required String attribution,
}) => _style(
  // Light names with a dark edge, which read over any photo.
  dark: true,
  photo: {
    'type': 'raster',
    'tiles': [tiles],
    'tileSize': 256,
    'maxzoom': maxzoom,
    'attribution': attribution,
  },
);

String _style({required bool dark, Map<String, Object>? photo}) {
  final p = dark ? MapPalette.night : MapPalette.day;
  const name = [
    'coalesce',
    ['get', 'name:es'],
    ['get', 'name'],
  ];

  Map<String, Object> fill(
    String id,
    String from,
    Color color, {
    Object? filter,
    num minzoom = 0,
    double opacity = 1,
  }) => {
    'id': id,
    'type': 'fill',
    'source': 'openmaptiles',
    'source-layer': from,
    'minzoom': minzoom,
    'filter': ?filter,
    'paint': {'fill-color': _hex(color), 'fill-opacity': opacity},
  };

  Map<String, Object> road(
    String id,
    List<String> classes,
    Color color,
    List<(num, num)> width, {
    num minzoom = 0,
    List<num>? dash,
  }) => {
    'id': id,
    'type': 'line',
    'source': 'openmaptiles',
    'source-layer': 'transportation',
    'minzoom': minzoom,
    'filter': [
      'all',
      _is('class', classes),
      [
        '!=',
        ['get', 'brunnel'],
        'tunnel',
      ],
    ],
    'layout': {
      'line-cap': dash == null ? 'round' : 'butt',
      'line-join': 'round',
    },
    'paint': {
      'line-color': _hex(color),
      'line-width': _grow(width),
      'line-dasharray': ?dash,
    },
  };

  Map<String, Object> label(
    String id,
    String from,
    Color color,
    List<(num, num)> size, {
    Object? filter,
    num minzoom = 0,
    num maxzoom = 24,
    bool bold = false,
    bool alongLine = false,
    double spacing = 0,
    num wrap = 8,
  }) => {
    'id': id,
    'type': 'symbol',
    'source': 'openmaptiles',
    'source-layer': from,
    'minzoom': minzoom,
    'maxzoom': maxzoom,
    'filter': ?filter,
    'layout': {
      'text-field': name,
      'text-font': [bold ? 'Noto Sans Bold' : 'Noto Sans Regular'],
      'text-size': [
        'interpolate',
        ['linear'],
        ['zoom'],
        for (final (z, s) in size) ...[z, s],
      ],
      'text-letter-spacing': spacing,
      'text-max-width': wrap,
      if (alongLine) ...{
        'symbol-placement': 'line',
        'symbol-spacing': 320,
        'text-rotation-alignment': 'map',
      } else
        'symbol-sort-key': [
          'coalesce',
          ['get', 'rank'],
          99,
        ],
    },
    'paint': {
      // A photo has every colour under the names: only white reads on all.
      'text-color': photo == null ? _hex(color) : '#ffffff',
      'text-halo-color': _hex(p.halo),
      'text-halo-width': 1.4,
    },
  };

  const big = ['motorway', 'trunk', 'primary'];
  const middle = ['secondary', 'tertiary'];
  const small = ['minor', 'service', 'busway', 'bus_guideway'];
  const bigWidth = [(9, 0.8), (12, 2.2), (14, 5), (16, 12), (19, 40)];
  const middleWidth = [(11, 0.6), (13, 2), (14, 3.4), (16, 9), (19, 32)];
  const smallWidth = [(13, 0.5), (14, 1.4), (16, 6), (19, 24)];
  List<(num, num)> edge(List<(num, num)> w) => [
    for (final (z, x) in w) (z, x + (z < 13 ? 0.6 : 1.6)),
  ];

  final layers = [
    {
      'id': 'land',
      'type': 'background',
      'paint': {'background-color': _hex(p.land)},
    },
    fill(
      'blocks',
      'landuse',
      p.block,
      filter: _is('class', ['residential', 'suburb', 'neighbourhood']),
    ),
    fill(
      'wild',
      'landcover',
      p.green,
      filter: _is('class', ['wood', 'grass', 'farmland', 'wetland']),
      opacity: 0.7,
    ),
    // The World Heritage area of Quito is a "protected area" too, and the
    // Centro Histórico is anything but a lawn. Real woods come from 'wild'.
    fill(
      'parks',
      'park',
      p.green,
      filter: [
        '!=',
        ['get', 'class'],
        'protected_area',
      ],
    ),
    fill(
      'campus',
      'landuse',
      p.campus,
      filter: _is('class', ['university', 'college', 'school', 'hospital']),
      minzoom: 12,
    ),
    {
      'id': 'relief',
      'type': 'hillshade',
      'source': 'relief',
      'maxzoom': 16,
      'paint': {
        'hillshade-exaggeration': [
          'interpolate',
          ['linear'],
          ['zoom'],
          10,
          p.reliefStrength,
          14,
          p.reliefStrength * 0.6,
          16,
          0,
        ],
        'hillshade-shadow-color': _hex(p.shade),
        'hillshade-highlight-color': _hex(p.light),
        'hillshade-accent-color': _hex(p.shade),
      },
    },
    fill('water', 'water', p.water),
    {
      'id': 'rivers',
      'type': 'line',
      'source': 'openmaptiles',
      'source-layer': 'waterway',
      'minzoom': 12,
      'paint': {
        'line-color': _hex(p.water),
        'line-width': _grow([(12, 0.8), (18, 6)]),
      },
    },
    fill('buildings', 'building', p.building, minzoom: 15),
    road(
      'paths',
      ['path', 'pedestrian', 'track'],
      p.path,
      [(15, 1), (19, 4)],
      minzoom: 15,
      dash: [2, 1.2],
    ),
    road('small-edge', small, p.streetEdge, edge(smallWidth), minzoom: 13.5),
    road('middle-edge', middle, p.streetEdge, edge(middleWidth), minzoom: 11),
    road('big-edge', big, p.avenueEdge, edge(bigWidth), minzoom: 9),
    road('small', small, p.street, smallWidth, minzoom: 13),
    road('middle', middle, p.street, middleWidth, minzoom: 11),
    road('big', big, p.avenue, bigWidth, minzoom: 9),
    label(
      firstLabelLayer,
      'transportation_name',
      p.labelQuiet,
      [(15, 11), (18, 14)],
      filter: _is('class', small),
      minzoom: 15.5,
      alongLine: true,
    ),
    label(
      'names-major',
      'transportation_name',
      p.label,
      [(13, 11), (18, 15)],
      filter: _is('class', [...big, ...middle]),
      minzoom: 13,
      alongLine: true,
    ),
    label(
      'names-parks',
      'poi',
      p.labelGreen,
      [(14, 11), (18, 14)],
      filter: _is('class', ['park', 'garden', 'zoo']),
      minzoom: 14.5,
    ),
    label(
      'names-landmarks',
      'poi',
      p.labelQuiet,
      [(15, 11), (18, 13)],
      filter: _is('class', [
        'college',
        'hospital',
        'stadium',
        'museum',
        'town_hall',
        'library',
      ]),
      minzoom: 15.5,
    ),
    label('names-peaks', 'mountain_peak', p.labelGreen, [
      (10, 11),
      (14, 14),
    ], minzoom: 10),
    label(
      'names-barrios',
      'place',
      p.labelQuiet,
      [(12, 11), (15, 14)],
      filter: _is('class', ['suburb', 'quarter', 'neighbourhood']),
      minzoom: 12,
      maxzoom: 16,
      spacing: 0.02,
    ),
    label(
      'names-towns',
      'place',
      p.label,
      [(8, 12), (13, 17)],
      filter: _is('class', ['city', 'town', 'village']),
      maxzoom: 13,
      bold: true,
    ),
  ];

  return jsonEncode({
    'version': 8,
    'name': 'MuéveteUIO ${dark ? 'noche' : 'día'}',
    // Flat, even light: extruded walls stay a shade of the city, not black.
    'light': {'anchor': 'viewport', 'color': '#ffffff', 'intensity': 0.12},
    'glyphs': 'https://tiles.openfreemap.org/fonts/{fontstack}/{range}.pbf',
    'sources': {
      'openmaptiles': {
        'type': 'vector',
        'url': 'https://tiles.openfreemap.org/planet',
        'attribution': '© OpenStreetMap, OpenFreeMap',
      },
      if (photo != null)
        'photo': photo
      else
        'relief': {
          'type': 'raster-dem',
          'tiles': [
            'https://s3.amazonaws.com/elevation-tiles-prod/terrarium/{z}/{x}/{y}.png',
          ],
          'encoding': 'terrarium',
          'tileSize': 256,
          // Coarse on purpose: relief is a backdrop, and a rider pays for data.
          'maxzoom': 11,
          'attribution': 'Relieve: Mapzen, SRTM',
        },
    },
    'layers': photo == null
        ? layers
        : [
            {'id': 'photo', 'type': 'raster', 'source': 'photo'},
            ...layers.where((l) => l['type'] == 'symbol'),
          ],
  });
}
