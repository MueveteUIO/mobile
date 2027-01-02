import 'dart:convert';

import 'package:flutter/material.dart' show Color;

/// The basemap of MuéveteUIO: whitewashed blocks, andesite streets, by day
/// the sun on the main avenues, and the green of Pichincha and the ravines, over
/// real relief.
///
/// Built here instead of downloaded, so the map opens with its own background
/// at once (never black), looks the same in every screen and can be tested.
///
/// Its data travels with the app (`MapFiles`): the streets of OpenStreetMap in
/// the OpenMapTiles schema, the neighbourhoods and landmarks the search knows,
/// the height of the ground and the app's own letters and pictograms. Without
/// those files it draws the map of OpenFreeMap, which has the same layers, over
/// the public Terrain Tiles on AWS.
class MapPalette {
  const MapPalette({
    required this.land,
    required this.block,
    required this.city,
    required this.works,
    required this.field,
    required this.green,
    required this.lawn,
    required this.rock,
    required this.snow,
    required this.plaza,
    required this.water,
    required this.stream,
    required this.campus,
    required this.building,
    required this.landmark,
    required this.street,
    required this.streetEdge,
    required this.avenue,
    required this.avenueEdge,
    required this.path,
    required this.label,
    required this.labelQuiet,
    required this.labelGreen,
    required this.labelWater,
    required this.health,
    required this.learning,
    required this.shopping,
    required this.halo,
    required this.shade,
    required this.light,
    required this.reliefStrength,
  });

  final Color land, block, city, works, field, green, lawn, rock, snow, plaza;
  final Color water, stream, campus, building, landmark;
  final Color street, streetEdge, avenue, avenueEdge, path;
  final Color label, labelQuiet, labelGreen, labelWater;
  final Color health, learning, shopping;
  final Color halo, shade, light;
  final double reliefStrength;

  static const day = MapPalette(
    land: Color(0xFFEDEFF3),
    block: Color(0xFFF3F4F7),
    city: Color(0xFFFCFCFE),
    works: Color(0xFFE6E8EE),
    field: Color(0xFFE2EADB),
    green: Color(0xFFCFE2CC),
    lawn: Color(0xFFBEDABB),
    rock: Color(0xFFDFDEDC),
    snow: Color(0xFFFFFFFF),
    plaza: Color(0xFFF7EFDA),
    water: Color(0xFFB9D2EC),
    stream: Color(0xFFA3C3E6),
    campus: Color(0xFFE3E7F3),
    building: Color(0xFFE0E4EB),
    landmark: Color(0xFFC8D3EC),
    street: Color(0xFFFFFFFF),
    streetEdge: Color(0xFFD5DAE3),
    avenue: Color(0xFFFFEDBD),
    avenueEdge: Color(0xFFE5CE8E),
    path: Color(0xFFC2C8D3),
    label: Color(0xFF3A3F49), // 9.2:1 on land
    labelQuiet: Color(0xFF5B616D), // 5.4:1 on land
    labelGreen: Color(0xFF2F5E36), // 5.6:1 on green
    labelWater: Color(0xFF28548A), // 4.9:1 on water
    health: Color(0xFF0B6B66), // 5.4:1 on land
    learning: Color(0xFF1C4396), // 7.9:1 on land
    shopping: Color(0xFF7A5800), // 5.6:1 on land
    halo: Color(0xFFFFFFFF),
    shade: Color(0xFF4A5468),
    light: Color(0xFFFFFFFF),
    reliefStrength: 0.32,
  );

