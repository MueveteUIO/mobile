import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:muevete_uio/core/geo/geo.dart';
import 'package:muevete_uio/features/routing/application/trip_progress.dart';
import 'package:muevete_uio/features/routing/domain/routing.dart';
import 'package:muevete_uio/features/tracking/application/trip_alerts.dart';
import 'package:muevete_uio/features/tracking/application/trip_follower.dart';
import 'package:muevete_uio/features/tracking/domain/ride_finder.dart';

import 'fixtures/crossing.dart';
import 'fixtures/straight_trip.dart';

void main() {
  final graph = NetworkGraph.build(
    crossingNetwork(),
    config: const RoutingConfig(),
  );
  final finder = RideFinder(graph);
  final planner = RaptorRoutePlanner(graph);

  /// The bus of [line] that has [along] metres behind.
  Aboard on(String line, double along, {bool back = false}) => Aboard.any([
    (
      pattern: graph.patterns.firstWhere(
        (p) => p.line.id == line && p.reversed == back,
      ),
      along: along,
    ),
  ], graph.stops)!;

  List<Itinerary> plan(LatLng from, LatLng to, {Aboard? aboard}) =>
      planner.planSync(
        origin: from,
        destination: to,
        departAt: tripStart,
        aboard: aboard,
      );

  group('a plan that begins on a bus', () {
    test('the bus that already goes there is not left', () {
      final best = plan(
        metres(0, 1200),
        metres(0, 6000),
        aboard: on('azul', 1200),
      ).first;
      final ride = best.legs.first;
      expect(best.startsAboard, isTrue);
      expect(ride.to.id, 'n12');
      expect(ride.from.id, 'origin');
      expect(ride.intermediate.first.id, 'n3');
      expect(ride.path.first.latitude, closeTo(metres(0, 1200).latitude, 1e-4));
      expect(ride.distanceMeters, closeTo(4800, 10));
      expect(ride.wait, Duration.zero);
      expect(best.cost, 0, reason: 'it is paid');
      expect(best.transfers, 0);
      expect(best.walkMeters, lessThan(15));
    });

    test('the other way: off at the next stop, and back', () {
      final best = plan(
        metres(0, 2800),
        metres(0, 6000),
        aboard: on('azul', 3200, back: true),
      ).first;
      final [off, back, ...] = best.legs;
      expect(off.to.id, 'n5');
      expect(off.cost, 0);
      expect((back.line!.id, back.from.id, back.to.id), ('azul', 'n5', 'n12'));
      expect(back.wait, greaterThan(Duration.zero));
      expect(best.cost, 0.35, reason: 'another bus, another fare');
      expect(best.transfers, 1);
    });

    test('off where it leaves the way, not before', () {
      final best = plan(
        metres(0, 700),
        metres(0, 6000),
        aboard: on('verde', 700),
      ).first;
      final rides = best.legs.where((l) => l.type == LegType.ride).toList();
      expect(rides, hasLength(2));
      expect(['n2', 'n3', 'n4'], contains(rides.first.to.id));
      expect(rides.last.to.id, 'n12');
    });

    test('close to the place, the rest is on foot', () {
      final best = plan(
        metres(0, 1200),
        metres(150, 2500),
        aboard: on('azul', 1200),
      ).first;
      expect(best.legs, hasLength(2));
      expect(best.legs.first.to.id, 'n5');
      expect(best.legs.last.type, LegType.walk);
      expect(best.legs.last.distanceMeters, lessThan(300));
    });

    test('one step less: nobody waits for the bus they are on', () {
      final trip = plan(
        metres(0, 1200),
        metres(0, 6000),
        aboard: on('azul', 1200),
      ).first;
      final steps = TripPlan(trip).steps;
      expect(steps.first.kind, TripStepKind.ride);
      expect(steps.first.target.id, 'n3');
    });
  });

  group('which stops the rider may get off at', () {
    ({RoutePattern pattern, double along}) bus(String line, double along) => (
      pattern: graph.patterns.firstWhere(
        (p) => p.line.id == line && !p.reversed,
      ),
      along: along,
    );
    List<String> stops(Aboard? a) => [
      for (final i in a?.stops ?? const <int>[])
        graph.stops[a!.pattern.stops[i]].id,
    ];

    test('of two buses, the ones they share', () {
      final a = Aboard.any([bus('azul', 700), bus('verde', 700)], graph.stops);
      expect(stops(a), ['n2', 'n3', 'n4']);
    });
    test('there is no time to get off at a stop that is right there', () {
      final a = Aboard.any([bus('azul', 930)], graph.stops);
      expect(stops(a).first, 'n3');
    });
    test('none at the end of the route', () {
      expect(Aboard.any([bus('azul', 5950)], graph.stops), isNull);
      expect(Aboard.any(const [], graph.stops), isNull);
    });
  });

  group('the bus the rider took', () {
    late TripFollower f;
    late DateTime now;

    void set(Itinerary trip) {
      f = TripFollower(trip, walks: const StraightWalks())..buses = finder;
      now = tripStart;
    }

    /// Goes through [way] at [speed] m/s, a fix each second. What it gets to
    /// know on the way, with the metres gone by then.
    List<(TripCue, int)> go(List<LatLng> way, double speed) {
      final cues = <(TripCue, int)>[];
      var gone = 0.0;
      for (var i = 1; i < way.length; i++) {
        final length = GeoUtils.haversine(way[i - 1], way[i]);
        final seconds = (length / speed).ceil();
        for (var s = 1; s <= seconds; s++) {
          now = now.add(const Duration(seconds: 1));
          f.add(
            GeoUtils.lerp(way[i - 1], way[i], s / seconds),
            accuracy: 8,
            at: now,
          );
          final cue = f.wrongBus;
          if (cue != null && cue != cues.lastOrNull?.$1) {
            cues.add((cue, (gone + length * s / seconds).round()));
          }
        }
        gone += length;
      }
      return cues;
    }

    void stay(LatLng p, int seconds) {
      for (var s = 0; s < seconds; s++) {
        now = now.add(const Duration(seconds: 1));
        f.add(p, accuracy: 8, at: now);
      }
    }

    /// From 80 m west of the stop `n6` to the north end.
    Itinerary north() => plan(metres(-80, 3000), metres(0, 6000)).first;

    /// The one above, already waiting at its stop.
    void wait() {
      set(north());
      go([metres(-80, 3000), metres(0, 3000)], 1.3);
      stay(metres(0, 3000), 60);
      expect(f.current?.kind, TripStepKind.board);
    }

    test('theirs, but the other way: known in a few blocks', () {
      wait();
      final cues = go([metres(0, 3000), metres(0, 2550)], 8);
      final (cue, meters) = cues.single;
      expect(cue, TripCue.backwards);
      expect(meters, lessThan(420));
      expect(f.lost, isTrue);
      expect(f.alert, isNull, reason: 'there is no stop to name yet');

      final here = metres(0, 2550);
      final next = plan(here, metres(0, 6000), aboard: f.aboardAt(here)).first;
      f.follow(next);
      expect(f.lost, isFalse);
      expect(f.wrongBus, TripCue.backwards, reason: 'still on it');
      expect(f.alert?.cue, TripCue.backwards);
      expect(f.alert?.stop.id, 'n4');
      expect(cueWords(f.alert!), (
        'Parece que vas en sentido contrario',
        'Bájate en n4',
      ));

      // Off there, across the street and back.
      go([here, metres(0, 2000)], 8);
      stay(metres(0, 2000), 60);
      expect(f.current?.kind, TripStepKind.board);
      expect(f.wrongBus, isNull);
      expect(go([metres(0, 2000), metres(0, 5900)], 8), isEmpty);
      expect(f.lost, isFalse);
      expect(f.itinerary, same(next));
    });

    test('theirs, the right way: nothing to say', () {
      wait();
      expect(go([metres(0, 3000), metres(0, 5900)], 8), isEmpty);
      expect(f.lost, isFalse);
    });

    test('another one, once it turns', () {
      set(plan(metres(-80, 500), metres(0, 6000)).first);
      go([metres(-80, 500), metres(0, 500)], 1.3);
      stay(metres(0, 500), 60);
      // On the avenue the green one is as good as the blue one.
      expect(go([metres(0, 500), metres(0, 2000)], 8), isEmpty);
      final cues = go([metres(0, 2000), metres(900, 2000)], 8);
      final (cue, meters) = cues.single;
      expect(cue, TripCue.otherBus);
      expect(meters, lessThan(600));

      final here = metres(900, 2000);
      f.follow(plan(here, metres(0, 6000), aboard: f.aboardAt(here)).first);
      expect(f.alert?.cue, TripCue.otherBus);
      expect(f.alert?.stop.id, 'e3', reason: 'e2 is right there');
    });

    test('a detour by streets without buses is only a detour', () {
      wait();
      expect(
        go([
          metres(0, 3000),
          metres(0, 3600),
          metres(350, 3600),
          metres(350, 4600),
          metres(0, 4600),
          metres(0, 5900),
        ], 8),
        isEmpty,
      );
    });

    test('a bus to the stop, instead of walking there', () {
      final trip = north();
      final walk = trip.legs.first;
      final from = namedStop('origin', metres(0, 1000));
      set(
        Itinerary(
          legs: [
            Leg(
              type: LegType.walk,
              from: from,
              to: walk.to,
              path: [from.position, walk.to.position],
              duration: const Duration(minutes: 28),
              startTime: tripStart,
              distanceMeters: 2000,
            ),
            ...trip.legs.skip(1),
          ],
          duration: trip.duration,
          cost: trip.cost,
          transfers: 0,
          walkMeters: 2000,
          departAt: tripStart,
        ),
      );
      stay(metres(0, 1000), 60);
      expect(go([metres(0, 1000), metres(0, 2900)], 8), isEmpty);
    });

    test('by car, where no bus goes, it says nothing of buses', () {
      wait();
      expect(
        go([metres(0, 3000), metres(-900, 3000), metres(-900, 1500)], 10),
        isEmpty,
      );
    });

    test('off the bus, the way it took is forgotten', () {
      wait();
      go([metres(0, 3000), metres(0, 2550)], 8);
      expect(f.lost, isTrue);
      stay(metres(0, 2550), 90);
      go([metres(0, 2550), metres(0, 2600)], 1.3);
      expect(f.wrongBus, isNull);
      expect(f.aboardAt(metres(0, 2600)), isNull);
    });
  });
}
