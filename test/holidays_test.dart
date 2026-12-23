import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:muevete_uio/data/models/models.dart';
import 'package:muevete_uio/features/map/traffic/traffic_model.dart';
import 'package:muevete_uio/features/planner/application/departure_notices.dart';
import 'package:muevete_uio/features/planner/application/recurring_trips.dart';
import 'package:muevete_uio/features/routing/application/places.dart';
import 'package:muevete_uio/features/routing/domain/rider_choice.dart';
import 'package:muevete_uio/features/routing/domain/routing.dart';
import 'package:muevete_uio/features/routing/domain/service_times.dart';

import 'fixtures/fixtures.dart';

final christmas = DateTime(2026, 12, 25);
final newYear = DateTime(2027);

RecurringTrip _trip(Set<int> days, {bool notify = false}) => RecurringTrip(
  id: 't1',
  from: Place.point(ccElRecreo, name: 'CC El Recreo'),
  to: Place.point(epn, name: 'EPN'),
  days: days,
  arriveBy: const TimeOfDay(hour: 8, minute: 0),
  notify: notify,
);

void main() {
  // The same table as `tests/holidays_test.sql` in the database repo: the
  // holidays the government published for each year.
  test('the holidays of 2026 and 2027, moved as the law says', () {
    List<String> of(int year) => [
      for (
        var d = DateTime(year);
        d.year == year;
        d = DateTime(d.year, d.month, d.day + 1)
      )
        if (isHoliday(d)) '${d.day}/${d.month}',
    ];
    expect(of(2026), [
      '1/1', '16/2', '17/2', '3/4', '1/5', '25/5', '10/8', '9/10', //
      '2/11', '3/11', '7/12', '25/12',
    ]);
    expect(of(2027), [
      '1/1', '8/2', '9/2', '26/3', '30/4', '24/5', '9/8', '8/10', //
      '1/11', '2/11', '6/12', '25/12',
    ]);
  });

  test('at any hour, and whatever the time zone of the date', () {
    expect(isHoliday(DateTime(2026, 12, 25, 23, 59)), isTrue);
    expect(isHoliday(DateTime(2026, 12, 26)), isFalse);
    expect(isHoliday(DateTime.utc(2026, 12, 25, 12)), isTrue);
  });

  test('buses keep Sunday hours', () {
    const s = Schedule(
      weekday: ServiceWindow(startMinute: 300, endMinute: 1320),
      saturday: ServiceWindow(startMinute: 360, endMinute: 1260),
      sunday: ServiceWindow(startMinute: 360, endMinute: 1200),
    );
    DateTime at(DateTime day, int hour, int minute) =>
        DateTime(day.year, day.month, day.day, hour, minute);
    for (final day in [christmas, newYear]) {
      expect(day.weekday, DateTime.friday);
      expect(dayKind(day), DayKind.sunday);
      expect(s.isOperating(at(day, 5, 30)), isFalse);
      expect(s.isOperating(at(day, 12, 0)), isTrue);
      expect(s.isOperating(at(day, 21, 0)), isFalse);
    }
    expect(dayKind(DateTime(2026, 12, 24)), DayKind.weekday);
    expect(dayKind(DateTime(2026, 12, 26)), DayKind.saturday);
    // Without peak hours, or a rush on the road.
    const h = Headway(peakMin: 4, offPeakMin: 8);
    expect(h.minutesAt(at(christmas, 7, 30)), 8);
    expect(h.minutesAt(DateTime(2026, 12, 24, 7, 30)), 4);
    final sunday = DateTime(2026, 12, 27, 18);
    expect(timeBucket(at(christmas, 18, 0)), timeBucket(sunday));
    expect(
      TrafficEstimator.demand(at(christmas, 18, 0)),
      TrafficEstimator.demand(sunday),
    );
  });

  group('A planned trip', () {
    final eve = DateTime(2026, 12, 24, 9);

    test('waits for the day after the holidays', () {
      expect(
        _trip({DateTime.friday}).nextArrival(eve),
        DateTime(2027, 1, 8, 8),
      );
      expect(
        _trip({1, 2, 3, 4, 5}).nextArrival(eve),
        DateTime(2026, 12, 28, 8),
      );
      expect(
        departureLabel(DateTime(2027, 1, 8, 7, 10), eve),
        'Sal el viernes 8 a las 07:10',
      );
    });

    test('of every day goes on holidays too', () {
      final daily = _trip({1, 2, 3, 4, 5, 6, 7});
      expect(daily.nextArrival(eve), DateTime(2026, 12, 25, 8));
      expect(
        daily.nextArrival(eve, weekday: DateTime.friday),
        DateTime(2026, 12, 25, 8),
      );
      expect(
        daily.nextArrival(eve, weekday: DateTime.monday),
        DateTime(2026, 12, 28, 8),
      );
      expect(_trip(const {}).nextArrival(eve), isNull);
    });

    test('is not told to leave on Christmas morning', () async {
      Future<List<DateTime>> notices(Set<int> days) async => [
        for (final n in await planNotices(
          RaptorRoutePlanner(NetworkGraph.build(miniNetwork())),
          [_trip(days, notify: true)],
          now: eve,
          choice: RiderChoice(),
          reducedFare: false,
        ))
          DateUtils.dateOnly(n.at),
      ];
      expect(await notices({1, 2, 3, 4, 5}), isNot(contains(christmas)));
      expect(await notices({1, 2, 3, 4, 5, 6, 7}), contains(christmas));
    });
  });
}