  static const night = MapPalette(
    land: Color(0xFF14171E),
    block: Color(0xFF181C24),
    city: Color(0xFF222734),
    works: Color(0xFF1B1F28),
    field: Color(0xFF17201C),
    green: Color(0xFF1B2C22),
    lawn: Color(0xFF21382A),
    rock: Color(0xFF21242C),
    snow: Color(0xFF3A4150),
    plaza: Color(0xFF2A2720),
    water: Color(0xFF16283F),
    stream: Color(0xFF1F3A5A),
    campus: Color(0xFF1D2331),
    building: Color(0xFF21252F),
    landmark: Color(0xFF2B3653),
    street: Color(0xFF2C313C),
    streetEdge: Color(0xFF0F1218),
    // Gray, not gold: at night a golden avenue looks like the line of a bus.
    avenue: Color(0xFF3D4454),
    avenueEdge: Color(0xFF0F1218),
    path: Color(0xFF353B47),
    label: Color(0xFFD5D8E0), // 12.6:1 on land
    labelQuiet: Color(0xFFA3A8B4), // 7.5:1 on land
    labelGreen: Color(0xFF9CC4A3), // 7.6:1 on green
    labelWater: Color(0xFF8FB4E0), // 6.9:1 on water
    health: Color(0xFF7CCBC5),
    learning: Color(0xFFB3C5FF),
    shopping: Color(0xFFF0C667),
    halo: Color(0xFF12151C),
    shade: Color(0xFF000000),
    light: Color(0xFF3B4252),
    reliefStrength: 0.45,
  );
}

/// First layer that must stay above the transit lines: street names read over
/// a route, not under it.
const firstLabelLayer = 'names-rivers';

/// First layer of the names of the streets.
const streetNames = 'names-minor';

/// The source with the streets, buildings and names.
const citySource = 'city';

/// The letters of the map: the app's own typefaces, or the nearest ones that
/// OpenFreeMap serves when [files] could not be unpacked.
String mapFont(MapFont font, {required String? files}) => files == null
    ? (font.bold ? 'Noto Sans Bold' : 'Noto Sans Regular')
    : font.file;

/// Who writes what on the map, like on the screens: Barlow Condensed for
/// streets and neighbourhoods, Atkinson for what has to be read letter by
/// letter.
enum MapFont {
  street('BarlowCondensed-Medium', bold: false),
  place('BarlowCondensed-SemiBold', bold: true),
  text('AtkinsonHyperlegible-Regular', bold: false),
  strong('AtkinsonHyperlegible-Bold', bold: true);

  const MapFont(this.file, {required this.bold});

  final String file;
  final bool bold;
}

/// Where each letter is. `glyphs` of any style of the app.
String mapGlyphs({required String? files}) => files == null
    ? 'https://tiles.openfreemap.org/fonts/{fontstack}/{range}.pbf'
    : 'file://$files/letras/{fontstack}/{range}.pbf';

/// Where the pictograms are. `sprite` of any style of the app.
String? mapSprite({required String? files}) =>
    files == null ? null : 'file://$files/signos';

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

/// The style as MapLibre JSON. [files] is where the map was unpacked;
/// [letters], how much the person has enlarged the text of the phone.
///
/// The last names have the first pick of the room. Those are the ones of the
/// city, or with [streetsFirst] the ones of its streets: on a route one looks
/// for the street more than for what is on it.
String mapStyle({
  required bool dark,
  String? files,
  double letters = 1,
  bool streetsFirst = false,
}) => _style(
  dark: dark,
  files: files,
  letters: letters,
  streetsFirst: streetsFirst,
);

/// Aerial photo with the app's own names over it. One layer of images: the
/// provider's own names would be two more, three times the download and the
/// drawing, and blurred on a phone screen. Under it go the streets of the app,
/// which are what shows until the photo comes, or when it cannot.
String satelliteStyle({
  required String tiles,
  required int maxzoom,
  String? files,
  double letters = 1,
}) => _style(
  // Light names with a dark edge, which read over any photo.
  dark: true,
  files: files,
  letters: letters,
  photo: {
    'type': 'raster',
    'tiles': [tiles],
    'tileSize': 256,
    'maxzoom': maxzoom,
  },
);

