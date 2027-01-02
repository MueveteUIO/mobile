import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:muevete_uio/data/models/models.dart';
import 'package:muevete_uio/features/routing/application/route_query.dart';
import 'package:muevete_uio/features/routing/domain/routing.dart';
import 'package:muevete_uio/features/routing/domain/rider_choice.dart';
import 'package:muevete_uio/features/routing/domain/service_times.dart';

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
  final [a, b, ...] = [
    for (final mode in [TransitMode.trolebus, TransitMode.ecovia])
      lines.firstWhere((l) => l.mode == mode),
  ];

  group('what earns a place in the list', () {
    test('one more bus or more money has to buy more than two minutes', () {
      final plain = _option(ride: 60);
      expect(plain.outdoes(_option(ride: 58, transfers: 1)), isTrue);
      expect(plain.outdoes(_option(ride: 58, cost: 0.9)), isTrue);
      expect(plain.outdoes(_option(ride: 50, transfers: 1)), isFalse);
      expect(plain.outdoes(_option(ride: 58)), isFalse, reason: 'sooner');
      expect(plain.outdoes(_option(ride: 58, cost: 0.2)), isFalse);
    });

    test('one badge says that a way wins at everything', () {
      final slow = _option(ride: 60, transfers: 1, cost: 0.8);
      final all = _option(ride: 50);
      expect(winLabels(winners([slow, all]), all), ['La mejor en todo']);
      expect(winLabels(winners([slow, all]), slow), isEmpty);
      final dear = _option(ride: 30, cost: 1.1);
      final win = winners([all, dear]);
      expect(winLabels(win, dear), contains('Más rápida'));
      expect(winLabels(win, all), contains('Más barata'));
    });

    test('nor is it traded for a walk that somebody may not want', () {
      final walks = _option(ride: 50, walk: 20);
      expect(walks.outdoes(_option(ride: 63, transfers: 1)), isFalse);
    });
  });

  test('the quickest of the same minutes is the simplest', () {
    // Twenty seconds nobody sees do not pay for another bus.
    final plain = _option(ride: 50);
    final dear = _option(ride: 50, transfers: 1, cost: 0.9);
    final hasty = Itinerary(
      legs: dear.legs,
      duration: dear.duration - const Duration(seconds: 20),
      cost: dear.cost,
      transfers: dear.transfers,
      walkMeters: dear.walkMeters,
      departAt: dear.departAt,
    );
    for (final criterion in [RouteCriterion.fastest, RouteCriterion.cheapest]) {
      final items = [hasty, plain];
      sortItineraries(items, criterion);
      expect(items.first, same(plain), reason: criterion.name);
    }
  });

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
      double wait(List<double> waits) => whicheverFirst([
        for (final w in waits) (line: w, wait: w, ride: 900.0),
      ]).wait;
      expect(wait([600, 600]), closeTo(300, 1e-9));
      expect(wait([600, 300]), closeTo(200, 1e-9));
      expect(wait([420]), closeTo(420, 1e-9));
    });

    test('a line that goes round about is let go by', () {
      const quick = (line: 'quick', wait: 300.0, ride: 600.0);
      const fair = (line: 'fair', wait: 300.0, ride: 800.0);
      const slow = (line: 'slow', wait: 60.0, ride: 1500.0);
      final best = whicheverFirst([slow, fair, quick]);
      expect(best.taken, ['quick', 'fair']);
      expect(best.wait, closeTo(150, 1e-9));
      expect(best.ride, closeTo(700, 1e-9));
      // Waiting for the quick one alone would take 900 s, and so on.
      expect(best.wait + best.ride, lessThan(900));
    });

    test('a slow line is taken when the quick one hardly ever comes', () {
      const rare = (line: 'rare', wait: 1800.0, ride: 600.0);
      const slow = (line: 'slow', wait: 300.0, ride: 1200.0);
      expect(whicheverFirst([rare, slow]).taken, ['rare', 'slow']);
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

    test('a daily commute says little about the rest of the network', () {
      final bus = lines.firstWhere((l) => l.mode == TransitMode.busUrbano);
      final metro = lines.firstWhere((l) => l.mode == TransitMode.metro);
      final eco = lines.firstWhere((l) => l.mode == TransitMode.ecovia);
      final t = LearnedTimes();
      ride(t, bus, 0.6, 60);
      expect(t.rideFactor(bus, _peak), closeTo(0.6, 0.03));
      expect(t.rideFactor(eco, _peak), inExclusiveRange(0.8, 1));
      // It runs under the traffic.
      expect(t.rideFactor(metro, _peak), 1);

      final under = LearnedTimes();
      ride(under, metro, 1.4, 60);
      expect(under.rideFactor(metro, _peak), closeTo(1.4, 0.03));
      expect(under.rideFactor(bus, _peak), 1);

      // The same after closing the app.
      final again = LearnedTimes.fromJson(t.toJson());
      expect(
        again.rideFactor(eco, _peak),
        closeTo(t.rideFactor(eco, _peak), 1e-3),
      );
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
