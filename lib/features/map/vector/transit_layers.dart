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
      // Relief and transport come drawn in light colours, day and night.
      _ => MapInk(
        name: MapPalette.day.label,
        halo: MapPalette.day.halo,
        letters: letters,
      ),
    };
  }

  final Color name;
  final Color halo;

  /// How much this person enlarges the text.
  final double letters;

  /// A name next to its mark. It takes the side with room for it, and steps
  /// back when none has any.
  ml.SymbolLayerProperties label({
    required double size,
    Object offset = 0.8,
    MapFont font = MapFont.place,
    Object? sortKey,
  }) => ml.SymbolLayerProperties(
    textField: const ['get', 'name'],
    textFont: [mapFont(font, files: MapFiles.folder)],
    textSize: size * letters,
    textColor: cssHex(name.toARGB32()),
    textHaloColor: cssHex(halo.toARGB32()),
    textHaloWidth: 1.6,
    textMaxWidth: 8,
    textLineHeight: 1.05,
    textVariableAnchor: const ['left', 'right', 'top', 'bottom'],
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
        if (s.hasName) 'name': s.name,
      }, s.id),
    );
  }
  return Geo.collection(out);
}

/// The signs along [lines]. The ones with an [anchors] entry keep their place
/// whoever asks for them, so the same sign drawn twice falls on itself.
Map<String, Object> signFeatures(
  Iterable<TransitLine> lines, {
  required Map<String, double> anchors,
}) => Geo.collection([
  for (final l in lines)
    if (l.hasExplicitShape)
      for (final (at, from) in signSpots(l.shape, anchor: anchors[l.id] ?? 0.5))
        Geo.point(at, {
          'icon': signImage(l),
          'from': from,
          'order': l.mode.index,
          'feeder': l.mode == TransitMode.alimentador,
        }, l.id),
]);

/// Whether the line has its signs on the map at all times. Street buses are
/// too many for that: only those near the rider get them.
bool alwaysSigned(TransitLine l) =>
    l.mode.isRapid || l.mode == TransitMode.alimentador;

/// Loads the signs of [lines] that [loaded] does not have yet.
Future<void> addSignImages(
  ml.MapLibreMapController map,
  Iterable<TransitLine> lines,
  Brightness brightness,
  Set<String> loaded,
) async {
  for (final MapEntry(:key, :value) in signsOf(lines).entries) {
    if (!loaded.add(key)) continue;
    await map.addImage(
      key,
      await signPng(value, brightness),
      false,
      imageScale,
    );
  }
}

/// The strokes of the lines in [source] (see [homeLines]): cased, one layer
/// per dash pattern, which MapLibre cannot vary from line to line. Street
/// buses go apart, see [addBusLines]. Returns the ids of the layers.
Future<List<String>> addLineLayers(
  ml.MapLibreMapController map,
  String source, {
  required Brightness brightness,
  required Color casing,
  double casingWidth = 2,
  String? belowLayerId,
}) async {
  const notBus = [
    '!',
    ['get', 'bus'],
  ];
  await map.addLineLayer(
    source,
    '$source-casing',
    ml.LineLayerProperties(
      lineColor: cssHex(casing.toARGB32()),
      lineOpacity: const ['get', 'a'],
      lineWidth: [
        '+',
        ['get', 'w'],
        casingWidth,
      ],
      lineCap: 'round',
      lineJoin: 'round',
    ),
    filter: notBus,
    belowLayerId: belowLayerId,
    enableInteraction: false,
  );
  final ids = ['$source-casing'];
  final groups = <String, double>{};
  for (final m in TransitMode.values) {
    final s = TransitModeStyle.of(m.styleKey, brightness: brightness);
    groups.putIfAbsent(dashGroup(s), () => s.strokeWidth);
  }
  for (final MapEntry(key: g, value: w) in groups.entries) {
    await map.addLineLayer(
      source,
      '$source-$g',
      ml.LineLayerProperties(
        lineColor: const ['get', 'color'],
        lineOpacity: const ['get', 'a'],
        lineWidth: const ['get', 'w'],
        lineCap: 'round',
        lineJoin: 'round',
        lineDasharray: dashArray(g, w),
      ),
      filter: [
        'all',
        notBus,
        [
          '==',
          ['get', 'g'],
          g,
        ],
      ],
      belowLayerId: belowLayerId,
      enableInteraction: false,
    );
    ids.add('$source-$g');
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
  for (final key in keys) {
    final s = TransitModeStyle.of(key, brightness: brightness);
    await map.addImage(
      'dot-$key',
      await _dotPng(s.color, ring),
      false,
      imageScale,
    );
    await map.addImage(
      'stop-$key',
      await markerPng(
        icon: s.icon,
        color: s.onColor,
        fill: s.color,
        ring: ring,
        size: 26,
        iconSize: 14,
      ),
      false,
      imageScale,
    );
  }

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
    (rank: 0, dot: null, mark: 11.5, name: 12.5, size: 15.0),
  ];
  await map.addGeoJsonSource('stops', Geo.collection(const []));
  for (final s in steps) {
    final id = 'stops-name-${s.rank}';
    await map.addSymbolLayer(
      'stops',
      id,
      ink.label(
        size: s.size,
        offset: s.dot == null
            ? 1.05
            : [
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
  for (final s in steps) {
    if (s.dot == null) continue;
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
      filter: ['all', rank(s.rank), if (s.rank < 2) once(16)],
      enableInteraction: tappable,
    );
    stops.add(id);
  }

  for (final source in signSources) {
    await map.addGeoJsonSource(source, Geo.collection(const []));
    for (final feeders in const [true, false]) {
      final id = feeders ? '$source-feeders' : source;
      await map.addSymbolLayer(
        source,
        id,
        ml.SymbolLayerProperties(
          iconImage: const ['get', 'icon'],
          iconSize: ink.letters,
          iconPadding: 10,
          symbolSortKey: const ['get', 'order'],
        ),
        minzoom: feeders ? 13.5 : null,
        filter: [
          'all',
          const [
            '<=',
            ['get', 'from'],
            ['zoom'],
          ],
          feeders
              ? const ['get', 'feeder']
              : const [
                  '!',
                  ['get', 'feeder'],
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
      filter: ['all', rank(s.rank), if (s.rank < 2) once(16)],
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
