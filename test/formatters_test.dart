import 'package:flutter_test/flutter_test.dart';
import 'package:muevete_uio/core/widgets/formatters.dart';

void main() {
  final leave = DateTime(2027, 1, 5, 8, 30);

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

  test('an hour to leave is never late', () {
    expect(Fmt.time(DateTime(2027, 1, 5, 9, 36, 59)), '09:36');
  });
}
