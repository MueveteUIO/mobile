// The trip moving forward on its own: what counts as passing a stop and
// when the rider is told to get off.

import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:muevete_uio/core/geo/geo.dart';
import 'package:muevete_uio/features/routing/application/trip_progress.dart';
import 'package:muevete_uio/features/routing/domain/routing.dart';
import 'package:muevete_uio/features/tracking/application/trip_follower.dart';

import 'fixtures/fixtures.dart';
import 'fixtures/straight_trip.dart';

void main() {
  test('warns two stops before, then at the last one, once each', () {
    final f = TripFollower(straightTrip());
    final cues = <TripCue>[];
    // At the first stop, then on the bus at 8 m/s.
    for (var s = 0; s <= 375; s++) {
      final passed = f.add(
        metres(0, s * 8.0),
        accuracy: 8,
        at: tripStart.add(Duration(seconds: s)),
      );
      if (passed.isEmpty) continue;
      if (f.alert case final a?) {
        cues.add(a.cue);
        expect(a.stop.id, 's6');
      }
    }
    expect(cues, [TripCue.prepare, TripCue.getOff]);
    expect(f.current?.kind, TripStepKind.walk);
  });

  test('GPS back with the bus already at the stop: get off here', () {
    final f = TripFollower(straightTrip());
    for (var s = 0; s <= 100; s++) {
      f.add(
        metres(0, s * 8.0),
        accuracy: 8,
        at: tripStart.add(Duration(seconds: s)),
      );
    }
    expect(f.current?.target.id, 's2');
    // A tunnel until the last stop: both warnings were lost on the way.
    f.add(
      metres(0, 2990),
      accuracy: 8,
      at: tripStart.add(const Duration(seconds: 374)),
    );
    expect(f.alert, (
      cue: TripCue.here,
      stop: f.itinerary.legs.first.to,
      estimated: false,
      left: null,
    ));
  });

  /// Rides [f] at 8 m/s up to [end] metres, and says how far the stop to get
  /// off at was when each cue came. No fix between [from] and [to].
  Map<TripCue, ({int left, TripAlert alert})> ride(
    TripFollower f,
    double end, {
    double from = double.infinity,
    double to = double.infinity,
  }) {
    final cues = <TripCue, ({int left, TripAlert alert})>{};
    final stop = f.itinerary.legs.first.distanceMeters;
    for (var s = 0; s * 8 <= end; s++) {
      final along = s * 8.0, at = tripStart.add(Duration(seconds: s));
      if (along < from || along > to) {
        f.add(metres(0, along), accuracy: 8, at: at);
      } else if (s % 5 == 0) {
        f.tick(at);
      }
      if (f.alert case final a?) {
        cues.putIfAbsent(a.cue, () => (left: (stop - along).round(), alert: a));
      }
    }
    return cues;
  }

  test('a far last stop: "get off" waits until it is near', () {
    // The last kilometre has no stop.
    var cues = ride(TripFollower(straightTrip(last: 3500)), 3400);
    expect(cues.keys, [TripCue.prepare, TripCue.getOff]);
    expect(cues[TripCue.prepare]!.left, closeTo(1500, 60));
    expect(cues[TripCue.getOff]!.left, inInclusiveRange(590, 1000));

    // Nor have the last five and a half: some must be missing from the map.
    cues = ride(TripFollower(straightTrip(last: 8000)), 7900);
    expect(cues.keys, [TripCue.prepare, TripCue.getOff]);
    expect(cues[TripCue.prepare]!.left, inInclusiveRange(1400, 2500));
    expect(cues[TripCue.prepare]!.alert.left, isNotNull);
    expect(cues[TripCue.getOff]!.left, inInclusiveRange(590, 1000));
    expect(cues[TripCue.getOff]!.alert.estimated, isFalse);
  });

  test('without GPS at the end, the time tells', () {
    final f = TripFollower(straightTrip());
    final cues = ride(f, 2900, from: 1200);
    expect(f.current?.target.id, 's3');
    expect(cues.keys, [TripCue.prepare, TripCue.getOff]);
    expect(cues[TripCue.getOff]!.left, inInclusiveRange(300, 1500));
    expect(cues[TripCue.getOff]!.alert.estimated, isTrue);
    // It was a jam: no hurry yet.
    f.add(
      metres(0, 1300),
      accuracy: 8,
      at: tripStart.add(const Duration(seconds: 400)),
    );
    expect(f.alert?.cue, isNot(TripCue.getOff));
    expect(f.stopEstimated, isFalse);
  });

  test('a trip from the stop itself starts by boarding', () {
    TripFollower from(double metresAway) {
      final trip = straightTrip();
      final start = namedStop('origin', metres(-metresAway, 0));
      final walk = Leg(
        type: LegType.walk,
        from: start,
        to: trip.legs.first.from,
        path: [start.position, trip.legs.first.from.position],
        duration: Duration(seconds: metresAway ~/ 1.3),
        startTime: tripStart,
        distanceMeters: metresAway,
      );
      return TripFollower(
        Itinerary(
          legs: [walk, ...trip.legs],
          duration: walk.duration + trip.duration,
          cost: trip.cost,
          transfers: 0,
          walkMeters: metresAway + trip.walkMeters,
          departAt: tripStart,
        ),
      );
    }

    expect(from(8).current?.kind, TripStepKind.board);
    expect(from(8).stepEstimated, isFalse);
    expect(from(60).current?.kind, TripStepKind.walk);
  });

  // Six stations 500 m apart, 100 s from one to the next.
  group('under the ground', () {
    late TripFollower f;
    DateTime at(int s) => tripStart.add(Duration(seconds: s));
    setUp(() {
      final metro = miniNetwork().lineById['metro_l1'];
      f = TripFollower(straightTrip(line: metro));
    });

    /// Time going by without a fix, up to [to]. Returns the cues.
    List<TripAlert> wait(int from, int to) => [
      for (var s = from; s <= to; s += 5)
        if (f.tick(at(s)).isNotEmpty) ?f.alert,
    ];

    test('the timetable passes the stations, but never gets off', () {
      f.advance(at: tripStart);
      expect(wait(0, 95), isEmpty);
      expect(f.current?.target.id, 's1');
      wait(100, 100);
      expect(f.current?.target.id, 's2');
      wait(105, 250);
      expect(f.estimated, isTrue);
      expect(f.live!.alongLeg, closeTo(1250, 5));
      expect(GeoUtils.haversine(f.live!.point, metres(0, 1250)), lessThan(5));
      // The 350 s left of the ride, then the walk.
      expect(f.live!.arrival, at(600 + 150));
      final cues = wait(255, 1200);
      expect(cues.map((a) => a.cue), [TripCue.prepare, TripCue.getOff]);
      expect(cues.every((a) => a.estimated), isTrue);
      expect(f.current?.target.id, 's6');
      expect(f.current?.kind, TripStepKind.ride);
      expect(f.live!.arrival, at(1200 + 150));
    });

    test('the rider corrects it with the button', () {
      f.advance(at: tripStart);
      wait(0, 60);
      f.advance(at: at(60));
      expect(f.current?.target.id, 's2');
      wait(65, 155);
      expect(f.current?.target.id, 's2');
      wait(160, 160);
      expect(f.current?.target.id, 's3');
    });

    test('goes on from the last fix, once it is clear there are no more', () {
      for (var s = 0; s <= 150; s++) {
        f.add(metres(0, s * 8.0), accuracy: 8, at: at(s));
      }
      expect(f.current?.target.id, 's3');
      expect(f.tick(at(165)), isEmpty);
      expect(f.estimated, isFalse);
      f.tick(at(180));
      expect(f.estimated, isTrue);
      expect(f.live!.alongLeg, closeTo(1200 + 30 * 5, 15));
    });

    test('a fix that does not know where it is changes nothing', () {
      f.advance(at: tripStart);
      wait(0, 250);
      final before = f.live;
      for (var s = 250; s < 400; s++) {
        f.add(metres(900, 300), accuracy: 700, at: at(s));
      }
      expect(f.live, same(before));
      expect(f.lost, isFalse);
      wait(400, 400);
      expect(f.current?.target.id, 's5');
    });

    test('the GPS has the last word', () {
      f.advance(at: tripStart);
      wait(0, 310);
      expect(f.current?.target.id, 's4');
      // One stray fix does not.
      f.add(metres(300, 100), accuracy: 20, at: at(311));
      expect(f.current?.target.id, 's4');
      expect(f.estimated, isTrue);
      // The train stood still for a while.
      f.add(metres(0, 800), accuracy: 20, at: at(312));
      expect(f.current?.target.id, 's2');
      expect(f.estimated, isFalse);
      // It goes on from there.
      f.tick(at(312 + 50));
      expect(f.current?.target.id, 's3');
      // Up the stairs, at the station to get off at.
      f.add(metres(20, 3010), accuracy: 20, at: at(900));
      expect(f.current?.kind, TripStepKind.walk);
    });

    test('a bus has GPS: only the rider moves it without one', () {
      final bus = miniNetwork().lines.firstWhere((l) => !l.mode.underground);
      f = TripFollower(straightTrip(line: bus))..advance(at: tripStart);
      expect(wait(0, 900), isEmpty);
      expect(f.step, 1);
      expect(f.live, isNull);
    });
  });

  group('the route follows the rider', () {
    late TripFollower f;
    late DateTime now;
    setUp(() {
      f = TripFollower(straightTrip(), walks: const StraightWalks());
      now = tripStart;
    });

    /// Goes from [a] to [b] at [speed] m/s, a fix each second.
    void go(LatLng a, LatLng b, double speed) {
      final seconds = (GeoUtils.haversine(a, b) / speed).ceil();
      for (var s = 1; s <= seconds; s++) {
        now = now.add(const Duration(seconds: 1));
        f.add(GeoUtils.lerp(a, b, s / seconds), accuracy: 8, at: now);
      }
    }

    void stay(LatLng p, Duration time) {
      for (var s = 0; s < time.inSeconds; s++) {
        now = now.add(const Duration(seconds: 1));
        f.add(p, accuracy: 8, at: now);
      }
    }

    /// The trip with 200 m to walk to its first stop, from the west.
    Itinerary walkFirst() {
      final trip = straightTrip();
      final start = namedStop('origin', metres(-200, 0));
      return Itinerary(
        legs: [
          Leg(
            type: LegType.walk,
            from: start,
            to: trip.legs.first.from,
            path: [start.position, trip.legs.first.from.position],
            duration: const Duration(minutes: 3),
            startTime: tripStart,
            distanceMeters: 200,
          ),
          ...trip.legs,
        ],
        duration: trip.duration,
        cost: trip.cost,
        transfers: 0,
        walkMeters: 400,
        departAt: tripStart,
      );
    }

    test('on foot by another street, the walk is made again from there', () {
      final trip = straightTrip();
      // Two blocks: 100 m east, then the rest.
      f = TripFollower(
        trip.withWalk(
          1,
          trip.legs.last.copyWith(
            path: [metres(0, 3000), metres(100, 3000), metres(200, 3000)],
          ),
        ),
        walks: const StraightWalks(),
      );
      go(metres(0, 0), metres(0, 3000), 8);
      final planned = f.itinerary;
      go(metres(0, 3000), metres(0, 3080), 1.4);
      expect(f.itinerary, isNot(same(planned)));
      expect(f.current?.kind, TripStepKind.walk);
      final walk = f.itinerary.legs.last;
      // From where the rider is, not from the stop.
      expect(
        GeoUtils.haversine(walk.path.first, metres(0, 3080)),
        lessThan(50),
      );
      expect(walk.to.id, 'destination');
      expect(f.live!.onRoute, isTrue);
      expect(f.live!.arrival.isAfter(now), isTrue);
      expect(f.lost, isFalse);
    });

    test('on foot the dot is where the phone says, never on the line', () {
      go(metres(0, 0), metres(0, 3000), 8);
      final p = metres(60, 3018);
      go(metres(0, 3000), p, 1.4);
      expect(f.live!.onRoute, isTrue);
      expect(GeoUtils.haversine(f.live!.point, p), lessThan(1));
    });

    test('walking away from the stop asks for another plan', () {
      f = TripFollower(walkFirst(), walks: const StraightWalks());
      var asked = false;
      for (var m = 0; m < 500 && !asked; m++) {
        now = now.add(const Duration(seconds: 1));
        f.add(metres(-200, -m * 1.4), accuracy: 8, at: now);
        asked = f.lost;
      }
      expect(asked, isTrue);
    });

    test('a bus off its route: another plan, and the first one if it is '
        'back', () {
      go(metres(0, 0), metres(0, 1200), 8);
      final first = f.itinerary;
      final step = f.step;
      expect(f.current?.target.id, 's3');
      // Another bus, or the same one on its way to the garage.
      go(metres(0, 1200), metres(700, 1200), 8);
      expect(f.lost, isFalse, reason: 'it may come back yet');
      go(metres(700, 1200), metres(700, 1700), 8);
      expect(f.lost, isTrue);
      final here = metres(700, 1700);
      f.follow(
        Itinerary(
          legs: [
            Leg(
              type: LegType.walk,
              from: namedStop('origin', here),
              to: first.legs.last.to,
              path: [here, first.legs.last.to.position],
              duration: const Duration(minutes: 20),
              startTime: now,
              distanceMeters: 1300,
            ),
          ],
          duration: const Duration(minutes: 20),
          cost: 0,
          transfers: 0,
          walkMeters: 1300,
          departAt: now,
        ),
      );
      expect(f.step, 0);
      expect(f.lost, isFalse);
      go(here, metres(0, 1900), 8);
      go(metres(0, 1900), metres(0, 2300), 8);
      expect(f.itinerary, same(first));
      expect(f.step, greaterThan(step));
      expect(f.current?.target.id, 's5');
      // The whole ride counts as one, in the trip it was part of.
      go(metres(0, 2300), metres(0, 3000), 8);
      final rides = f.finish();
      expect(rides, hasLength(1));
      expect(rides.single.trip, same(first));
      expect(rides.single.rides.single.legIndex, 0);
      expect(f.finish(), isEmpty);
    });

    test('a bus by another street is the same bus, also in a jam', () {
      go(metres(0, 0), metres(0, 1200), 8);
      final trip = f.itinerary;
      go(metres(0, 1200), metres(150, 1200), 8);
      go(metres(150, 1200), metres(150, 1300), 6);
      // Slower than people walk, and standing still.
      go(metres(150, 1300), metres(150, 1310), 1);
      stay(metres(150, 1310), const Duration(minutes: 2));
      expect(f.lost, isFalse);
      expect(f.detour, isTrue);
      expect(f.current?.target.id, 's3');
      // The stops go by beside it, and the warnings with them.
      final cues = <TripCue>{};
      for (var m = 1310; m <= 2700; m += 10) {
        now = now.add(const Duration(seconds: 1));
        f.add(metres(150, m.toDouble()), accuracy: 8, at: now);
        expect(f.lost, isFalse);
        if (f.alert case final a?) cues.add(a.cue);
      }
      expect(cues, {TripCue.prepare, TripCue.getOff});
      expect(f.live!.alongLeg, closeTo(2700, 5));
      go(metres(150, 2700), metres(0, 2900), 8);
      go(metres(0, 2900), metres(0, 3000), 8);
      expect(f.detour, isFalse);
      expect(f.itinerary, same(trip));
      expect(f.current?.kind, TripStepKind.walk);
      expect(f.missed, isNull);
    });

    test('waiting a few steps away, the last bus is behind', () {
      final trip = straightTrip(), first = trip.legs.first;
      // A bus to the east from the other side of the street.
      final from = namedStop('t0', metres(30, 3000));
      final to = namedStop('t1', metres(1000, 3000));
      final change = Leg(
        type: LegType.walk,
        from: first.to,
        to: from,
        path: [first.to.position, from.position],
        duration: const Duration(seconds: 25),
        startTime: tripStart,
        distanceMeters: 30,
      );
      final second = Leg(
        type: LegType.ride,
        from: from,
        to: to,
        path: [from.position, to.position],
        duration: const Duration(minutes: 9),
        wait: const Duration(minutes: 6),
        startTime: tripStart,
        distanceMeters: 970,
      );
      f = TripFollower(
        Itinerary(
          legs: [first, change, second],
          duration: const Duration(minutes: 24),
          cost: .8,
          transfers: 1,
          walkMeters: 30,
          departAt: tripStart,
        ),
        walks: const StraightWalks(),
      );
      go(metres(0, 0), metres(0, 3000), 8);
      go(metres(0, 3000), from.position, 1.2);
      stay(from.position, const Duration(minutes: 5));
      expect(f.current?.kind, TripStepKind.board);
      // The next one goes round the block first.
      go(from.position, metres(30, 3400), 8);
      expect(f.missed, isNull);
    });

    test('past the stop and still on the bus: off at the next one', () {
      go(metres(0, 0), metres(0, 3100), 8);
      expect(f.current?.kind, TripStepKind.walk);
      expect(f.alert, isNull, reason: 'buses stop a little after the stop');
      go(metres(0, 3100), metres(0, 3400), 8);
      expect(f.alert, (
        cue: TripCue.missed,
        stop: straightTrip().legs.first.to,
        estimated: false,
        left: null,
      ));
      expect(f.lost, isFalse, reason: 'no walk begins on a moving bus');
      // Off the bus, the way back on foot.
      go(metres(0, 3400), metres(20, 3330), 1.4);
      expect(f.missed, isNull);
      expect(f.current?.kind, TripStepKind.walk);
      expect(
        GeoUtils.haversine(f.itinerary.legs.last.path.first, metres(10, 3365)),
        lessThan(60),
      );
    });

    test('off the bus and into a taxi: nothing was missed', () {
      go(metres(0, 0), metres(0, 3000), 8);
      go(metres(0, 3000), metres(0, 3080), 1.4);
      go(metres(0, 3080), metres(0, 3500), 8);
      expect(f.missed, isNull);
    });

    test('past the stop by another street', () {
      go(metres(0, 0), metres(0, 2300), 8);
      go(metres(0, 2300), metres(150, 2400), 8);
      go(metres(150, 2400), metres(150, 3300), 8);
      expect(f.current?.kind, TripStepKind.walk);
      expect(f.missed?.id, 's6');
    });

    test('already on the bus when the trip begins, by another street', () {
      f = TripFollower(walkFirst(), walks: const StraightWalks());
      go(metres(-300, -100), metres(-200, 0), 8);
      stay(metres(-200, 0), const Duration(seconds: 40));
      go(metres(-200, 0), metres(-200, 40), 2);
      stay(metres(-200, 40), const Duration(seconds: 40));
      expect(f.lost, isFalse);
      go(metres(-200, 40), metres(0, 200), 8);
      go(metres(0, 200), metres(0, 900), 8);
      expect(f.current?.target.id, 's2');
      expect(f.current?.kind, TripStepKind.ride);
    });

    test('at the door, though the bus never came by its stop', () {
      go(metres(0, 0), metres(0, 2300), 8);
      go(metres(0, 2300), metres(190, 2400), 8);
      go(metres(190, 2400), metres(190, 2990), 8);
      expect(f.done, isFalse);
      stay(metres(190, 2990), const Duration(minutes: 2));
      expect(f.done, isTrue);
      expect(f.alert, isNull);
    });

    test('a bus standing beside the destination has not arrived', () {
      go(metres(0, 0), metres(0, 2300), 8);
      go(metres(0, 2300), metres(0, 2900), 8);
      stay(metres(0, 2900), const Duration(minutes: 5));
      expect(f.done, isFalse);
    });

    test('seen walking after the ride: every stop before is behind', () {
      go(metres(0, 0), metres(0, 700), 8);
      expect(f.current?.target.id, 's2');
      // Underground, and out by another door of the last station.
      now = now.add(const Duration(minutes: 8));
      go(metres(75, 3000), metres(110, 3000), 1.2);
      expect(f.current?.kind, TripStepKind.walk);
    });

    test('still for minutes near a big building is having arrived', () {
      go(metres(0, 0), metres(0, 3000), 8);
      // Getting off and waiting for the rain to pass is not.
      stay(metres(0, 3000), const Duration(minutes: 5));
      expect(f.done, isFalse);
      go(metres(0, 3000), metres(100, 3000), 1.4);
      stay(metres(100, 3000), const Duration(minutes: 2));
      expect(f.done, isFalse);
      stay(metres(100, 3000), const Duration(minutes: 2));
      expect(f.done, isTrue);
    });

    test('from the destination by bus, the other way: no step is over', () {
      f = TripFollower(walkFirst(), walks: const StraightWalks());
      go(metres(200, 3000), metres(0, 3000), 5);
      go(metres(0, 3000), metres(0, 1000), 8);
      expect(f.step, 0);
      expect(f.live?.aboard ?? false, isFalse);
    });

    test('crossing the route by another street does not begin it', () {
      f = TripFollower(walkFirst(), walks: const StraightWalks());
      go(metres(-700, 2000), metres(700, 2000), 5);
      stay(metres(700, 2000), const Duration(seconds: 20));
      expect(f.step, 0);
    });

    test('far from the trip since the start asks for a plan from here', () {
      final away = metres(5000, 0);
      stay(away, const Duration(seconds: 10));
      expect(f.live, isNull);
      expect(f.lost, isTrue);
      // Reading a trip that leaves tomorrow does not.
      f = TripFollower(straightTrip(), walks: const StraightWalks());
      now = tripStart.subtract(const Duration(hours: 10));
      stay(away, const Duration(seconds: 10));
      expect(f.lost, isFalse);
    });
  });
}
