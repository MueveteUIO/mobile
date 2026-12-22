import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:muevete_uio/data/models/models.dart';
import 'package:muevete_uio/features/routing/domain/itinerary.dart';
import 'package:muevete_uio/features/tracking/domain/pace_estimator.dart';
import 'package:muevete_uio/features/tracking/domain/route_matcher.dart';
import 'package:muevete_uio/features/tracking/domain/trip_tracker.dart';

import 'fixtures/straight_trip.dart';

void main() {
  test('follows a noisy ride without ever going back a stop', () {
    final rnd = math.Random(7);
    double noise() => (rnd.nextDouble() + rnd.nextDouble() - 1) * 25;
    final tracker = TripTracker(straightTrip());
    var stops = 7;
    TripUpdate? last;
    for (var s = 0; s <= 600; s += 2) {
      final u = tracker.add(
        metres(noise(), s * 5.0 + noise()),
        accuracy: 15,
        at: tripStart.add(Duration(seconds: s)),
      );
      if (u == null || u.legIndex != 0) continue;
      expect(u.stopsLeft, lessThanOrEqualTo(stops));
      expect(u.onRoute, isTrue);
      stops = u.stopsLeft;
      last = u;
    }
    expect(stops, lessThanOrEqualTo(1));
    final planned = tripStart.add(const Duration(seconds: 750));
    expect(last!.arrival.difference(planned).inSeconds.abs(), lessThan(45));
  });

  test('on an out-and-back street it keeps the direction of travel', () {
    // 1 km north, back 12 m to the side, then on: both halves overlap.
    final path = [
      metres(0, 0),
      metres(0, 1000),
      metres(12, 1000),
      metres(12, 0),
    ];
    final matcher = RouteMatcher(straightTrip(path: path).legs);
    RouteMatch? m;
    for (var s = 0; s <= 100; s++) {
      // Drawn halfway: the nearest point alone cannot tell them apart.
      m = matcher.add(
        metres(s.isEven ? 5 : 8, s * 5.0),
        accuracy: 10,
        at: tripStart.add(Duration(seconds: s)),
      );
    }
    expect(m!.alongLeg, closeTo(500, 40));
  });

  test('one wild fix is noise; a different street is off the route', () {
    final tracker = TripTracker(straightTrip());
    TripUpdate? feed(int s, LatLng p) =>
        tracker.add(p, accuracy: 10, at: tripStart.add(Duration(seconds: s)));
    for (var s = 0; s <= 60; s++) {
      feed(s, metres(0, s * 5.0));
    }
    expect(feed(61, metres(150, 305))!.onRoute, isTrue);
    expect(feed(62, metres(0, 310))!.onRoute, isTrue);
    TripUpdate? u;
    for (var s = 63; s <= 110; s++) {
      u = feed(s, metres((s - 62) * 6.0, 310)) ?? u;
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

  group('on foot', () {
    /// 600 m north at 5 km/h.
    Itinerary walk() {
      final from = namedStop('a', metres(0, 0));
      final to = namedStop('b', metres(0, 600));
      final leg = Leg(
        type: LegType.walk,
        from: from,
        to: to,
        path: [from.position, to.position],
        duration: const Duration(seconds: 432),
        startTime: tripStart,
        distanceMeters: 600,
      );
      return Itinerary(
        legs: [leg],
        duration: leg.duration,
        cost: 0,
        transfers: 0,
        walkMeters: 600,
        departAt: tripStart,
      );
    }

    /// Feeds a fix every 2 s; [north] says how far the rider is at a second.
    TripUpdate follow(double Function(int s) north, int seconds) {
      final rnd = math.Random(5);
      final t = TripTracker(walk());
      late TripUpdate u;
      for (var s = 0; s <= seconds; s += 2) {
        u = t.add(
          metres(rnd.nextDouble() * 10 - 5, north(s) + rnd.nextDouble() * 10),
          accuracy: 8,
          at: tripStart.add(Duration(seconds: s)),
        )!;
      }
      return u;
    }

    double left(TripUpdate u) => u.timeLeftInLeg.inSeconds.toDouble();

    test('not setting off yet does not make the walk longer', () {
      expect(left(follow((_) => 0, 540)), closeTo(432, 15));
    });

    test('nor does a stop on the way', () {
      // Halfway there, then ten minutes in a shop.
      final u = follow((s) => math.min(300, s * 1.39), 216 + 600);
      expect(left(u), closeTo(216, 30));
    });

    test('walking slowly does', () {
      // Halfway at both speeds; the plan still weighs more than 300 m.
      final planned = left(follow((s) => s * 1.39, 216));
      final slow = left(follow((s) => s * 0.7, 428));
      expect(slow, greaterThan(planned * 1.1));
    });
  });

  group('at the stop', () {
    TripTracker tracker([Itinerary? trip]) =>
        TripTracker(trip ?? straightTrip());

    test('standing there is not being on the bus, and the wait counts', () {
      final t = tracker();
      final rnd = math.Random(3);
      TripUpdate? u;
      for (var s = 0; s <= 120; s += 2) {
        u = t.add(
          metres(rnd.nextDouble() * 16 - 8, rnd.nextDouble() * 16 - 8),
          accuracy: 8,
          at: tripStart.add(Duration(seconds: s)),
        );
        expect(u!.aboard, isFalse);
      }
      // 2 of the 4 planned minutes gone: 3 left for a bus every 8, then
      // 10 of ride and 2:30 on foot.
      final left = u!.arrival.difference(
        tripStart.add(const Duration(minutes: 2)),
      );
      expect(left.inSeconds, closeTo(180 + 600 + 150, 40));
    });

    test('a bus that is late is still expected, not already here', () {
      final t = tracker();
      TripUpdate? u;
      for (var s = 0; s <= 1800; s += 10) {
        u = t.add(
          metres(0, 0),
          accuracy: 8,
          at: tripStart.add(Duration(seconds: s)),
        );
      }
      final left = u!.arrival.difference(
        tripStart.add(const Duration(minutes: 30)),
      );
      expect(left.inSeconds, closeTo(60 + 600 + 150, 40));
    });

    TripUpdate? go(double speed, double meters) {
      final t = tracker();
      TripUpdate? u;
      for (var s = 0; s < 20; s++) {
        t.add(
          metres(0, 0),
          accuracy: 8,
          at: tripStart.add(Duration(seconds: s)),
        );
      }
      for (var s = 0; s * speed <= meters; s++) {
        u = t.add(
          metres(0, s * speed),
          accuracy: 8,
          at: tripStart.add(Duration(seconds: 20 + s)),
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
      final u = tracker(straightTrip(line: line, starts: first))
          .add(metres(0, 0), accuracy: 8, at: DateTime(2027, 1, 4, 23, 24));
      expect(u!.arrival, first.add(const Duration(seconds: 840 + 150)));
    });
  });

  test('measures the wait only when it saw the rider reach the stop', () {
    // Walk 300 m to the first stop, wait 3 min, ride.
    final trip = straightTrip();
    final start = namedStop('origin', metres(-300, 0));
    final access = Leg(
      type: LegType.walk,
      from: start,
      to: trip.legs.first.from,
      path: [start.position, metres(0, 0)],
      duration: const Duration(seconds: 215),
      startTime: tripStart,
      distanceMeters: 300,
    );
    final tracker = TripTracker(
      Itinerary(
        legs: [access, ...trip.legs],
        duration: trip.duration + access.duration,
        cost: 0.4,
        transfers: 0,
        walkMeters: 500,
        departAt: tripStart,
      ),
    );
    var t = 0;
    void feed(LatLng p, int seconds) {
      tracker.add(p, accuracy: 8, at: tripStart.add(Duration(seconds: t)));
      t += seconds;
    }

    for (var x = -300.0; x < 0; x += 7) {
      feed(metres(x, 0), 5);
    }
    for (var i = 0; i < 36; i++) {
      feed(metres(0, 0), 5);
    }
    for (var m = 0.0; m <= 3000; m += 15) {
      feed(metres(0, m), 3);
    }
    tracker.finish();
    final ride = tracker.takeObservations().single;
    expect(ride.waited!.inSeconds, closeTo(180, 45));
  });

  test('reports what a ride took, once, without the wait', () {
    final tracker = TripTracker(straightTrip());
    var t = 0;
    for (; t < 180; t += 5) {
      tracker.add(
        metres(0, 0),
        accuracy: 8,
        at: tripStart.add(Duration(seconds: t)),
      );
    }
    for (var m = 0.0; m <= 3000; m += 15, t += 6) {
      tracker.add(
        metres(0, m),
        accuracy: 8,
        at: tripStart.add(Duration(seconds: t)),
      );
    }
    tracker.finish();
    final ride = tracker.takeObservations().single;
    final ratio = ride.observed.inSeconds / ride.planned.inSeconds;
    expect(ratio, closeTo(2, 0.15)); // 2.5 m/s instead of 5
    expect(ride.waited, isNull);
    expect(tracker.takeObservations(), isEmpty);
  });
}
