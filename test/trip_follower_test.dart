// The trip moving forward on its own: what counts as passing a stop and
// when the rider is told to get off.

import 'package:flutter_test/flutter_test.dart';
import 'package:muevete_uio/features/routing/application/trip_progress.dart';
import 'package:muevete_uio/features/tracking/application/trip_follower.dart';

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
    expect(f.alert, (cue: TripCue.here, stop: f.itinerary.legs.first.to));
  });

  test('new times for the same route keep the place', () {
    final f = TripFollower(straightTrip())
      ..advance()
      ..advance();
    final step = f.step;
    f.retime(straightTrip(starts: tripStart.add(const Duration(minutes: 3))));
    expect(f.step, step);
    expect(
      f.itinerary.legs.first.startTime,
      tripStart.add(const Duration(minutes: 3)),
    );
  });
}
