import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:muevete_uio/data/models/models.dart';
import 'package:muevete_uio/features/map/vector/label_spots.dart';
import 'package:muevete_uio/features/map/vector/route_labels.dart';
import 'package:muevete_uio/features/map/vector/route_marks.dart';

const _screen = Rect.fromLTWH(0, 0, 400, 400);
const _word = Size(80, 20);

TransitLine _line(String id) => TransitLine(
  id: id,
  code: id,
  name: id,
  mode: TransitMode.metro,
  stopIds: const [],
  shape: const [],
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('A label', () {
    Rect box(MapLabel l, LabelSpot s) =>
        s.side.box(l.spots[s.spot], l.size, l.gap);

    test('goes where the route does not', () {
      // The route leaves to the right, where a name goes when it is free.
      const at = Offset(200, 200);
      const name = MapLabel([at], _word, gap: 10);
      expect(placeLabels([name], view: _screen).single!.side, LabelSide.right);
      final spot = placeLabels(
        [name],
        view: _screen,
        strokes: [
          (path: const [at, Offset(390, 200)], weight: 1.5),
        ],
      ).single!;
      expect(box(name, spot).contains(const Offset(250, 200)), isFalse);
    });

    test('is never cut by the edge of the screen', () {
      for (final at in const [
        Offset(395, 200),
        Offset(5, 200),
        Offset(200, 396),
        Offset(200, 4),
        Offset(396, 396),
      ]) {
        final name = MapLabel([at], _word, gap: 10);
        final b = box(name, placeLabels([name], view: _screen).single!);
        expect(_screen.expandToInclude(b), _screen, reason: '$at');
      }
    });

    test('leaves the pin and the other labels alone', () {
      const pin = Rect.fromLTWH(210, 180, 60, 40);
      final names = [
        for (final y in [200.0, 206.0])
          MapLabel([Offset(200, y)], _word, gap: 10),
      ];
      final spots = placeLabels(names, view: _screen, taken: [pin]);
      final boxes = [
        for (final (i, s) in spots.indexed)
          if (s != null) box(names[i], s),
      ];
      expect(boxes, hasLength(2));
      for (final (i, a) in boxes.indexed) {
        expect(a.overlaps(pin), isFalse);
        for (final b in boxes.skip(i + 1)) {
          expect(a.overlaps(b), isFalse);
        }
      }
    });

    test('makes room for another one that has nowhere else to go', () {
      // The first one would rather go right, the only side of the second.
      const names = [
        MapLabel([Offset(200, 200)], _word, gap: 10),
        MapLabel([Offset(203, 200)], _word, gap: 10),
      ];
      final spots = placeLabels(
        names,
        view: _screen,
        taken: const [
          Rect.fromLTWH(0, 0, 400, 180),
          Rect.fromLTWH(0, 220, 400, 180),
        ],
      );
      expect(spots, everyElement(isNotNull));
      expect(
        {for (final s in spots) s!.side},
        {LabelSide.right, LabelSide.left},
      );
    });

    test('does not read as the name of another point', () {
      // To the right it would fall next to the other one.
      const at = Offset(200, 200), other = Offset(304, 200);
      const name = MapLabel([at], _word, gap: 16);
      final spot = placeLabels(
        [name],
        view: _screen,
        marks: [
          for (final p in const [at, other])
            Rect.fromCircle(center: p, radius: 3),
        ],
      ).single!;
      expect(spot.side, LabelSide.left);
    });

    test('goes farther from its point past what is next to it', () {
      final spot = placeLabels(
        const [
          MapLabel([Offset(200, 200)], _word, gap: 10, farther: 30),
        ],
        view: const Rect.fromLTWH(0, 185, 400, 30),
        taken: const [Rect.fromLTWH(180, 160, 40, 80)],
      ).single!;
      expect(spot.far, isTrue);
      expect(spot.side, LabelSide.right);
    });

    test('of two with room for one, the one worth more stays', () {
      const at = [Offset(200, 200)];
      final spots = placeLabels(const [
        MapLabel(at, _word, gap: 10, worth: 300),
        MapLabel(at, _word, gap: 10),
      ], view: const Rect.fromLTRB(195, 185, 295, 215));
      expect(spots.first, isNull);
      expect(spots.last, isNotNull);
    });

    test('that does not fit whole is cut short', () {
      LabelSpot of(double width) => placeLabels(const [
        MapLabel([Offset(60, 200)], _word, short: Size(20, 20), gap: 10),
      ], view: Rect.fromLTWH(50, 185, width, 30)).single!;
      expect(of(200).short, isFalse);
      expect(of(45).short, isTrue);
    });

    test('is left out when it would only hide something', () {
      const small = Rect.fromLTWH(180, 180, 40, 40);
      const name = MapLabel([Offset(200, 200)], _word, gap: 10);
      expect(placeLabels([name], view: small).single, isNull);
    });

    test('of a line lies on its own stroke, if it is long enough', () {
      const size = Size(50, 20);
      LabelSide of(double length) => placeLabels(
        [
          const MapLabel([Offset(200, 200)], size, gap: 10, own: 0),
        ],
        view: _screen,
        strokes: [
          (
            path: [
              Offset(200 - length / 2, 200),
              Offset(200 + length / 2, 200),
            ],
            weight: 1.5,
          ),
        ],
      ).single!.side;
      expect(of(300), LabelSide.over);
      expect(of(55), isNot(LabelSide.over));
    });
  });

  test('the frame puts the route in the room there is', () {
    const room = Rect.fromLTRB(40, 100, 360, 300);
    const south = LatLng(-0.30, -78.55), north = LatLng(-0.10, -78.45);
    final frame = MapFrame(room, const [south, north]);
    final a = frame(south), b = frame(north);
    expect(a.dy, closeTo(room.bottom, 0.5));
    expect(b.dy, closeTo(room.top, 0.5));
    expect((a.dx + b.dx) / 2, closeTo(room.center.dx, 0.5));
    // 0.2 degrees of latitude in 200 pixels.
    expect(frame.zoom, closeTo(9.5, 0.1));
    // A single place is not seen from closer than a street.
    expect(MapFrame(room, const [south]).zoom, 18);
  });

  group('A route', () {
    const west = LatLng(-0.2, -78.55), mid = LatLng(-0.2, -78.5);
    const east = LatLng(-0.2, -78.45);
    final parts = [
      RoutePart(const [west, mid], Colors.red, line: _line('A')),
      RoutePart(const [mid, east], Colors.blue, line: _line('B')),
    ];
    const stops = [
      RouteStop(west, Colors.red, name: 'Uno', act: 'Sube en', main: true),
      RouteStop(mid, Colors.red, name: 'Dos', act: 'Cambia en', main: true),
      RouteStop(LatLng(-0.2, -78.52), Colors.red, name: 'Pasa'),
      RouteStop(east, Colors.blue, name: 'Tres', act: 'Baja en', main: true),
    ];
    const way = RouteWay(
      [
        (path: [west, LatLng(-0.24, -78.5), east], walk: false),
      ],
      at: LatLng(-0.24, -78.5),
      label: '5 min más',
    );
    const room = Rect.fromLTRB(48, 48, 352, 352);
    final frame = MapFrame(room, const [west, east, LatLng(-0.24, -78.5)]);
    final labels = layOutRoute(
      frame: frame,
      view: _screen,
      parts: parts,
      stops: stops,
      ways: const [way],
      destination: east,
      letters: 1,
      tags: const TextStyle(fontSize: 14),
    );

    test('finds a place for all it says, seen whole', () {
      expect([
        for (final (i, s) in stops.indexed) s.main == (labels.stops[i] != null),
      ], everyElement(isTrue));
      expect(labels.signs, everyElement(isNotNull));
      expect(labels.ways.single, isNotNull);
      // West to east there is no room beside a stop: over it or under it.
      for (final i in [0, 1]) {
        expect(labels.stops[i]!.side.way.dy, isNot(0));
      }
    });

    test('tells the map the side of each name, and the zoom of the rest', () {
      List<Map<Object?, Object?>> of(Map<String, Object> c) => [
        for (final f in c['features']! as List)
          (f as Map)['properties'] as Map<Object?, Object?>,
      ];
      final names = of(routeStopFeatures(stops, labels: labels));
      expect(names[0]['anchor'], labels.stops[0]!.side.anchor);
      expect(names[0].keys, isNot(contains('from')));
      // The bus only passes: the map finds a place for it when there is one.
      expect(names[2].keys, isNot(contains('anchor')));

      const none = RouteLabels(stops: [null, null, null, null], later: 13);
      expect(
        [for (final p in of(routeStopFeatures(stops, labels: none))) p['from']],
        [13, 13, null, 13],
      );

      final signs = of(
        routeSignFeatures([
          for (final (i, p) in parts.indexed)
            RouteRide(p.line!, p.path, part: i),
        ], labels: labels),
      );
      // One of each line is seen from any distance.
      expect(signs.where((s) => s['from'] == 0), hasLength(2));
    });
  });
}
