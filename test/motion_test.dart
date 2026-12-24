// On a vehicle or on foot, from the fixes alone.

import 'package:flutter_test/flutter_test.dart';
import 'package:muevete_uio/features/tracking/domain/motion.dart';

import 'fixtures/straight_trip.dart';

void main() {
  late Motion motion;
  late DateTime now;
  late double north;
  setUp(() {
    motion = Motion();
    now = tripStart;
    north = 0;
  });

  /// Moves at [speed] m/s for [seconds], with a fix [every] so many.
  void go(double speed, int seconds, {int every = 1}) {
    for (var s = 0; s < seconds; s += every) {
      now = now.add(Duration(seconds: every));
      north += speed * every;
      motion.add(metres(0, north), now);
    }
  }

  test('on foot until something moves faster than people', () {
    expect(motion.onWheels, isFalse);
    go(1.4, 120);
    expect(motion.onWheels, isFalse);
    go(8, 15);
    expect(motion.onWheels, isTrue);
  });

  test('a jam does not get anyone off the bus', () {
    go(8, 60);
    for (var i = 0; i < 10; i++) {
      go(0, 50);
      go(1.5, 10);
      go(4, 4);
    }
    go(0, 600);
    expect(motion.onWheels, isTrue);
  });

  test('walking for a while does', () {
    go(8, 60);
    go(0, 20);
    go(1.3, 15);
    expect(motion.onWheels, isTrue);
    go(1.3, 30);
    expect(motion.onWheels, isFalse);
  });

  test('fixes far apart tell the same', () {
    go(8, 90, every: 15);
    expect(motion.onWheels, isTrue);
    go(1.3, 120, every: 15);
    expect(motion.onWheels, isFalse);
  });

  test('out of the Metro nobody knows, and most walk', () {
    go(8, 60);
    now = now.add(const Duration(minutes: 8));
    motion.add(metres(0, north += 5000), now);
    expect(motion.onWheels, isFalse);
  });
}
