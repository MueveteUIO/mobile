import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/mode_ui.dart';
import '../../../data/models/models.dart';
import '../application/map_layers.dart';
import '../presentation/widgets/map_layers.dart' show smoothShape;
import '../traffic/road_network.dart';
import '../traffic/traffic_model.dart';
import '../widgets/map_credits.dart';
import '../widgets/uio_map.dart';
import 'map_files.dart';
import 'map_style.dart';
import 'vector_map.dart';

/// What the home map draws on the vector engine, as GeoJSON over the
/// app's own types. Pure (no map engine), so it is unit-tested on the host;
/// the widget only uploads these collections and styles them.

/// Style for [base]: the app's vector basemap for the normal map, the same
/// names over the photo for satellite, and a raster style for relief and
/// transport.
String homeStyle(MapBaseType base, {required bool dark, double letters = 1}) {
  if (base == MapBaseType.predeterminado) {
    return VectorStyle.make(dark: dark, letters: letters);
  }
  final t = base.tileStyle(dark ? Brightness.dark : Brightness.light);
  return base == MapBaseType.satelite
      ? satelliteStyle(
          tiles: t.urlTemplate,
          maxzoom: t.maxNativeZoom,
          files: MapFiles.folder,
          letters: letters,
        )
      : rasterStyle(t);
}

/// Who to credit for what [homeStyle] draws.
List<MapCredit> homeCredits(MapBaseType base, {bool liveTraffic = false}) => [
  ...switch (base) {
    MapBaseType.predeterminado => MapSource.streets,
    MapBaseType.satelite => [
      MapSource.esri,
      MapSource.poweredByEsri,
      ...MapSource.names,
    ],
    _ => base.tileStyle(Brightness.light).credits,
  },
  if (liveTraffic) MapSource.tomTom,
];

/// MapLibre style JSON with [t]'s tiles.
String rasterStyle(UioTileStyle t) {
  return jsonEncode({
    'version': 8,
    // Of the labels the app adds (how many reports there are).
    'glyphs': mapGlyphs(files: MapFiles.folder),
    'sources': {
      'raster': {
        'type': 'raster',
        'tiles': [t.urlTemplate],
        'tileSize': 256,
        'maxzoom': t.maxNativeZoom,
      },
    },
    'layers': [
      {'id': 'raster', 'type': 'raster', 'source': 'raster'},
    ],
  });
}

/// Whether [style] has the app's street names, for the routes to go under.
bool hasOwnLabels(String style) => style.contains('"$firstLabelLayer"');

bool _isBus(TransitLine l) =>
    l.mode == TransitMode.busUrbano || l.mode == TransitMode.interparroquial;

/// Dash group of a mode style: `solid`, `dot`, or `dash` followed by the
/// pattern. MapLibre cannot vary dashes per feature, so each group gets
/// its own layer.
String dashGroup(TransitModeStyle s) {
  if (s.dotted) return 'dot';
  final d = s.dashPattern;
  if (d == null || d.isEmpty) return 'solid';
  return 'dash${d.join('_')}';
}

/// [dashGroup] as a MapLibre `line-dasharray` (units of line width).
List<double>? dashArray(String group, double width) {
  if (group == 'solid') return null;
  if (group == 'dot') return const [0.1, 2];
  return [
    for (final v in group.substring(4).split('_'))
      double.parse(v) / math.max(1, width),
  ];
}

/// The home network, styled like the raster map: rapid transit cased and
/// at full color, street buses as faint hairlines. [faded] steps it back
/// behind the lines near the rider ([nearLines]).
///
/// Every shape in the city: it goes to the map once, not with each pan.
Map<String, Object> homeLines(
  List<TransitLine> lines, {
  required Brightness brightness,
  bool faded = false,
}) => Geo.collection([
  for (final l in lines)
    // Stops joined with straight strokes would cross parks and campuses.
    if (l.hasExplicitShape)
      if (TransitModeStyle.of(l.mode.styleKey, brightness: brightness)
          case final s)
        ?Geo.line(smoothShape(l.shape), {
          'color': cssHex(s.color.toARGB32()),
          'w': _isBus(l) ? 1.5 : math.max(3, s.strokeWidth - 2),
          'a': _isBus(l) ? (faded ? 0.25 : 0.35) : (faded ? 0.45 : 0.75),
          'bus': _isBus(l),
          'g': dashGroup(s),
        }),
]);

