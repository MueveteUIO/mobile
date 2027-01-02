import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';

import '../../../core/geo/geo.dart';
import '../../../core/theme/app_tokens.dart';
import 'label_spots.dart';
import 'route_marks.dart';
import 'signs.dart';
import 'transit_layers.dart';
import 'vector_map.dart';

/// Where everything a route says goes on the map once it is seen whole: the
/// names of its stops, the sign of each line and what the other ways change.
@immutable
class RouteLabels {
  const RouteLabels({
    this.stops = const [],
    this.signs = const [],
    this.ways = const [],
    this.later = 0,
  });

  /// The side of each stop where its name goes, and if it goes far from it;
  /// null if there is no room.
  final List<({LabelSide side, bool far})?> stops;

  /// Where along each part its sign goes, from 0 to 1; null if there is no
  /// room, or no line to name. In short, only its pictogram fits.
  final List<({double along, LabelSide side, bool short})?> signs;

  /// Where each of the other ways says what it changes.
  final List<({LatLng at, LabelSide side})?> ways;

  /// The zoom from which what had no room is given another chance.
  final int later;
}

/// The air between a point and the image that tells about it.
const imageGap = 9.0;

/// Lays out what is said of a route once the camera has it in [frame]. Of the
/// map, only [view] is not under something else. The names are [letters] times
/// larger than usual, and what the other ways change is written in [tags].
RouteLabels layOutRoute({
  required MapFrame frame,
  required Rect view,
  required List<RoutePart> parts,
  required List<RouteStop> stops,
  required LatLng? destination,
  required double letters,
  List<RouteWay> ways = const [],
  TextStyle tags = const TextStyle(),
}) {
  final labels = <MapLabel>[];
  final setters = <void Function(LabelSpot)>[];
  final outStops = List<({LabelSide side, bool far})?>.filled(
    stops.length,
    null,
  );
  final outSigns = List<({double along, LabelSide side, bool short})?>.filled(
    parts.length,
    null,
  );
  final outWays = List<({LatLng at, LabelSide side})?>.filled(
    ways.length,
    null,
  );

  final route = [
    for (final p in parts) [for (final at in p.path) frame(at)],
  ];
  final strokes = <LabelStroke>[
    for (final path in route) (path: path, weight: 1.5),
    for (final w in ways)
      (
        path: [
          for (final leg in w.legs)
            for (final at in leg.path) frame(at),
        ],
        weight: 0.4,
      ),
  ];

  final em = mainNames.size * letters;
  for (final (i, s) in stops.indexed) {
    if (!s.main || (s.name ?? s.act) == null) continue;
    labels.add(
      MapLabel(
        [frame(s.position)],
        _nameSize(s, em),
        gap: mainNames.near * em,
        farther: mainNames.far * em,
        worth: _worth(s, end: i == 0 || i == stops.length - 1),
      ),
    );
    setters.add((spot) => outStops[i] = (side: spot.side, far: spot.far));
  }
  for (final (i, p) in parts.indexed) {
    if (p.line case final line? when p.path.length > 1) {
      labels.add(
        MapLabel(
          [for (final a in _along) frame(_at(p.path, a))],
          signSize(line) * letters,
          short: signSize(line, short: true) * letters,
          gap: imageGap * letters,
          own: i,
          worth: 600,
        ),
      );
      setters.add(
        (spot) => outSigns[i] = (
          along: _along[spot.spot],
          side: spot.side,
          short: spot.short,
        ),
      );
    }
  }
  final near = [for (final path in route) ...sampled(path, 6)];
  for (final (i, w) in ways.indexed) {
    final spots = [
      w.at,
      for (final leg in w.legs)
        for (final at in _every(leg.path, frame, 18))
          if (!near.any((r) => (r - frame(at)).distanceSquared < 24 * 24)) at,
    ];
    final first = frame(w.at);
    spots.sort(
      (a, b) => (frame(a) - first).distanceSquared.compareTo(
        (frame(b) - first).distanceSquared,
      ),
    );
    final tried = spots.take(24).toList();
    labels.add(
      MapLabel(
        [for (final at in tried) frame(at)],
        tagSize(w.label, tags),
        gap: imageGap,
        own: parts.length + i,
        most: 70,
        worth: 300,
      ),
    );
    setters.add((spot) => outWays[i] = (at: tried[spot.spot], side: spot.side));
  }

  final placed = placeLabels(
    labels,
    view: view,
    strokes: strokes,
    marks: [
      for (final s in stops)
        if (s.main) Rect.fromCircle(center: frame(s.position), radius: 9),
    ],
    taken: [
      if (destination != null)
        frame(destination).translate(-pinSize.width / 2, -pinSize.height) &
            pinSize,
    ],
  );
  for (final (i, spot) in placed.indexed) {
    if (spot != null) setters[i](spot);
  }
  return RouteLabels(
    stops: outStops,
    signs: outSigns,
    ways: outWays,
    later: frame.zoom.ceil() + 1,
  );
}

/// Where one gets on and off is what a trip is about, then what one rides
/// (600) and what the other ways change (300). Of a line, its ends.
double _worth(RouteStop s, {required bool end}) => switch (s) {
  RouteStop(name: null) => 150,
  RouteStop(aside: true) => 450,
  RouteStop(act: _?) => 1000,
  _ => end ? 800 : 250,
};

/// Along the stretch of a line, where its sign may go.
const _along = [0.5, 0.42, 0.58, 0.34, 0.66, 0.26, 0.74, 0.18, 0.82];

LatLng _at(List<LatLng> path, double along) =>
    splitAlong(path, GeoUtils.polylineLength(path) * along).done.lastOrNull ??
    path.first;

/// Places of [path] every [step] of the screen.
Iterable<LatLng> _every(List<LatLng> path, MapFrame frame, double step) sync* {
  if (path.isEmpty) return;
  var last = path.first;
  for (final (i, p) in path.indexed) {
    if (i == 0) continue;
    final parts = ((frame(p) - frame(last)).distance / step).floor();
    if (parts == 0) continue;
    for (var k = 1; k <= parts; k++) {
      yield GeoUtils.lerp(last, p, k / parts);
    }
    last = p;
  }
}

/// How much room [s] takes in letters of [em], as the map writes it: what one
/// does there, over its name.
Size _nameSize(RouteStop s, double em) {
  final text = TextPainter(
    textDirection: TextDirection.ltr,
    text: TextSpan(
      style: TextStyle(
        fontFamily: AppTypography.displayFamily,
        fontWeight: FontWeight.w600,
        fontSize: em,
        height: MapInk.lineHeight,
      ),
      children: [
        if (s.act case final act?)
          TextSpan(
            text: s.name == null ? act : '$act\n',
            style: TextStyle(fontSize: em * actScale),
          ),
        TextSpan(text: s.name),
      ],
    ),
  )..layout(maxWidth: MapInk.wrap * em);
  final size = text.size;
  text.dispose();
  return size;
}
