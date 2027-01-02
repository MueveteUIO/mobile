import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:maplibre_gl/maplibre_gl.dart' as ml;

import '../../../core/geo/geo.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/mode_ui.dart';
import '../../../data/models/models.dart';
import '../application/map_layers.dart';
import 'home_layers.dart';
import 'map_files.dart';
import 'map_style.dart';
import 'signs.dart';
import 'vector_map.dart';

/// Lines, stops and their names on any map of the app: the home map and the
/// one for picking a point draw the network with the same pieces.

/// What the names the app adds are written with, over each kind of map.
class MapInk {
  const MapInk({required this.name, required this.halo, this.letters = 1});

  /// Like the names of [base] itself.
  factory MapInk.of(
    BuildContext context, {
    MapBaseType base = MapBaseType.predeterminado,
  }) {
    final letters = VectorStyle.lettersOf(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    return switch (base) {
      MapBaseType.predeterminado => MapInk(
        name: (dark ? MapPalette.night : MapPalette.day).label,
        halo: (dark ? MapPalette.night : MapPalette.day).halo,
        letters: letters,
      ),
      MapBaseType.satelite => MapInk(
        name: Colors.white,
        halo: MapPalette.night.halo,
        letters: letters,
      ),
    };
  }

  final Color name;
  final Color halo;

  /// How much this person enlarges the text.
  final double letters;

  /// The widest a name gets before it goes on below, in letters.
  static const wrap = 8.0;
  static const lineHeight = 1.05;

  /// A name next to its mark. It takes the side with room for it, and steps
  /// back when none has any. With an [anchor], it stays on that side.
  ml.SymbolLayerProperties label({
    required double size,
    Object offset = 0.8,
    MapFont font = MapFont.place,
    Object? sortKey,
    Object text = const ['get', 'name'],
    Object? anchor,
  }) => ml.SymbolLayerProperties(
    textField: text,
    textFont: [mapFont(font, files: MapFiles.folder)],
    textSize: size * letters,
    textColor: cssHex(name.toARGB32()),
    textHaloColor: cssHex(halo.toARGB32()),
    textHaloWidth: 1.6,
    textMaxWidth: wrap,
    textLineHeight: lineHeight,
    textAnchor: anchor,
    textVariableAnchor: anchor == null
        ? const ['left', 'right', 'top', 'bottom']
        : null,
    textRadialOffset: offset,
    textJustify: 'auto',
    symbolSortKey: sortKey,
  );
}

/// The mode a stop is drawn as: the one that carries the most people of those
/// that stop there. A Metro station with buses at the door is a Metro station.
TransitMode stopMode(Stop s) => s.modes.isEmpty
    ? TransitMode.busUrbano
    : s.modes.reduce((a, b) => b.index < a.index ? b : a);

/// How far back a stop shows: 0 Metro, 1 trolebus, Ecovía and corridors,
/// 2 the street.
int stopRank(TransitMode m) => switch (m) {
  TransitMode.metro => 0,
  TransitMode.trolebus || TransitMode.ecovia || TransitMode.corredor => 1,
  _ => 2,
};

/// Two platforms of the same station are this close at most, in metres.
const _twins = 250.0;

/// The stops with what the map needs to draw each one.
///
/// Most stations have a platform for each way, with the same name and some
/// metres apart. From afar they are one place, so all but the first are
/// `twin`: they wait until there is room for both.
Map<String, Object> stopFeatures(List<Stop> stops) {
  final seen = <(TransitMode, String), List<Stop>>{};
  final out = <Map<String, Object>>[];
  for (final s in stops) {
    final mode = stopMode(s);
    final same = seen.putIfAbsent((mode, s.name), () => []);
    final twin =
        s.hasName &&
        same.any((o) => GeoUtils.haversine(o.position, s.position) < _twins);
    if (!twin) same.add(s);
    out.add(
      Geo.point(s.position, {
        'm': mode.styleKey,
        'rank': stopRank(mode),
        'twin': twin,
        if (s.approx) 'corner': true,
        if (s.hasName) 'name': s.name,
      }, s.id),
    );
  }
  return Geo.collection(out);
}

/// The signs along [lines]. Each says its name first at its place in [homes]
/// (see [signHomes]), whoever asks for it, so the same sign drawn twice falls
/// on itself. With [stops], those seen from afar go between two of them, not
/// on top.
Map<String, Object> signFeatures(
  Iterable<TransitLine> lines, {
  required Map<String, double> homes,
  Map<String, Stop> stops = const {},
}) {
  final turn = {for (final (i, id) in homes.keys.indexed) id: i};
  return Geo.collection([
    for (final l in lines)
      if (l.hasExplicitShape)
        for (final (at, from) in signSpots(
          l.shape,
          anchor: homes[l.id] ?? 0.5,
          // The names of the street buses are long: half as many.
          base: l.mode.isRapid ? 17 : 18,
          stops: [
            if (l.mode.isRapid)
              for (final id in l.stopIds) ?stops[id]?.position,
          ],
        ))
          Geo.point(at, {
            'icon': signImage(l),
            // The feeders come in with their neighbourhood, and repeat their
            // name once it fills the screen.
            'from': l.mode == TransitMode.alimentador
                ? math.max(from == 0 ? 13 : 14, from)
                : from,
            // Every line says its name once before any says it again.
            'order': from == 0
                ? turn[l.id] ?? homes.length
                : homes.length + 1 + l.mode.index,
            'local': !l.mode.isRapid,
          }, l.id),
  ]);
}

/// Whether the line has its signs on the map at all times. Street buses are
/// too many for that: only those near the rider get them.
bool alwaysSigned(TransitLine l) => l.mode != TransitMode.busUrbano;

/// Loads the signs of [lines] that [loaded] does not have yet.
Future<void> addSignImages(
  ml.MapLibreMapController map,
  Iterable<TransitLine> lines,
  Brightness brightness,
  Set<String> loaded, {
  bool short = false,
}) async {
  await addImages(map, {
    for (final MapEntry(:key, :value) in signsOf(lines, short: short).entries)
      if (loaded.add(key)) key: signPng(value, brightness, short: short),
  });
}

/// The strokes of the lines in [source] (see [homeLines]): cased, and always
/// solid. Several share an avenue, and dashes over dashes read as noise; what
/// tells one from another is its sign. Street buses go apart, see
/// [addBusLines]. Returns the ids of the layers.
Future<List<String>> addLineLayers(
  ml.MapLibreMapController map,
  String source, {
  required Color casing,
  double casingWidth = 2,
  Object? offset,
  String? belowLayerId,
}) async {
  // From the whole city, where the network shows its skeleton, to the
  // neighbourhood, where the lines near the rider matter.
  Object approach(Object far, Object near) => [
    'interpolate',
    ['linear'],
    ['zoom'],
    12,
    far,
    14.5,
    near,
  ];
  final ids = <String>[];
  for (final (id, color, more) in [
    ('$source-casing', cssHex(casing.toARGB32()), casingWidth),
    ('$source-stroke', const ['get', 'color'], 0.0),
  ]) {
    await map.addLineLayer(
      source,
      id,
      ml.LineLayerProperties(
        lineColor: color,
        lineOpacity: approach(const ['get', 'fa'], const ['get', 'a']),
        lineWidth: approach(
          [
            '+',
            const ['get', 'fw'],
            more == 0 ? 0 : 1.5,
          ],
          [
            '+',
            const ['get', 'w'],
            more,
          ],
        ),
        lineOffset: offset,
        lineCap: 'round',
        lineJoin: 'round',
        lineSortKey: const ['get', 'order'],
      ),
      filter: const [
        '!',
        ['get', 'bus'],
      ],
      belowLayerId: belowLayerId,
      enableInteraction: false,
    );
    ids.add(id);
  }
  return ids;
}

/// The street buses of [source], as faint hairlines under the other lines.
Future<void> addBusLines(
  ml.MapLibreMapController map,
  String source, {
  required double minzoom,
}) => map.addLineLayer(
  source,
  '$source-bus',
  const ml.LineLayerProperties(
    lineColor: ['get', 'color'],
    lineOpacity: ['get', 'a'],
    lineWidth: 1.5,
    lineCap: 'round',
    lineJoin: 'round',
  ),
  belowLayerId: '$source-casing',
  minzoom: minzoom,
  filter: const ['get', 'bus'],
  enableInteraction: false,
);

/// Marks and names of `stops` ([stopFeatures]) and the signs of [signSources]
/// ([signFeatures], from the least to the most important).
///
/// The order says who gives way when there is no room for all: a stop always
/// shows, then come the signs, and the names go where the rest leaves space.
Future<({List<String> stops, List<String> signs})> addStopsAndSigns(
  ml.MapLibreMapController map, {
  required MapInk ink,
  required Brightness brightness,
  required Color ring,
  List<String> signSources = const ['signs'],
  bool tappable = true,
}) async {
  final keys = {for (final m in TransitMode.values) m.styleKey};
  final styles = {
    for (final key in keys)
      key: TransitModeStyle.of(key, brightness: brightness),
  };
  await addImages(map, {
    for (final MapEntry(:key, value: s) in styles.entries) ...{
      'dot-$key': _dotPng(s.color, ring),
      'corner-$key': _dotPng(ring, s.color),
      'stop-$key': markerPng(
        icon: s.icon,
        color: s.onColor,
        fill: s.color,
        ring: ring,
        size: 26,
        iconSize: 14,
      ),
    },
  });

  final stops = <String>[], signs = <String>[];
  Object rank(int r) => [
    '==',
    ['get', 'rank'],
    r,
  ];
  // The second platform of a station waits until zoom [z].
  Object once(int z) => [
    'any',
    [
      '!',
      ['get', 'twin'],
    ],
    [
      '>=',
      ['zoom'],
      z,
    ],
  ];

  // From where each rank shows its dot, its pictogram and its name.
  const steps = [
    (rank: 2, dot: 15.0, mark: 17.0, name: 16.5, size: 13.0),
    (rank: 1, dot: 13.0, mark: 15.0, name: 14.5, size: 14.0),
    (rank: 0, dot: 11.0, mark: 12.5, name: 12.5, size: 15.0),
  ];
  await map.addGeoJsonSource('stops', Geo.collection(const []));
  for (final s in steps) {
    final id = 'stops-name-${s.rank}';
    await map.addSymbolLayer(
      'stops',
      id,
      ink.label(
        size: s.size,
        offset: [
          'step',
          ['zoom'],
          0.6,
          s.mark,
          1.1,
        ],
      ),
      minzoom: s.name,
      filter: [
        'all',
        ['has', 'name'],
        rank(s.rank),
        once(17),
      ],
      enableInteraction: tappable,
    );
    stops.add(id);
  }
  // A corner nobody has mapped as a stop is a hollow dot, however near.
  const isCorner = ['has', 'corner'];
  const isStop = ['!', isCorner];
  await map.addSymbolLayer(
    'stops',
    'stops-corner',
    const ml.SymbolLayerProperties(
      iconImage: [
        'concat',
        'corner-',
        ['get', 'm'],
      ],
      iconAllowOverlap: true,
    ),
    minzoom: steps.first.dot,
    filter: isCorner,
    enableInteraction: tappable,
  );
  stops.add('stops-corner');
  for (final s in steps) {
    final id = 'stops-dot-${s.rank}';
    await map.addSymbolLayer(
      'stops',
      id,
      const ml.SymbolLayerProperties(
        iconImage: [
          'concat',
          'dot-',
          ['get', 'm'],
        ],
        iconAllowOverlap: true,
      ),
      minzoom: s.dot,
      maxzoom: s.mark,
      filter: ['all', isStop, rank(s.rank), if (s.rank < 2) once(16)],
      enableInteraction: tappable,
    );
    stops.add(id);
  }

  for (final source in signSources) {
    await map.addGeoJsonSource(source, Geo.collection(const []));
    // Neighbourhood lines are many: their signs wait for the neighbourhood,
    // and keep more room around them.
    for (final local in const [true, false]) {
      final id = local ? '$source-local' : source;
      await map.addSymbolLayer(
        source,
        id,
        ml.SymbolLayerProperties(
          iconImage: const ['get', 'icon'],
          iconSize: ink.letters,
          // From afar the great lines run side by side: with less room asked
          // for, more of them get to say their name.
          iconPadding: local
              ? 20
              : const [
                  'step',
                  ['zoom'],
                  2,
                  13,
                  8,
                ],
          symbolSortKey: const ['get', 'order'],
        ),
        minzoom: local ? 12 : null,
        filter: [
          'all',
          const [
            '<=',
            ['get', 'from'],
            ['zoom'],
          ],
          local
              ? const ['get', 'local']
              : const [
                  '!',
                  ['get', 'local'],
                ],
        ],
        enableInteraction: tappable,
      );
      signs.add(id);
    }
  }

  for (final s in steps) {
    final id = 'stops-mark-${s.rank}';
    await map.addSymbolLayer(
      'stops',
      id,
      ml.SymbolLayerProperties(
        iconImage: const [
          'concat',
          'stop-',
          ['get', 'm'],
        ],
        iconSize: ink.letters,
        iconAllowOverlap: true,
      ),
      minzoom: s.mark,
      filter: ['all', isStop, rank(s.rank), if (s.rank < 2) once(16)],
      enableInteraction: tappable,
    );
    stops.add(id);
  }
  return (stops: stops, signs: signs);
}

/// A stop from afar: a dot in the colour of its mode with a clear edge.
Future<Uint8List> _dotPng(Color color, Color ring) async {
  const size = 13.0;
  const center = Offset(size / 2, size / 2);
  final rec = ui.PictureRecorder();
  Canvas(rec)
    ..scale(imageScale)
    ..drawCircle(center, size / 2 - 0.5, Paint()..color = ring)
    ..drawCircle(center, size / 2 - 2.5, Paint()..color = color);
  final px = (size * imageScale).ceil();
  final image = await rec.endRecording().toImage(px, px);
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  return data!.buffer.asUint8List();
}
