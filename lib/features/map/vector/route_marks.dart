import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';
import 'package:maplibre_gl/maplibre_gl.dart' as ml;

import '../../../data/models/models.dart';
import 'map_style.dart';
import 'signs.dart';
import 'transit_layers.dart';
import 'vector_map.dart';

/// What goes over the stroke of a route, on the page of a line, on a trip
/// being planned and on one under way: its stops by name, the signs of its
/// lines and the pin where it ends.

/// A stop of a route.
@immutable
class RouteStop {
  const RouteStop(this.position, this.color, {this.name, this.main = false});

  final LatLng position;
  final Color color;

  /// Written next to it. Without one it is only a mark.
  final String? name;

  /// Where one gets on or off: named from any distance. The ones the bus only
  /// passes wait until there is room.
  final bool main;

  @override
  bool operator ==(Object other) =>
      other is RouteStop &&
      other.position == position &&
      other.color == color &&
      other.name == name &&
      other.main == main;

  @override
  int get hashCode => Object.hash(position, color, name, main);
}

/// The stops for the map. Their ids are their places in [stops].
Map<String, Object> routeStopFeatures(List<RouteStop> stops) => Geo.collection([
  for (final (i, s) in stops.indexed)
    Geo.point(s.position, {
      'color': cssHex(s.color.toARGB32()),
      'main': s.main,
      'name': ?s.name,
    }, '$i'),
]);

/// The signs of each line along its stretch of the route. [dimmed] says which
/// stretches are not the one being looked at.
Map<String, Object> routeSignFeatures(
  Iterable<(TransitLine line, List<LatLng> path, bool dimmed)> rides,
) => Geo.collection([
  for (final (line, path, dimmed) in rides)
    for (final (at, from) in signSpots(path, every: 300, base: 16))
      Geo.point(at, {
        'icon': signImage(line),
        'from': from,
        'a': dimmed ? 0.35 : 1.0,
      }, line.id),
]);

/// Adds the layers of `<id>-stops`, `<id>-signs` and `<id>-end`, empty. From
/// the bottom up: the last ones keep their place when there is no room for
/// all. Where one gets off matters more than one more sign of the same line.
///
/// Seen whole, no name crosses the route in the sources [along]: the places of
/// the map make way for it, and the stops named here for its stretches on
/// foot, short and faint. Up close the names of its streets matter more, and
/// only the places make way, which takes a style with the streets first.
///
/// Returns the layers a stop is touched on.
Future<Set<String>> addRouteMarks(
  ml.MapLibreMapController map,
  String id, {
  required MapInk ink,
  required Color casing,
  required Color pin,
  List<String> along = const [],
  bool tappable = false,
}) async {
  const isMain = ['get', 'main'];
  Object byZoom(double far, double near, double close) => [
    'interpolate',
    ['linear'],
    ['zoom'],
    10,
    far,
    14,
    near,
    17,
    close,
  ];
  // The curve of the zoom has to be outside: one for each kind of stop.
  Object radius(List<double> main, List<double> rest) => [
    'interpolate',
    ['linear'],
    ['zoom'],
    for (final (i, z) in const [10, 14, 17].indexed) ...[
      z,
      ['case', isMain, main[i], rest[i]],
    ],
  ];
  // Nothing to see: only its place is taken.
  Future<void> takePlace(
    String layer, {
    double? minzoom,
    double? maxzoom,
    Object? filter,
    double padding = 0,
    String? belowLayerId,
  }) async {
    for (final source in along) {
      await map.addSymbolLayer(
        source,
        '$layer-$source',
        ml.SymbolLayerProperties(
          symbolPlacement: 'line',
          symbolSpacing: 12,
          iconImage: 'clear',
          iconAllowOverlap: true,
          iconPadding: padding,
        ),
        filter: filter,
        minzoom: minzoom,
        maxzoom: maxzoom,
        belowLayerId: belowLayerId,
        enableInteraction: false,
      );
    }
  }

  if (along.isNotEmpty) {
    await addImages(map, {'clear': clearPng(8)});
  }
  await takePlace(
    '$id-clear',
    maxzoom: 14,
    filter: const [
      '!',
      ['get', 'walk'],
    ],
  );
  await takePlace(
    '$id-clear-near',
    minzoom: 14,
    padding: 3,
    belowLayerId: streetNames,
  );
  final stops = '$id-stops';
  await map.addGeoJsonSource(stops, Geo.collection(const []));
  await map.addCircleLayer(
    stops,
    stops,
    ml.CircleLayerProperties(
      circleRadius: radius([3, 5.5, 7], [1.5, 3.5, 5]),
      circleColor: cssHex(casing.toARGB32()),
      circleStrokeColor: const ['get', 'color'],
      circleStrokeWidth: byZoom(1, 2.5, 3.5),
      circlePitchAlignment: 'map',
      circleSortKey: const ['case', isMain, 1, 0],
    ),
    enableInteraction: tappable,
  );
  await map.addSymbolLayer(
    stops,
    '$id-names',
    ink.label(size: 13, offset: 0.75),
    minzoom: 14.5,
    filter: const [
      'all',
      ['has', 'name'],
      ['!', isMain],
    ],
    enableInteraction: tappable,
  );
  final signs = '$id-signs';
  await map.addGeoJsonSource(signs, Geo.collection(const []));
  await map.addSymbolLayer(
    signs,
    signs,
    ml.SymbolLayerProperties(
      iconImage: const ['get', 'icon'],
      iconSize: ink.letters,
      iconOpacity: const ['get', 'a'],
      iconPadding: 10,
      symbolSortKey: const ['get', 'from'],
    ),
    filter: const [
      '<=',
      ['get', 'from'],
      ['zoom'],
    ],
    enableInteraction: false,
  );
  await map.addSymbolLayer(
    stops,
    '$id-names-main',
    ink.label(size: 15, offset: 0.85),
    filter: const [
      'all',
      ['has', 'name'],
      isMain,
    ],
    enableInteraction: tappable,
  );
  await map.addImage(
    'pin',
    await markerPng(
      icon: Icons.location_on,
      color: pin,
      size: 48,
      iconSize: 44,
      shadow: true,
    ),
    false,
    imageScale,
  );
  await map.addGeoJsonSource('$id-end', Geo.collection(const []));
  await map.addSymbolLayer(
    '$id-end',
    '$id-end',
    const ml.SymbolLayerProperties(
      iconImage: 'pin',
      iconAnchor: 'bottom',
      iconAllowOverlap: true,
    ),
    enableInteraction: false,
  );
  await takePlace(
    '$id-clear-walks',
    maxzoom: 15,
    filter: const ['get', 'walk'],
  );
  return {stops, '$id-names', '$id-names-main'};
}
