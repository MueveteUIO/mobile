import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:movilidad_uio/data/models/models.dart';
import 'package:movilidad_uio/features/routing/domain/routing.dart';
import 'package:movilidad_uio/features/routing/domain/rider_choice.dart';
import 'package:movilidad_uio/features/routing/domain/service_times.dart';

import 'fixtures/fixtures.dart';

final _peak = DateTime(2027, 1, 4, 7, 30);

Itinerary _option({
  required int ride,
  int wait = 5,
  int walk = 5,
  int transfers = 0,
  double cost = 0.4,
}) {
  const s = Stop(id: 's', name: 's', position: LatLng(0, 0), modes: []);
  return Itinerary(
    legs: [
      Leg(
        type: LegType.walk,
        from: s,
        to: s,
        path: const [],
        duration: Duration(minutes: walk),
        startTime: _peak,
      ),
      Leg(
        type: LegType.ride,
        from: s,
        to: s,
        path: const [],
        duration: Duration(minutes: ride + wait),
        wait: Duration(minutes: wait),
        startTime: _peak,
      ),
    ],
    duration: Duration(minutes: ride + wait + walk),
    cost: cost,
    transfers: transfers,
    walkMeters: walk * 80,
    departAt: _peak,
  );
}

void main() {
  final lines = miniNetwork().lines;
  final a = lines.first;
  final b = lines.firstWhere((l) => l.mode != a.mode);

  group('expected wait', () {
    test('irregular service waits longer than half the headway', () {
      const times = TimetableTimes();
      for (final l in lines) {
        final half = l.headway.minutesAt(_peak) * 30;
        expect(times.waitSeconds(l, _peak), greaterThan(half));
        expect(times.waitSeconds(l, _peak), lessThan(half * 1.6));
      }
    });

    test('several lines on the same stretch come sooner than any alone', () {
      expect(combinedWait([600, 600]), 300);
      expect(combinedWait([600, 300]), closeTo(200, 1e-9));
      expect(combinedWait([420]), closeTo(420, 1e-9));
    });
  });

  group('learned times', () {
    void ride(LearnedTimes t, TransitLine l, double ratio, [int n = 1]) {
      for (var i = 0; i < n; i++) {
        t.learnRide(
          l,
          _peak,
          planned: const Duration(seconds: 1000),
          observed: Duration(seconds: (1000 * ratio).round()),
        );
      }
    }

    test('one odd trip barely moves the plan; a habit does', () {
      final once = LearnedTimes(), often = LearnedTimes();
      ride(once, a, 1.5);
      ride(often, a, 1.5, 30);
      expect(once.rideFactor(a, _peak), inExclusiveRange(1.0, 1.35));
      expect(often.rideFactor(a, _peak), closeTo(1.5, 0.05));
    });

    test('other lines inherit a little; absurd observations are ignored', () {
      final t = LearnedTimes();
      ride(t, a, 1.5, 30);
      final other = t.rideFactor(b, _peak);
      expect(other, greaterThan(1));
      expect(other, lessThan(t.rideFactor(a, _peak)));
      final before = t.rideFactor(a, _peak);
      ride(t, a, 9, 20);
      expect(t.rideFactor(a, _peak), before);
    });

    test('waits converge to their mean, not to the mean of their logs', () {
      final t = LearnedTimes();
      final planned = t.base.waitSeconds(a, _peak);
      // Exponential waits (random arrivals) with the planned mean.
      final rnd = math.Random(3);
      for (var i = 0; i < 400; i++) {
        t.learnWait(
          a,
          _peak,
          planned: Duration(seconds: planned.round()),
          observed: Duration(
            seconds: (-planned * math.log(1 - rnd.nextDouble())).round(),
          ),
        );
      }
      expect(t.waitSeconds(a, _peak) / planned, closeTo(1, 0.25));
    });

    test('survives a restart and a corrupted store', () {
      final t = LearnedTimes();
      ride(t, a, 1.3, 10);
      final back = LearnedTimes.fromJson(t.toJson());
      expect(back.rideFactor(a, _peak), closeTo(t.rideFactor(a, _peak), 0.001));
      final bad = LearnedTimes.fromJson({
        'ride': 'x',
        'wait': [double.nan, 1],
      });
      expect(bad.rideFactor(a, _peak), 1);
    });
  });

  group('rider choice', () {
    final direct = _option(ride: 45);
    final fast = _option(ride: 27, transfers: 2, wait: 9, cost: 0.8);

    test('a rider who keeps picking the fast trip gets it first', () {
      final me = RiderChoice();
      expect(me.rank([fast, direct]).first, direct);
      for (var i = 0; i < 40; i++) {
        me.learn(fast, [direct, fast]);
      }
      expect(me.rank([fast, direct]).first, fast);
    });

    test('weights stay positive and bounded whatever is picked', () {
      final me = RiderChoice();
      for (var i = 0; i < 500; i++) {
        me.learn(fast, [direct, fast]);
      }
      for (var i = 0; i < me.weights.length; i++) {
        expect(me.weights[i], greaterThanOrEqualTo(RiderChoice.start[i] / 4));
        expect(me.weights[i], lessThanOrEqualTo(RiderChoice.start[i] * 4));
      }
    });

    test('a single option teaches nothing', () {
      final me = RiderChoice()..learn(direct, [direct]);
      expect(me.weights, RiderChoice.start);
    });
  });
}
