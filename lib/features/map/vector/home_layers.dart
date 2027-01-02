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

/// Style for [base]: the app's own map, or the photo with its names over it.
String homeStyle(MapBaseType base, {required bool dark, double letters = 1}) =>
    switch (base) {
      MapBaseType.predeterminado => VectorStyle.make(
        dark: dark,
        letters: letters,
      ),
      MapBaseType.satelite => satelliteStyle(
        tiles: UioTileStyle.satellite.urlTemplate,
        maxzoom: UioTileStyle.satellite.maxNativeZoom,
        files: MapFiles.folder,
        letters: letters,
      ),
    };

/// Who to credit for what [homeStyle] draws.
List<MapCredit> homeCredits(MapBaseType base, {bool liveTraffic = false}) => [
  ...switch (base) {
    MapBaseType.predeterminado => MapSource.streets,
    MapBaseType.satelite => [
      MapSource.esri,
      MapSource.poweredByEsri,
      ...MapSource.names,
    ],
  },
  if (liveTraffic) MapSource.tomTom,
];

bool _isBus(TransitLine l) => l.mode == TransitMode.busUrbano;

/// How each line looks: `w` wide and `a` opaque up close, `fw` and `fa` in a
/// map of the whole city.
///
/// From there only what moves the city is drawn, the few lines one learns
/// first. Feeders are forty more, and with them Quito was a ball of yarn: they
/// come in with the neighbourhood they go around. The lines to the valleys are
/// all there is out there, so they stay, thin: without them Cumbayá and
/// Sangolquí looked like places no bus goes to.
({double w, double a, double fw, double fa}) _look(
  TransitLine l,
  double stroke, {
  required bool faded,
}) => l.mode.isRapid
    ? (w: stroke - 1, a: faded ? 0.8 : 1, fw: stroke - 2, fa: 1)
    : _isBus(l)
    ? (w: 1.5, a: faded ? 0.25 : 0.35, fw: 1.5, fa: 0)
    : l.mode == TransitMode.interparroquial
    ? (w: 2.5, a: faded ? 0.45 : 0.75, fw: 1.5, fa: 0.5)
    : (w: 2.5, a: faded ? 0.45 : 0.75, fw: 1.5, fa: 0);

/// The home network: rapid transit cased and at full color, street buses as
/// faint hairlines. Up close [faded] steps it back behind the lines near the
/// rider ([nearLines]).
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
        if (_look(l, s.strokeWidth, faded: faded) case final look)
          ?Geo.line(smoothShape(l.shape), {
            'color': cssHex(s.color.toARGB32()),
            'w': look.w,
            'a': look.a,
            'fw': look.fw,
            'fa': look.fa,
            'order': -l.mode.index,
            'bus': _isBus(l),
          }),
]);

/// How far to the right of the street a bus is drawn, the side it runs on. Out
/// and back on the same avenue are then two strokes, not one over the other.
const busSide = 2.25;

/// The lines that stop near the rider ([ids]), drawn strong over the rest. From
/// afar too: where the bus at the door goes is what one looks for there.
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
            // Whatever passes by the door stands out, but not over the
            // metro three blocks away.
            'w': l.mode.isRapid ? s.strokeWidth : 4,
            'a': 1,
            'fw': l.mode.isRapid ? s.strokeWidth - 2 : 2.5,
            'fa': 1,
            'order': -l.mode.index,
            'bus': false,
            // Which way it goes is only known of the ones drawn both ways.
            'way': !l.mode.isRapid && l.hasOwnReturn,
          }),
]);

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