/// The lines that stop near the rider ([ids]), drawn strong over the rest.
Map<String, Object> nearLines(
  List<TransitLine> lines,
  Set<String> ids, {
  required Brightness brightness,
}) => Geo.collection([
  for (final l in lines)
    if (l.hasExplicitShape && ids.contains(l.id))
      if (TransitModeStyle.of(l.mode.styleKey, brightness: brightness)
          case final s)
        // The stop near the rider may be on the way back only.
        for (final path in [l.shape, if (l.hasOwnReturn) l.returnShape])
          ?Geo.line(smoothShape(path), {
            'color': cssHex(s.color.toARGB32()),
            'w': s.strokeWidth,
            'a': 1,
            'bus': false,
            'g': dashGroup(s),
          }),
]);

/// Distinct dash groups in [lines] (one line layer each).
Set<String> dashGroups(List<TransitLine> lines, Brightness brightness) => {
  for (final l in lines)
    dashGroup(TransitModeStyle.of(l.mode.styleKey, brightness: brightness)),
};

/// Road class rank: 0 expressway, 1 primary avenue, 2 other main road.
int roadRank(RoadClass c) => switch (c) {
  RoadClass.trunk => 0,
  RoadClass.primary => 1,
  _ => 2,
};

/// Estimated traffic as colored roads. Free flow is a quiet stroke on the
/// big avenues only; jams sort on top at junctions.
Map<String, Object> trafficLines(TrafficSnapshot snap, Brightness b) {
  final out = <Map<String, Object>>[];
  for (final s in snap.network.segments) {
    final l = snap.levelOf(s.id);
    final rank = roadRank(s.roadClass);
    final free = l == TrafficLevel.fluido;
    if (free && rank == 2) continue;
    final f = Geo.line(s.points, {
      'color': cssHex(l.color(b).toARGB32()),
      'free': free,
      'rank': rank,
      'lvl': l.index,
    });
    if (f != null) out.add(f);
  }
  return Geo.collection(out);
}

/// Stops with their mode color; `station` ones (any mode but street
/// buses) show from zoom 14, the rest at street level.
Map<String, Object> homeStops(
  List<Stop> stops, {
  required Brightness brightness,
  required Color fallback,
}) => Geo.collection([
  for (final s in stops)
    Geo.point(s.position, {
      'color': cssHex(
        (s.modes.isEmpty
                ? fallback
                : TransitModeStyle.of(
                    s.modes.first.styleKey,
                    brightness: brightness,
                  ).color)
            .toARGB32(),
      ),
      'station': s.modes.any(
        (m) => m != TransitMode.busUrbano && m != TransitMode.interparroquial,
      ),
    }, s.id),
]);

/// Community reports: one marker image per type, weight for the heat.
Map<String, Object> homeReports(List<UserReport> reports) => Geo.collection([
  for (final r in reports)
    Geo.point(r.position, {'icon': reportIcon(r.type)}, r.id),
]);

/// Style image name of a report type's marker.
String reportIcon(ReportType t) => 'report-${t.name}';

/// Ground the rider may be on, given the receiver's error in metres.
/// Empty while the mark itself covers it: a ring hugging the arrow says
/// nothing and is one more thing on the map.
Map<String, Object> accuracyArea(LatLng at, double? metres) {
  if (metres == null || metres < 20) return Geo.collection(const []);
  const d = Distance();
  return Geo.collection([
    {
      'type': 'Feature',
      'properties': const <String, Object>{},
      'geometry': {
        'type': 'Polygon',
        'coordinates': [
          [
            for (var a = 0; a <= 360; a += 10)
              Geo.coord(d.offset(at, metres, a % 360)),
          ],
        ],
      },
    },
  ]);
}
