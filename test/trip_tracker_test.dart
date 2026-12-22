import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:muevete_uio/core/geo/geo.dart';
import 'package:muevete_uio/data/models/models.dart';
import 'package:muevete_uio/features/routing/domain/itinerary.dart';
import 'package:muevete_uio/features/tracking/domain/pace_estimator.dart';
import 'package:muevete_uio/features/tracking/domain/route_matcher.dart';
import 'package:muevete_uio/features/tracking/domain/trip_tracker.dart';

const _base = LatLng(-0.20, -78.49);
final _t0 = DateTime(2027, 1, 4, 7);

/// Point [east], [north] metres from the base.
LatLng _at(double east, double north) =>
    LatLng(_base.latitude + north / 111320, _base.longitude + east / 111320);

Stop _stop(String id, LatLng p) =>
    Stop(id: id, name: id, position: p, modes: const [TransitMode.busUrbano]);

/// A 3 km avenue north with a stop every 500 m, planned at 5 m/s, then a
/// short walk east.
Itinerary _trip({List<LatLng>? path, TransitLine? line, DateTime? starts}) {
  final stops = [for (var i = 0; i <= 6; i++) _stop('s$i', _at(0, i * 500.0))];
  final road = path ?? [for (final s in stops) s.position];
  final ride = Leg(
    type: LegType.ride,
    line: line,
    from: stops.first,
    to: stops.last,
    intermediate: stops.sublist(1, 6),
    path: road,
    duration: const Duration(seconds: 600 + 240),
    wait: const Duration(seconds: 240),
    startTime: starts ?? _t0,
    distanceMeters: GeoUtils.polylineLength(road),
  );
  final dest = _stop('destination', _at(200, 3000));
  final walk = Leg(
    type: LegType.walk,
    from: stops.last,
    to: dest,
    path: [stops.last.position, dest.position],
    duration: const Duration(seconds: 150),
    startTime: _t0,
    distanceMeters: 200,
  );
  return Itinerary(
    legs: [ride, walk],
    duration: ride.duration + walk.duration,
    cost: 0.4,
    transfers: 0,
    walkMeters: 200,
    departAt: _t0,
  );
}

