import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/mode_ui.dart';
import '../../../data/models/models.dart';
import '../application/map_layers.dart';
import '../presentation/widgets/map_layers.dart' show smoothShape;
import '../traffic/road_network.dart';
import '../traffic/traffic_model.dart';
import '../widgets/uio_map.dart';
import 'vector_map.dart';

/// What the home map draws on the vector engine, as GeoJSON over the
/// app's own types. Pure (no map engine), so it is unit-tested on the host;
/// the widget only uploads these collections and styles them.

/// Glyphs for the raster styles (cluster counts, labels), same as the
/// vector style.
const _glyphs = 'https://tiles.openfreemap.org/fonts/{fontstack}/{range}.pbf';

/// Style for [base]: the app's vector basemap for the normal map,
/// a one-source raster style for satellite, relief and transport, so every
/// map type of the layers sheet keeps working on the vector engine.
String homeStyle(MapBaseType base, {required bool dark}) {
  if (base == MapBaseType.predeterminado) return VectorStyle.of(dark: dark);
  final t = base.tileStyle(dark ? Brightness.dark : Brightness.light);
  return rasterStyle(t);
}

/// MapLibre style JSON with [t]'s tiles (and its label overlays).
String rasterStyle(UioTileStyle t) {
  final urls = [t.urlTemplate, ...t.overlayTemplates];
  return jsonEncode({
    'version': 8,
    'glyphs': _glyphs,
    'sources': {
      for (var i = 0; i < urls.length; i++)
        'raster$i': {
          'type': 'raster',
          'tiles': [urls[i]],
          'tileSize': 256,
          'maxzoom': t.maxNativeZoom,
          if (i == 0) 'attribution': t.attribution,
        },
    },
    'layers': [
      for (var i = 0; i < urls.length; i++)
        {'id': 'raster$i', 'type': 'raster', 'source': 'raster$i'},
    ],
  });
}

/// Whether [style] is the vector basemap (has OpenMapTiles buildings).
bool isVectorStyle(String style) => style.contains('"openmaptiles"');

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
/// at full color, street buses as faint hairlines, and the lines that stop
/// near the rider ([emphasized]) drawn strong on top.
Map<String, Object> homeLines(
  List<TransitLine> lines, {
  required Brightness brightness,
  Set<String> emphasized = const {},
}) {
  final out = <Map<String, Object>>[];
  for (final l in lines) {
    // Stops joined with straight strokes would cross parks and campuses.
    if (!l.hasExplicitShape) continue;
    final s = TransitModeStyle.of(l.mode.styleKey, brightness: brightness);
    final strong = emphasized.contains(l.id);
    final bus = _isBus(l) && !strong;
    final alpha = strong
        ? 1.0
        : bus
        ? (emphasized.isEmpty ? 0.35 : 0.25)
        : (emphasized.isNotEmpty ? 0.45 : 0.75);
    final paint = {
      'color': cssHex(s.color.toARGB32()),
      'w': bus
          ? 1.5
          : (strong ? s.strokeWidth : math.max(3, s.strokeWidth - 2)),
      'a': alpha,
      'bus': bus,
      'strong': strong,
      'g': dashGroup(s),
      'z': strong ? 2 : (bus ? 0 : 1),
    };
    for (final path in [
      l.shape,
      // The stop near the rider may be on the way back only.
      if (strong && l.hasOwnReturn) l.returnShape,
    ]) {
      final f = Geo.line(smoothShape(path), paint);
      if (f != null) out.add(f);
    }
  }
  return Geo.collection(out);
}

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
