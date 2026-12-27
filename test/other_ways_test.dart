import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:muevete_uio/core/geo/geo.dart';
import 'package:muevete_uio/features/routing/application/other_ways.dart';
import 'package:muevete_uio/features/routing/domain/routing.dart';

import 'fixtures/straight_trip.dart';

/// A trip along [path], in metres east and north, that takes [seconds].
Itinerary _trip(
  List<(double, double)> path, {
  int seconds = 1200,
  double cost = 0.4,
}) {
  final line = [for (final (east, north) in path) metres(east, north)];
  return Itinerary(
    legs: [
      Leg(
        type: LegType.ride,
        from: namedStop('a', line.first),
        to: namedStop('b', line.last),
        path: line,
        duration: Duration(seconds: seconds),
        startTime: tripStart,
        distanceMeters: GeoUtils.polylineLength(line),
      ),
    ],
    duration: Duration(seconds: seconds),
    cost: cost,
    transfers: 0,
    walkMeters: 0,
    departAt: tripStart,
  );
}

const _avenue = [(0.0, 0.0), (0.0, 3000.0)];

/// Out to one side and back to the same end.
List<(double, double)> _around(double east) => [
  (0, 0),
  (east, 500),
  (east, 2500),
  (0, 3000),
];

Matcher _near(LatLng p) => predicate<LatLng>(
  (q) => GeoUtils.haversine(p, q) < 60,
  'within 60 m of $p',
);

void main() {
  group('which ways are drawn', () {
    test('those that go somewhere else, and not the same avenue again', () {
      final options = [
        _trip(_avenue),
        _trip([(20.0, 0.0), (20.0, 3000.0)]),
        _trip(_around(600)),
        _trip(_around(640)),
        _trip(_around(-900)),
        _trip(_around(2000)),
      ];
      expect([for (final o in otherWays(options, 0)) o.index], [2, 4]);
      // Seen from another one, the avenue is one of the rest.
      expect([for (final o in otherWays(options, 2)) o.index], [0, 4]);
    });

    test('a bus that is not coming is not another way', () {
      final options = [
        _trip(_avenue),
        _trip(_around(600)),
        _trip(_around(-900)),
      ];
      final others = otherWays(
        options,
        0,
        skip: (it) => identical(it, options[1]),
      );
      expect([for (final o in others) o.index], [2]);
    });

    test('with one option there are none', () {
      expect(otherWays([_trip(_avenue)], 0), isEmpty);
    });
  });

  test('each is written about where it is on its own', () {
    // Both leave the avenue east together, and only then go apart.
    final options = [
      _trip(_avenue),
      _trip([(0, 0), (800, 0), (800, 1500), (0, 3000)]),
      _trip([(0, 0), (800, 0), (2000, 1500), (0, 3000)]),
    ];
    final [first, second] = otherWays(options, 0);
    expect(second.apart, _near(metres(2000, 1500)));
    // Halfway between the avenue and the other one.
    final toAvenue = GeoUtils.snapToPolyline(
      first.apart,
      options[0].fullPath,
    )!.distance;
    final toOther = GeoUtils.snapToPolyline(
      first.apart,
      options[2].fullPath,
    )!.distance;
    expect(toAvenue, greaterThan(500));
    expect(toOther, greaterThan(500));
  });

  test('and never over the pin of the destination', () {
    final end = metres(0, 3000);
    // Farthest apart 300 m before the end, but apart since the middle.
    final options = [
      _trip(_avenue),
      _trip([(0, 0), (400, 1200), (900, 2700), (0, 3000)]),
    ];
    final far = otherWays(options, 0).single.apart;
    expect(GeoUtils.haversine(far, end), greaterThan(600));
    expect(
      GeoUtils.snapToPolyline(far, options[0].fullPath)!.distance,
      greaterThan(500),
    );
    // Apart only next to it, that is where it is written.
    final near = otherWays([
      _trip(_avenue),
      _trip([(0, 0), (0, 2600), (300, 2800), (0, 3000)]),
    ], 0).single.apart;
    expect(near, _near(metres(300, 2800)));
  });

  group('what is said of them', () {
    final chosen = _trip(_avenue);

    test('later or sooner, dearer or cheaper', () {
      String of(int seconds, double cost) =>
          comparedWith(chosen, _trip(_avenue, seconds: seconds, cost: cost));
      expect(of(1200 + 240, 0.4), '4 min más');
      expect(
        of(1200 - 180, 0.8),
        r'3 min menos'
        '\n'
        r'$0.40 más',
      );
      expect(
        of(1200 + 4500, 0),
        '1 h 15 min más'
        '\n'
        r'$0.40 menos',
      );
      expect(of(1200, 0.4), 'Igual de rápida');
      expect(
        of(1200, 0.2),
        'Igual de rápida'
        '\n'
        r'$0.20 menos',
      );
    });

    test('the minutes are those between the two hours shown', () {
      // 07:20 and 07:24, though there are 4 minutes and 50 seconds.
      final a = _trip(_avenue, seconds: 1200 - 25);
      final b = _trip(_avenue, seconds: 1200 + 265);
      expect(comparedWith(a, b), '4 min más');
      expect(comparedWith(b, a), '4 min menos');
    });
  });
}
