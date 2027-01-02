import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';
import 'package:maplibre_gl/maplibre_gl.dart' as ml;

import '../../../data/models/models.dart';
import 'label_spots.dart';
import 'map_style.dart';
import 'route_labels.dart';
import 'signs.dart';
import 'transit_layers.dart';
import 'vector_map.dart';

/// What goes over the stroke of a route, on the page of a line, on a trip
/// being planned and on one under way: its stops by name, the signs of its
/// lines and the pin where it ends.

/// One stretch of a route on the map.
@immutable
class RoutePart {
  const RoutePart(this.path, this.color, {this.walk = false, this.line});

  final List<LatLng> path;
  final Color color;

  /// Dotted instead of solid.
  final bool walk;

  /// The line ridden, to put its signs along the stretch. Without it, the
  /// page already says which one it is.
  final TransitLine? line;
}

/// Another way to go than the route, gray behind it, with what it changes
/// written where it goes on its own.
@immutable
class RouteWay {
  const RouteWay(this.legs, {required this.at, required this.label});

  final List<({List<LatLng> path, bool walk})> legs;
  final LatLng at;
  final String label;

  bool sameAs(RouteWay other) =>
      at == other.at &&
      label == other.label &&
      legs.length == other.legs.length &&
      legs.indexed.every((l) {
        final o = other.legs[l.$1];
        return l.$2.walk == o.walk && listEquals(l.$2.path, o.path);
      });
}

/// A stop of a route.
@immutable
class RouteStop {
  const RouteStop(
    this.position,
    this.color, {
    this.name,
    this.act,
    this.main = false,
    this.aside = false,
  });

  final LatLng position;
  final Color color;

  /// Written next to it. Without one it is only a mark.
  final String? name;

  /// What one does there, written over its name: "Sube en". A name alone does
  /// not tell whoever has never been there.
  final String? act;

  /// Where one gets on or off: named from any distance. The ones the bus only
  /// passes wait until there is room.
  final bool main;

  /// Named only if there is room: where one gets off to walk to the next bus,
  /// which is the one to look for.
  final bool aside;

  @override
  bool operator ==(Object other) =>
      other is RouteStop &&
      other.position == position &&
      other.color == color &&
      other.name == name &&
      other.act == act &&
      other.main == main &&
      other.aside == aside;

  @override
  int get hashCode => Object.hash(position, color, name, act, main, aside);
}

/// The stops for the map. Their ids are their places in [stops]. With
/// [labels], each one knows the side of its name.
Map<String, Object> routeStopFeatures(
  List<RouteStop> stops, {
  RouteLabels? labels,
}) => Geo.collection([
  for (final (i, s) in stops.indexed)
    Geo.point(s.position, {
      'color': cssHex(s.color.toARGB32()),
      'main': s.main,
      'name': ?s.name,
      'act': ?s.act,
      if (labels != null && s.main) ...{
        ..._spot(
          labels.stops[i]?.side,
          otherwise: LabelSide.right,
          labels: labels,
        ),
        if (labels.stops[i]?.far ?? false) 'gap': mainNames.far,
      },
    }, '$i'),
]);

/// How the layers find the side of a label, and since which zoom it shows.
Map<String, Object> _spot(
  LabelSide? side, {
  required LabelSide otherwise,
  required RouteLabels labels,
}) => {
  'anchor': (side ?? otherwise).anchor,
  if (side == null) 'from': labels.later,
};

/// A stretch of [line] with its signs along it.
@immutable
class RouteRide {
  const RouteRide(this.line, this.path, {this.dimmed = false, this.part = 0});

  final TransitLine line;
  final List<LatLng> path;

  /// Not the one being looked at.
  final bool dimmed;

  /// Its place among the parts of the route.
  final int part;
}

/// The signs of each line along its stretch of the route. With [labels], the
/// one that shows from any distance goes where it covers the least.
Map<String, Object> routeSignFeatures(
  List<RouteRide> rides, {
  RouteLabels? labels,
}) {
  final out = <Map<String, Object>>[];
  for (final ride in rides) {
    final spot = labels?.signs[ride.part];
    for (final (at, from) in signSpots(
      ride.path,
      anchor: spot?.along ?? 0.5,
      every: 300,
      base: 16,
    )) {
      void add(Map<String, Object> what) => out.add(
        Geo.point(at, {
          'icon': signImage(ride.line),
          'a': ride.dimmed ? 0.35 : 1.0,
          'from': from,
          ...what,
        }, ride.line.id),
      );
      if (labels == null || from > 0) {
        add(const {});
      } else {
        // What was cut short is said whole from closer.
        final short = spot?.short ?? false;
        add({
          ..._spot(spot?.side, otherwise: LabelSide.over, labels: labels),
          if (short) ...{
            'icon': signImage(ride.line, short: true),
            'until': labels.later,
          },
        });
        if (short) add({'from': labels.later});
      }
    }
  }
  return Geo.collection(out);
}

/// What each of the other [ways] changes, where [labels] say.
Map<String, Object> routeWayTags(List<RouteWay> ways, RouteLabels labels) =>
    Geo.collection([
      for (final (i, w) in ways.indexed)
        Geo.point(labels.ways[i]?.at ?? w.at, {
          'icon': 'way ${w.label}',
          ..._spot(
            labels.ways[i]?.side,
            otherwise: LabelSide.over,
            labels: labels,
          ),
        }, '$i'),
    ]);

