import 'package:flutter_test/flutter_test.dart';
import 'package:muevete_uio/features/routing/application/whereabouts.dart';

import 'fixtures/straight_trip.dart';

void main() {
  // 3 km north, then 200 m east.
  final trip = straightTrip();

  test('near the start, or anywhere along the way, the trip can begin', () {
    for (final here in [
      metres(0, 0),
      metres(-250, 0),
      metres(100, 1500),
      metres(0, 2600),
    ]) {
      expect(whereabouts(trip, here), Whereabouts.onTheWay, reason: '$here');
    }
  });

  test('at the end it is the other way round, though the way ends there', () {
    expect(whereabouts(trip, metres(200, 3000)), Whereabouts.atDestination);
    expect(whereabouts(trip, metres(300, 3100)), Whereabouts.atDestination);
  });

  test('far from all of it, it cannot begin', () {
    expect(whereabouts(trip, metres(-900, 1500)), Whereabouts.elsewhere);
    expect(whereabouts(trip, metres(0, -900)), Whereabouts.elsewhere);
  });

  test('a vague position has the benefit of the doubt', () {
    expect(
      whereabouts(trip, metres(0, -900), accuracy: 1200),
      Whereabouts.onTheWay,
    );
  });
}
