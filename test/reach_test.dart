import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:muevete_uio/data/models/models.dart';
import 'package:muevete_uio/features/routing/domain/routing.dart';

import 'fixtures/fixtures.dart';

/// Rings of a drawing where `#` is land: rows from north to south.
List<Area> areasOf(List<String> drawing, {double least = 0.4}) {
  final rows = drawing.length, cols = drawing.first.length;
  final values = Float32List(rows * cols);
  for (var r = 0; r < rows; r++) {
    for (var c = 0; c < cols; c++) {
      values[r * cols + c] = drawing[rows - 1 - r][c] == '#' ? 0 : 2;
    }
  }
  return areasUnder(
    values,
    rows: rows,
    cols: cols,
    limit: 1,
    steepest: 100,
    least: least,
    leastHole: least,
    place: (row, col) => LatLng(row, col),
  );
}

double size(List<LatLng> ring) {
  var twice = 0.0;
  for (var i = 0; i + 1 < ring.length; i++) {
    twice +=
        ring[i].longitude * ring[i + 1].latitude -
        ring[i + 1].longitude * ring[i].latitude;
  }
  return twice / 2;
}

void main() {
  group('contours', () {
    test('go round the land, closed and counterclockwise', () {
      final areas = areasOf(['.....', '.###.', '.###.', '.....']);
      expect(areas, hasLength(1));
      expect(areas.single.holes, isEmpty);
      expect(areas.single.edge.first, areas.single.edge.last);
      expect(size(areas.single.edge), greaterThan(2));
    });

    test('a hole belongs to the land around it, not to an island in it', () {
      final areas = areasOf([
        '#######',
        '#.....#',
        '#.###.#',
        '#.#.#.#',
        '#.###.#',
        '#.....#',
        '#######',
      ]);
      expect(areas, hasLength(2));
      expect([for (final a in areas) a.holes.length], [1, 1]);
      expect(size(areas.first.edge), greaterThan(size(areas.last.edge)));
      expect(size(areas.first.holes.single), lessThan(-15));
      expect(size(areas.last.holes.single), greaterThan(-1));
    });

    test('land up to the border of the grid is closed too', () {
      final areas = areasOf(['##', '##']);
      expect(areas.single.edge.first, areas.single.edge.last);
      expect(size(areas.single.edge), greaterThan(1));
    });

    test('two corners that touch are two patches', () {
      expect(areasOf(['##..', '##..', '..##', '..##']), hasLength(2));
    });

    test('the line passes where the value would be the limit', () {
      final areas = areasUnder(
        Float32List.fromList([0, 10, 0, 10]),
        rows: 2,
        cols: 2,
        limit: 2.5,
        steepest: 100,
        least: 0.1,
        place: (row, col) => LatLng(row, col),
      );
      expect(
        areas.single.edge
            .where((p) => p.latitude >= 0 && p.latitude <= 1)
            .map((p) => p.longitude)
            .reduce(math.max),
        closeTo(0.25, 1e-6),
      );
    });

    test('a speck is left out', () {
      expect(areasOf(['...', '.#.', '...'], least: 3), isEmpty);
    });
  });

  group('in the real city', () {
    late final NetworkGraph graph;
    late final StreetGraph streets;
    setUpAll(() {
      streets = StreetGraph.parse(
        File('assets/data/walk_uio.bin').readAsBytesSync(),
      );
      graph = NetworkGraph.build(
        TransitNetwork.parse(
          File('assets/data/transit_uio.json').readAsStringSync(),
        ),
        streets: streets,
      );
    });

    ReachField from(LatLng origin, DateTime at) => spread(
      reachStarts(graph, from: origin, departAt: at),
      streets: streets,
      limit: 3600,
      pace: graph.config.walkPace,
    );
    int within(ReachField f, int minutes) =>
        f.seconds.where((s) => s <= minutes * 60).length;

    const places = {
      'Quitumbe': LatLng(-0.2965, -78.5563),
      'Carapungo': LatLng(-0.0985, -78.4490),
      'Cumbayá': LatLng(-0.2010, -78.4290),
      'Cotocollao': LatLng(-0.1130, -78.4960),
      'El Ejido': LatLng(-0.2100, -78.4990),
      'La Carolina': LatLng(-0.1820, -78.4840),
      'La Magdalena': LatLng(-0.2440, -78.5290),
      'EPN': epn,
    };

    for (final at in [monday(9), sunday(9)]) {
      test('says what the best route says, ${dayKind(at).name}', () {
        final planner = RaptorRoutePlanner(graph);
        final field = from(ccElRecreo, at);
        var reached = 0;
        for (final MapEntry(key: name, value: to) in places.entries) {
          final best = planner
              .planSync(origin: ccElRecreo, destination: to, departAt: at)
              .map((it) => it.duration.inSeconds)
              .reduce(math.min);
          final here = field.at(to, streets: streets)?.inSeconds;
          printOnFailure('$name: $best s planned, $here s here');
          if (here != null) {
            reached++;
            expect(here, closeTo(best, 120));
          } else {
            expect(best, greaterThan(3600 - 120));
          }
        }
        expect(reached, greaterThan(4));
      });
    }

    test('the map draws what a point says', () {
      final field = from(ccElRecreo, monday(9));
      for (final to in [places['El Ejido']!, places['La Magdalena']!, epn]) {
        expect(
          field.at(to)!.inSeconds,
          closeTo(field.at(to, streets: streets)!.inSeconds, 150),
        );
      }
      final areas = [
        for (final m in [15, 30, 45, 60]) field.within(Duration(minutes: m)),
      ];
      final sizes = [
        for (final a in areas) a.fold(0.0, (sum, x) => sum + size(x.edge)),
      ];
      expect(sizes, [...sizes]..sort());
      expect(sizes.first, greaterThan(0));
      // Few enough points for a phone to draw.
      expect(
        areas.expand((a) => a).fold(0, (n, a) => n + a.edge.length),
        lessThan(5000),
      );
    });

    test('at night one only gets as far as on foot', () {
      final day = from(ccElRecreo, monday(9));
      final night = from(ccElRecreo, monday(3));
      expect(within(night, 60), lessThan(within(day, 60) / 5));
      expect(night.at(epn, streets: streets), isNull);
      expect(
        night.at(ccElRecreo, streets: streets)!,
        lessThan(const Duration(minutes: 3)),
      );
    });
  });

  test('without the streets it goes as the crow flies', () {
    final graph = NetworkGraph.build(miniNetwork());
    final field = spread(
      reachStarts(graph, from: ccElRecreo, departAt: monday(9)),
      streets: null,
      limit: 3600,
      pace: graph.config.walkPace,
    );
    final best = RaptorRoutePlanner(graph)
        .planSync(origin: ccElRecreo, destination: epn, departAt: monday(9))
        .map((it) => it.duration.inSeconds)
        .reduce(math.min);
    expect(field.at(epn)!.inSeconds, closeTo(best, 150));
    expect(field.within(const Duration(minutes: 30)), isNotEmpty);
  });
}