void main() {
  test('follows a noisy ride without ever going back a stop', () {
    final rnd = math.Random(7);
    double noise() => (rnd.nextDouble() + rnd.nextDouble() - 1) * 25;
    final tracker = TripTracker(_trip());
    var stops = 7;
    TripUpdate? last;
    for (var s = 0; s <= 600; s += 2) {
      final u = tracker.add(
        _at(noise(), s * 5.0 + noise()),
        accuracy: 15,
        at: _t0.add(Duration(seconds: s)),
      );
      if (u == null || u.legIndex != 0) continue;
      expect(u.stopsLeft, lessThanOrEqualTo(stops));
      expect(u.onRoute, isTrue);
      stops = u.stopsLeft;
      last = u;
    }
    expect(stops, lessThanOrEqualTo(1));
    final planned = _t0.add(const Duration(seconds: 750));
    expect(last!.arrival.difference(planned).inSeconds.abs(), lessThan(45));
  });

  test('on an out-and-back street it keeps the direction of travel', () {
    // 1 km north, back 12 m to the side, then on: both halves overlap.
    final path = [_at(0, 0), _at(0, 1000), _at(12, 1000), _at(12, 0)];
    final matcher = RouteMatcher(_trip(path: path).legs);
    RouteMatch? m;
    for (var s = 0; s <= 100; s++) {
      // Drawn halfway: the nearest point alone cannot tell them apart.
      m = matcher.add(
        _at(s.isEven ? 5 : 8, s * 5.0),
        accuracy: 10,
        at: _t0.add(Duration(seconds: s)),
      );
    }
    expect(m!.alongLeg, closeTo(500, 40));
  });

  test('one wild fix is noise; a different street is off the route', () {
    final tracker = TripTracker(_trip());
    TripUpdate? feed(int s, LatLng p) =>
        tracker.add(p, accuracy: 10, at: _t0.add(Duration(seconds: s)));
    for (var s = 0; s <= 60; s++) {
      feed(s, _at(0, s * 5.0));
    }
    expect(feed(61, _at(150, 305))!.onRoute, isTrue);
    expect(feed(62, _at(0, 310))!.onRoute, isTrue);
    TripUpdate? u;
    for (var s = 63; s <= 110; s++) {
      u = feed(s, _at((s - 62) * 6.0, 310)) ?? u;
    }
    expect(u!.onRoute, isFalse);
  });

  test('a jam delays the arrival, less the farther away the road is', () {
    final pace = PaceEstimator(plannedPace: 0.2); // 5 m/s
    expect(pace.timeFor(1000).inSeconds, 200);
    for (var i = 0; i < 60; i++) {
      pace.observe(5, const Duration(seconds: 5)); // 1 m/s
    }
    final near = pace.timeFor(500).inSeconds / 100;
    final far = pace.timeFor(15000).inSeconds / 3000;
    expect(near, greaterThan(1.5));
    expect(far, lessThan(near));
  });

  group('at the stop', () {
    TripTracker tracker([Itinerary? trip]) => TripTracker(trip ?? _trip());

    test('standing there is not being on the bus, and the wait counts', () {
      final t = tracker();
      final rnd = math.Random(3);
      TripUpdate? u;
      for (var s = 0; s <= 120; s += 2) {
        u = t.add(
          _at(rnd.nextDouble() * 16 - 8, rnd.nextDouble() * 16 - 8),
          accuracy: 8,
          at: _t0.add(Duration(seconds: s)),
        );
        expect(u!.aboard, isFalse);
      }
      // 2 of the 4 planned minutes gone: 3 left for a bus every 8, then
      // 10 of ride and 2:30 on foot.
      final left = u!.arrival.difference(_t0.add(const Duration(minutes: 2)));
      expect(left.inSeconds, closeTo(180 + 600 + 150, 40));
    });

    test('a bus that is late is still expected, not already here', () {
      final t = tracker();
      TripUpdate? u;
      for (var s = 0; s <= 1800; s += 10) {
        u = t.add(_at(0, 0), accuracy: 8, at: _t0.add(Duration(seconds: s)));
      }
      final left = u!.arrival.difference(_t0.add(const Duration(minutes: 30)));
      expect(left.inSeconds, closeTo(60 + 600 + 150, 40));
    });

    TripUpdate? go(double speed, double meters) {
      final t = tracker();
      TripUpdate? u;
      for (var s = 0; s < 20; s++) {
        t.add(_at(0, 0), accuracy: 8, at: _t0.add(Duration(seconds: s)));
      }
      for (var s = 0; s * speed <= meters; s++) {
        u = t.add(
          _at(0, s * speed),
          accuracy: 8,
          at: _t0.add(Duration(seconds: 20 + s)),
        );
      }
      return u;
    }

    test('walking along the avenue is not riding', () {
      expect(go(1.4, 300)!.aboard, isFalse);
    });

    test('leaving at the speed of a bus is', () {
      expect(go(7, 160)!.aboard, isTrue);
    });

    test('so is getting far, however slow the jam', () {
      expect(go(1.6, 420)!.aboard, isTrue);
    });

    test('before the first bus it waits for the service to begin', () {
      final line = TransitLine.fromJson({
        'id': 'x',
        'code': 'X',
        'mode': 'bus_urbano',
        'operator': 'X',
        'stopIds': ['s0', 's6'],
        'schedule': {
          for (final d in ['weekday', 'saturday', 'sunday'])
            d: {'start': '05:30', 'end': '22:00'},
        },
      });
      final first = DateTime(2027, 1, 5, 5, 30);
      final u = tracker(_trip(line: line, starts: first))
          .add(_at(0, 0), accuracy: 8, at: DateTime(2027, 1, 4, 23, 24));
      expect(u!.arrival, first.add(const Duration(seconds: 840 + 150)));
    });
  });

  test('measures the wait only when it saw the rider reach the stop', () {
    // Walk 300 m to the first stop, wait 3 min, ride.
    final trip = _trip();
    final start = _stop('origin', _at(-300, 0));
    final access = Leg(
      type: LegType.walk,
      from: start,
      to: trip.legs.first.from,
      path: [start.position, _at(0, 0)],
      duration: const Duration(seconds: 215),
      startTime: _t0,
      distanceMeters: 300,
    );
    final tracker = TripTracker(
      Itinerary(
        legs: [access, ...trip.legs],
        duration: trip.duration + access.duration,
        cost: 0.4,
        transfers: 0,
        walkMeters: 500,
        departAt: _t0,
      ),
    );
    var t = 0;
    void feed(LatLng p, int seconds) {
      tracker.add(p, accuracy: 8, at: _t0.add(Duration(seconds: t)));
      t += seconds;
    }

    for (var x = -300.0; x < 0; x += 7) {
      feed(_at(x, 0), 5);
    }
    for (var i = 0; i < 36; i++) {
      feed(_at(0, 0), 5);
    }
    for (var m = 0.0; m <= 3000; m += 15) {
      feed(_at(0, m), 3);
    }
    tracker.finish();
    final ride = tracker.takeObservations().single;
    expect(ride.waited!.inSeconds, closeTo(180, 45));
  });

  test('reports what a ride took, once, without the wait', () {
    final tracker = TripTracker(_trip());
    var t = 0;
    for (; t < 180; t += 5) {
      tracker.add(_at(0, 0), accuracy: 8, at: _t0.add(Duration(seconds: t)));
    }
    for (var m = 0.0; m <= 3000; m += 15, t += 6) {
      tracker.add(_at(0, m), accuracy: 8, at: _t0.add(Duration(seconds: t)));
    }
    tracker.finish();
    final ride = tracker.takeObservations().single;
    final ratio = ride.observed.inSeconds / ride.planned.inSeconds;
    expect(ratio, closeTo(2, 0.15)); // 2.5 m/s instead of 5
    expect(ride.waited, isNull);
    expect(tracker.takeObservations(), isEmpty);
  });
}