/// An image next to its point, on the side that its feature says.
ml.SymbolLayerProperties imageBeside({
  Object icon = const ['get', 'icon'],
  double size = 1,
  Object? opacity,
  double padding = 2,
  Object? sortKey,
}) => ml.SymbolLayerProperties(
  iconImage: icon,
  iconSize: size,
  iconOpacity: opacity,
  iconPadding: padding,
  symbolSortKey: sortKey,
  iconAnchor: const [
    'coalesce',
    ['get', 'anchor'],
    'center',
  ],
  iconOffset: [
    'match',
    [
      'coalesce',
      ['get', 'anchor'],
      'center',
    ],
    for (final side in LabelSide.values)
      if (side != LabelSide.over) ...[
        side.anchor,
        [
          'literal',
          [side.way.dx * imageGap, side.way.dy * imageGap],
        ],
      ],
    const [
      'literal',
      [0.0, 0.0],
    ],
  ],
);

/// Only what has its place from this far, see [RouteLabels.later].
const hasPlace = [
  '<=',
  [
    'coalesce',
    ['get', 'from'],
    0,
  ],
  ['zoom'],
];

/// The names of where one gets on and off: their size, and how far they are
/// from their mark, in letters. Far is past the pin of the destination.
const mainNames = (size: 15.0, near: 0.9, far: 1.5);

/// How much smaller than its name is what one does at a stop.
const actScale = 0.8;

/// Adds the layers of `<id>-stops`, `<id>-signs` and `<id>-end`, empty. From
/// the bottom up: the last ones keep their place when there is no room for
/// all. First, one sign for each line; then where one gets on and off; and
/// after them the rest of the signs. What is not the route itself goes under
/// [routeMarks], and yields to all three.
///
/// Seen whole, no name crosses the route in the sources [along]: the places of
/// the map make way for it, and the stops named here for its stretches on
/// foot, short and faint. Up close the names of its streets matter more, and
/// only the places make way, which takes a style with the streets first.
///
/// The names and the signs that [layOutRoute] has placed stay on their side.
/// Unless all of them have been [placed], the engine finds one for the rest
/// where they fit; [clearOfWalks] says if they keep off the stretches on foot.
///
/// Returns the layers a stop is touched on.
Future<Set<String>> addRouteMarks(
  ml.MapLibreMapController map,
  String id, {
  required MapInk ink,
  required Color casing,
  required Color pin,
  List<String> along = const [],
  bool placed = false,
  bool tappable = false,
}) async {
  const isMain = ['get', 'main'];
  // The curve of the zoom has to be outside: one for each kind of stop. The
  // ones the bus only passes wait until each has its place: from afar they
  // are a row of beads that hides the stroke and says nothing.
  Object bySize(List<double> main, List<double> rest) => [
    'interpolate',
    ['linear'],
    ['zoom'],
    for (final (i, z) in const [10.0, 13.0, 14.0, 17.0].indexed) ...[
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
    filter: placed
        ? null
        : const [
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
      circleRadius: bySize([4, 5.5, 6, 7.5], [0, 0, 2.5, 5]),
      circleColor: cssHex(casing.toARGB32()),
      circleStrokeColor: const ['get', 'color'],
      circleStrokeWidth: bySize([2, 3, 3.5, 4], [0, 0, 0.5, 3]),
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
  // One sign of each line shows from any distance, see [signSpots].
  Future<void> addSigns(String layer, Object filter, double padding) =>
      map.addSymbolLayer(
        signs,
        layer,
        imageBeside(
          size: ink.letters,
          opacity: const ['get', 'a'],
          padding: padding,
          sortKey: const ['get', 'from'],
        ),
        filter: filter,
        enableInteraction: false,
      );
  await addSigns(signs, const [
    'all',
    [
      '>',
      ['get', 'from'],
      0,
    ],
    [
      '<=',
      ['get', 'from'],
      ['zoom'],
    ],
  ], 10);
  Future<void> addNames(String layer, {required bool placed}) =>
      map.addSymbolLayer(
        stops,
        layer,
        ink.label(
          size: mainNames.size,
          offset: [
            'coalesce',
            ['get', 'gap'],
            mainNames.near,
          ],
          anchor: placed ? const ['get', 'anchor'] : null,
          text: const [
            'format',
            [
              'case',
              ['has', 'act'],
              [
                'concat',
                ['get', 'act'],
                '\n',
              ],
              '',
            ],
            {'font-scale': actScale},
            [
              'coalesce',
              ['get', 'name'],
              '',
            ],
            <String, Object>{},
          ],
        ),
        filter: [
          'all',
          const [
            'any',
            ['has', 'name'],
            ['has', 'act'],
          ],
          isMain,
          hasPlace,
          if (placed)
            const ['has', 'anchor']
          else
            const [
              '!',
              ['has', 'anchor'],
            ],
        ],
        enableInteraction: tappable,
      );
  await addNames(routeMarks(id), placed: true);
  if (!placed) await addNames('$id-names-free', placed: false);
  await addSigns('$id-signs-main', const [
    'all',
    [
      '==',
      ['get', 'from'],
      0,
    ],
    [
      '>',
      [
        'coalesce',
        ['get', 'until'],
        99,
      ],
      ['zoom'],
    ],
  ], 2);
  await map.addImage('pin', await pinPng(pin), false, imageScale);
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
  if (!placed) {
    await takePlace(
      _clearWalks(id),
      maxzoom: 15,
      filter: const ['get', 'walk'],
    );
  }
  return {stops, '$id-names', routeMarks(id)};
}

String _clearWalks(String id) => '$id-clear-walks';

/// Whether the names of [id] keep off its stretches on foot, in the same
/// sources [along] as when they were added. Those with their place already
/// leave them as clear as they can be.
Future<void> clearOfWalks(
  ml.MapLibreMapController map,
  String id, {
  required List<String> along,
  required bool on,
}) => Future.wait([
  for (final source in along)
    map.setLayerVisibility('${_clearWalks(id)}-$source', on),
]);

/// The lowest of the layers of [id] that nothing else may push out.
String routeMarks(String id) => '$id-names-main';