String _style({
  required bool dark,
  required String? files,
  required double letters,
  bool streetsFirst = false,
  Map<String, Object>? photo,
}) {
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
    Object opacity = 1,
    Object? paint,
  }) => {
    'id': id,
    'type': 'fill',
    'source': citySource,
    'source-layer': from,
    'minzoom': minzoom,
    'filter': ?filter,
    'paint': {'fill-color': paint ?? _hex(color), 'fill-opacity': opacity},
  };

  Map<String, Object> road(
    String id,
    List<String> classes,
    Color color,
    List<(num, num)> width, {
    num minzoom = 0,
    List<num>? dash,
    bool tunnel = false,
  }) => {
    'id': id,
    'type': 'line',
    'source': citySource,
    'source-layer': 'transportation',
    'minzoom': minzoom,
    'filter': [
      'all',
      _is('class', classes),
      [
        tunnel ? '==' : '!=',
        ['get', 'brunnel'],
        'tunnel',
      ],
    ],
    'layout': {
      'line-cap': dash == null && !tunnel ? 'round' : 'butt',
      'line-join': 'round',
    },
    'paint': {
      'line-color': _hex(color),
      'line-width': _grow(width),
      'line-dasharray': ?dash,
      if (tunnel) 'line-opacity': 0.45,
    },
  };

  Map<String, Object> label(
    String id,
    String from,
    Color color,
    List<(num, num)> size, {
    required MapFont font,
    Object? filter,
    num minzoom = 0,
    num maxzoom = 24,
    bool alongLine = false,
    double spacing = 0,
    num wrap = 8,
    Object? text,
    Object? paint,
    // What the pictogram is: a name of `signos`, or how to find it.
    Object? sign,
  }) => {
    'id': id,
    'type': 'symbol',
    'source': citySource,
    'source-layer': from,
    'minzoom': minzoom,
    'maxzoom': maxzoom,
    'filter': ?filter,
    'layout': {
      'text-field': text ?? name,
      'text-font': [mapFont(font, files: files)],
      'text-size': [
        'interpolate',
        ['linear'],
        ['zoom'],
        for (final (z, s) in size) ...[z, s * letters],
      ],
      'text-letter-spacing': spacing,
      'text-max-width': wrap,
      if (alongLine) ...{
        'symbol-placement': 'line',
        'symbol-spacing': 320,
        'text-rotation-alignment': 'map',
      } else ...{
        'symbol-sort-key': [
          'coalesce',
          ['get', 'rank'],
          99,
        ],
        'text-padding': 4,
      },
      if (sign != null && files != null) ...{
        'icon-image': sign,
        'icon-size': letters,
        // The name goes where there is room around its pictogram.
        'text-variable-anchor': ['top', 'left', 'right', 'bottom'],
        'text-radial-offset': 0.8,
        'text-justify': 'auto',
      },
    },
    'paint': {
      // A photo has every colour under the names: only white reads on all.
      'text-color': photo == null ? paint ?? _hex(color) : '#ffffff',
      'text-halo-color': _hex(p.halo),
      'text-halo-width': 1.4,
      if (sign != null && files != null) ...{
        'icon-color': photo == null ? paint ?? _hex(color) : '#ffffff',
        'icon-halo-color': _hex(p.halo),
        'icon-halo-width': 1.4,
      },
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

  // More places as the camera comes closer, the best known first.
  final known = [
    '<=',
    [
      'coalesce',
      ['get', 'rank'],
      99,
    ],
    [
      'step',
      ['zoom'],
      2,
      ...[13, 12],
      ...[14, 20],
      ...[15, 34],
      ...[16, 45],
      ...[17, 1000],
    ],
  ];

  final streets = [
    label(
      streetNames,
      'transportation_name',
      p.labelQuiet,
      [(15, 12), (18, 16)],
      font: MapFont.street,
      filter: _is('class', small),
      minzoom: 15,
      alongLine: true,
    ),
    label(
      'names-major',
      'transportation_name',
      p.label,
      [(13, 12), (18, 17)],
      font: MapFont.street,
      filter: _is('class', [...big, ...middle]),
      minzoom: 13,
      alongLine: true,
    ),
  ];

  final layers = [
    {
      'id': 'land',
      'type': 'background',
      'paint': {'background-color': _hex(p.land)},
    },
    fill(
      'fields',
      'landcover',
      p.field,
      filter: _is('class', ['farmland', 'scrub', 'grass']),
    ),
    fill(
      'blocks',
      'landuse',
      p.block,
      // 'city' is ours; the rest, what an online map has instead.
      filter: _is('class', [
        'city',
        ...['residential', 'suburb', 'neighbourhood'],
      ]),
      // Where the city ends is the first thing to see on the whole map.
      paint: [
        'interpolate',
        ['linear'],
        ['zoom'],
        ...[11, _hex(p.city)],
        ...[13.5, _hex(p.block)],
      ],
    ),
    fill(
      'works',
      'landuse',
      p.works,
      filter: _is('class', ['industrial', 'commercial', 'military', 'quarry']),
      minzoom: 12,
    ),
    fill(
      'wild',
      'landcover',
      p.green,
      filter: _is('class', ['wood', 'wetland']),
      opacity: 0.8,
    ),
    fill('rock', 'landcover', p.rock, filter: _is('class', ['rock', 'sand'])),
    fill('snow', 'landcover', p.snow, filter: _is('class', ['ice'])),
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
      'graves',
      'landuse',
      p.field,
      filter: _is('class', ['cemetery']),
      minzoom: 12,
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
          // From afar the slopes pile up and bury the city.
          ...[9, p.reliefStrength * 0.35],
          ...[11, p.reliefStrength * 0.55],
          ...[13, p.reliefStrength],
          ...[14.5, p.reliefStrength * 0.6],
          ...[16, 0],
        ],
        'hillshade-shadow-color': _hex(p.shade),
        'hillshade-highlight-color': _hex(p.light),
        'hillshade-accent-color': _hex(p.shade),
      },
    },
    fill(
      'courts',
      'landuse',
      p.lawn,
      filter: _is('class', ['pitch', 'stadium']),
      minzoom: 13,
    ),
    fill(
      'squares',
      'landuse',
      p.plaza,
      filter: _is('class', ['plaza']),
      minzoom: 14,
    ),
    fill('water', 'water', p.water),
    {
      'id': 'streams',
      'type': 'line',
      'source': citySource,
      'source-layer': 'waterway',
      'minzoom': 13,
      'filter': _is('class', ['stream', 'canal', 'ditch', 'drain']),
      'layout': {'line-cap': 'round', 'line-join': 'round'},
      'paint': {
        'line-color': _hex(p.stream),
        'line-width': _grow([(13, 0.6), (18, 4)]),
      },
    },
    {
      'id': 'rivers',
      'type': 'line',
      'source': citySource,
      'source-layer': 'waterway',
      'minzoom': 9,
      'filter': _is('class', ['river']),
      'layout': {'line-cap': 'round', 'line-join': 'round'},
      'paint': {
        'line-color': _hex(p.stream),
        'line-width': _grow([(9, 0.6), (13, 1.6), (18, 9)]),
      },
    },
    fill(
      'apron',
      'aeroway',
      p.works,
      filter: _is('class', ['apron']),
      minzoom: 12,
    ),
    {
      'id': 'runways',
      'type': 'line',
      'source': citySource,
      'source-layer': 'aeroway',
      'minzoom': 10,
      'filter': _is('class', ['runway', 'taxiway']),
      'paint': {
        'line-color': _hex(p.path),
        'line-width': [
          'interpolate',
          ['exponential', 1.5],
          ['zoom'],
          for (final (z, runway, taxiway) in const [
            (10, 1, 0.3),
            (14, 12, 4),
            (18, 120, 40),
          ]) ...[
            z,
            [
              'match',
              ['get', 'class'],
              'runway',
              runway,
              taxiway,
            ],
          ],
        ],
      },
    },
    fill(
      'buildings',
      'building',
      p.building,
      minzoom: 14.5,
      opacity: [
        'interpolate',
        ['linear'],
        ['zoom'],
        14.5,
        0,
        15.5,
        1,
      ],
      // The ones people find their way by stand out.
      paint: [
        'case',
        ['has', 'landmark'],
        _hex(p.landmark),
        _hex(p.building),
      ],
    ),
    for (final (id, classes, color, width, minzoom) in [
      ('small-under', small, p.streetEdge, smallWidth, 14),
      ('middle-under', middle, p.streetEdge, middleWidth, 12),
      ('big-under', big, p.avenueEdge, bigWidth, 11),
    ])
      road(id, classes, color, width, minzoom: minzoom, tunnel: true),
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
      'water_name',
      p.labelWater,
      [(13, 11), (17, 14)],
      font: MapFont.text,
      minzoom: 13,
      alongLine: true,
    ),
    if (!streetsFirst) ...streets,
    label(
      'names-landmarks',
      'poi',
      p.labelQuiet,
      [(12, 11), (18, 13)],
      font: MapFont.text,
      filter: ['all', _is('class', _landmarks), known],
      minzoom: 12,
      sign: ['get', 'class'],
      paint: [
        'match',
        ['get', 'class'],
        ['hospital', 'clinic'],
        _hex(p.health),
        ['college', 'school', 'library'],
        _hex(p.learning),
        ['mall', 'market'],
        _hex(p.shopping),
        ['park', 'garden', 'zoo', 'stadium'],
        _hex(p.labelGreen),
        _hex(p.labelQuiet),
      ],
    ),
    label(
      'names-peaks',
      'mountain_peak',
      p.labelGreen,
      [(10, 11), (14, 13)],
      font: MapFont.text,
      minzoom: 10,
      sign: 'peak',
      text: [
        'case',
        ['has', 'ele'],
        [
          'concat',
          name,
          '\n',
          [
            'to-string',
            ['get', 'ele'],
          ],
          ' m',
        ],
        name,
      ],
    ),
    label(
      'names-estates',
      'place',
      p.labelQuiet,
      [(15, 12), (17, 14)],
      font: MapFont.street,
      filter: _is('class', ['estate', 'neighbourhood']),
      minzoom: 15,
      maxzoom: 17,
      spacing: 0.02,
    ),
    label(
      'names-barrios',
      'place',
      p.labelQuiet,
      [(12, 12), (15, 16)],
      font: MapFont.place,
      filter: _is('class', ['quarter']),
      minzoom: 12.5,
      maxzoom: 16.5,
      spacing: 0.02,
    ),
    label(
      'names-sectors',
      'place',
      p.label,
      [(11, 12), (15, 18)],
      font: MapFont.place,
      filter: _is('class', ['suburb']),
      minzoom: 11,
      maxzoom: 16,
      spacing: 0.02,
    ),
    label(
      'names-towns',
      'place',
      p.label,
      [(8, 13), (13, 20)],
      font: MapFont.place,
      filter: _is('class', ['town', 'village']),
      maxzoom: 14,
      spacing: 0.01,
    ),
    // Inside the city its name says nothing.
    label(
      'names-city',
      'place',
      p.label,
      [(8, 20), (12, 30)],
      font: MapFont.place,
      filter: _is('class', ['city']),
      maxzoom: 12.5,
      spacing: 0.01,
    ),
    if (streetsFirst) ...streets,
  ];

  return jsonEncode({
    'version': 8,
    'name': 'MuéveteUIO ${dark ? 'noche' : 'día'}',
    // Flat, even light: extruded walls stay a shade of the city, not black.
    'light': {'anchor': 'viewport', 'color': '#ffffff', 'intensity': 0.12},
    'glyphs': mapGlyphs(files: files),
    'sprite': ?mapSprite(files: files),
    'sources': {
      citySource: {
        'type': 'vector',
        'url': files == null
            ? 'https://tiles.openfreemap.org/planet'
            : 'pmtiles://file://$files/map_uio.pmtiles',
      },
      if (photo != null)
        'photo': photo
      else
        'relief': {
          'type': 'raster-dem',
          'encoding': 'terrarium',
          'tileSize': 256,
          if (files != null)
            'url': 'pmtiles://file://$files/relief_uio.pmtiles'
          else ...{
            'tiles': [
              'https://s3.amazonaws.com/elevation-tiles-prod/terrarium/{z}/{x}/{y}.png',
            ],
            // Coarse on purpose: relief is a backdrop, and a rider pays for data.
            'maxzoom': 11,
          },
        },
    },
    'layers': photo == null
        ? layers
        : [
            ...layers.where(
              (l) =>
                  l['type'] != 'symbol' &&
                  l['source'] != 'relief' &&
                  l['source-layer'] != 'building',
            ),
            {'id': 'photo', 'type': 'raster', 'source': 'photo'},
            ...layers.where((l) => l['type'] == 'symbol'),
          ],
  });
}

/// The places people find their way by. Those of the map that travels with the
/// app have a pictogram each, under the same name.
const _landmarks = [
  'airport',
  'attraction',
  'church',
  'clinic',
  'college',
  'embassy',
  'garden',
  'hospital',
  'library',
  'mall',
  'market',
  'museum',
  'park',
  'plaza',
  'school',
  'stadium',
  'terminal',
  'theatre',
  'town_hall',
  'viewpoint',
  'zoo',
];
