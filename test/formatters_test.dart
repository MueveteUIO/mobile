import 'package:flutter_test/flutter_test.dart';
import 'package:muevete_uio/core/widgets/formatters.dart';

void main() {
  final leave = DateTime(2027, 1, 5, 8, 30);

  test('distances are round, and never "1000 m"', () {
    expect(Fmt.distance(4), 'menos de 10 m');
    expect(Fmt.distance(847), '850 m');
    expect(Fmt.distance(994), '990 m');
    expect(Fmt.distance(996), '1,0 km');
    expect(Fmt.distance(1234), '1,2 km');
  });

  test('the hour of arrival adds up with the minutes of the trip', () {
    for (var s = 0; s < 7200; s += 7) {
      final trip = Duration(seconds: s);
      final minutes = (s / 60).round();
      expect(
        Fmt.eta(leave.add(trip)),
        Fmt.time(leave.add(Duration(minutes: minutes))),
        reason: '${Fmt.duration(trip)} from 08:30',
      );
    }
    expect(Fmt.eta(DateTime(2027, 1, 5, 23, 59, 40)), '00:00');
  });

  test('on the way, the wait starts at the minute the phone shows', () {
    DateTime at(int h, int m, int s) => DateTime(2027, 1, 5, h, m, s);
    String says(DateTime arrival, DateTime now) =>
        Fmt.arrival(arrival, now: now);

    expect(says(at(9, 33, 49), at(9, 29, 24)), 'Llegas 09:34, en 5 min');
    expect(says(at(9, 33, 10), at(9, 29, 24)), 'Llegas 09:33, en 4 min');
    // Forty seconds are not "2 min", whatever the clock is about to show.
    expect(says(at(9, 33, 30), at(9, 32, 50)), 'Llegas 09:34, en 1 min');
    expect(says(at(9, 33, 10), at(9, 32, 50)), 'Llegas 09:33');
    expect(says(at(9, 30, 0), at(8, 30, 0)), 'Llegas 09:30, en 1 h');
  });

  test('an hour to leave is never late', () {
    expect(Fmt.time(DateTime(2027, 1, 5, 9, 36, 59)), '09:36');
  });
}
