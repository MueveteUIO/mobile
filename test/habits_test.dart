import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:muevete_uio/features/planner/application/habits.dart';
import 'package:muevete_uio/features/planner/application/recurring_trips.dart';
import 'package:muevete_uio/features/routing/application/places.dart';

import 'fixtures/fixtures.dart';

final _epn = Place.point(epn, name: 'EPN');
final _mall = Place.point(ccElRecreo, name: 'CC El Recreo');
const _home = LatLng(-0.295511, -78.555789);
final _park = Place.point(const LatLng(-0.186, -78.4845), name: 'La Carolina');

/// 2 November 2026 is a Monday; that week has the holidays of the 2nd and 3rd,
/// so weeks count from the 9th.
DateTime _day(int week, int weekday, int hour, [int minute = 0]) =>
    DateTime(2026, 11, 9 + 7 * week + weekday - 1, hour, minute);

Habits _habits(Iterable<Outing> outings) =>
    outings.fold(const Habits(), (h, o) => h.plus(o));

Outing _went(Place to, DateTime at, {LatLng? from, int minutes = 50}) => Outing(
  to: to,
  at: at,
  from: from,
  arriveAt: from == null ? null : at.add(Duration(minutes: minutes)),
);

void main() {
  group('Where to now', () {
    // Classes in the morning, the mall on Saturday afternoons.
    final week = _habits([
      for (var d = 1; d <= 5; d++) _went(_epn, _day(0, d, 7, 5 * d)),
      _went(_mall, _day(0, 6, 16)),
      for (var d = 1; d <= 3; d++) _went(_epn, _day(1, d, 7, 10)),
      _went(_mall, _day(1, 6, 15, 30)),
    ]);

    test('the place of this hour', () {
      expect(week.next(_day(2, 1, 7))?.name, 'EPN');
      expect(week.next(_day(2, 6, 16))?.name, 'CC El Recreo');
    });

    test('nothing at an hour that says nothing', () {
      expect(week.next(_day(2, 1, 22)), isNull);
      expect(week.next(_day(2, 7, 7)), isNull);
      expect(const Habits().next(_day(2, 1, 7)), isNull);
    });

    test('once is not a habit, twice is', () {
      final once = _habits([_went(_epn, _day(0, 1, 7))]);
      expect(once.next(_day(0, 2, 7)), isNull);
      final twice = once.plus(_went(_epn, _day(0, 2, 7)));
      expect(twice.next(_day(0, 3, 7))?.name, 'EPN');
    });

    test('not where the rider already is', () {
      expect(week.next(_day(2, 1, 7), here: epn), isNull);
      expect(week.next(_day(2, 1, 7), here: _home)?.name, 'EPN');
    });

    test('two places as likely: neither', () {
      final torn = _habits([
        for (var d = 1; d <= 5; d++)
          for (final (i, to) in [_epn, _mall, _park].indexed)
            _went(to, _day(0, d, 7, i)),
      ]);
      expect(torn.next(_day(1, 1, 7)), isNull);
    });

    test('a new habit takes over from an old one', () {
      final moved = _habits([
        for (var w = 0; w < 4; w++)
          for (var d = 1; d <= 5; d++) _went(_epn, _day(w, d, 7)),
        for (var w = 9; w < 12; w++)
          for (var d = 1; d <= 5; d++) _went(_park, _day(w, d, 7)),
      ]);
      expect(moved.next(_day(12, 1, 7))?.name, 'La Carolina');
    });

    test('midnight does not cut a night in two', () {
      final nights = _habits([
        _went(_mall, _day(0, 2, 23, 50)),
        _went(_mall, _day(0, 4, 0, 10)),
        _went(_mall, _day(0, 4, 23, 45)),
      ]);
      expect(nights.next(_day(1, 3, 0, 5))?.name, 'CC El Recreo');
    });
  });

  test('the trip that starts takes the place of its search', () {
    final h = _habits([
      _went(_epn, _day(0, 1, 7)),
      _went(_epn, _day(0, 1, 7, 5), from: _home),
      // Looked up again on the way.
      _went(_epn, _day(0, 1, 7, 30)),
    ]);
    expect(h.outings, hasLength(1));
    expect(h.outings.single.from, _home);
  });

  test('it does not grow for ever', () {
    final h = _habits([
      for (var i = 0; i < 400; i++)
        _went(_epn, DateTime(2026, 1, 5).add(Duration(hours: 12 * i))),
    ]);
    expect(h.outings, hasLength(150));
    expect(
      h.outings.last.at,
      DateTime(2026, 1, 5).add(const Duration(hours: 12 * 399)),
    );
  });

  test('it is read as it was written', () {
    final o = _went(_epn, _day(0, 1, 7), from: _home);
    final back = Outing.tryFromJson(jsonDecode(jsonEncode(o.toJson())))!;
    expect(back.to.name, 'EPN');
    expect(back.at, o.at);
    expect(back.from, _home);
    expect(back.arriveAt, o.arriveAt);
    expect(Outing.tryFromJson({'to': 'x'}), isNull);
    expect(
      Outing.tryFromJson({'to': _epn.toJson(), 'at': 1, 'from': 'x'})?.from,
      isNull,
    );
  });

  group('Places gone to often', () {
    final weeks = _habits([
      for (var d = 1; d <= 4; d++) _went(_epn, _day(0, d, 7)),
      for (var d = 1; d <= 3; d++) _went(_mall, _day(0, d, 18)),
      // Three times, but all of them the same day.
      for (var h = 9; h <= 11; h++) _went(_park, _day(0, 6, h)),
    ]);

    test('three days make one, the most visited first', () {
      final often = weeks.frequent(_day(1, 1, 7));
      expect([for (final p in often) p.name], ['EPN', 'CC El Recreo']);
    });

    test('not the ones that are saved, nor the ones left behind', () {
      final others = weeks.frequent(_day(1, 1, 7), known: [_epn.position]);
      expect([for (final p in others) p.name], ['CC El Recreo']);
      expect(weeks.frequent(_day(5, 1, 7)), isEmpty);
    });
  });

  group('A trip to save', () {
    final classes = _habits([
      for (final (d, m) in [(1, 2), (2, 9), (4, 0)])
        _went(_epn, _day(0, d, 7, m), from: _home),
    ]);

    test('three weekdays at the same hour', () {
      final t = classes.repeated(_day(0, 5, 12))!;
      expect(t.to.name, 'EPN');
      expect(t.from, _home);
      expect(t.times, 3);
      expect(t.days, {1, 2, 3, 4, 5});
      // 07:50, 07:52 and 07:59: they have to be there at eight.
      expect(t.arriveBy, const TimeOfDay(hour: 8, minute: 0));
    });

    test('not twice, nor long ago, nor only looked up', () {
      expect(_habits(classes.outings.take(2)).repeated(_day(0, 5, 12)), isNull);
      expect(classes.repeated(_day(5, 5, 12)), isNull);
      final searches = _habits([
        for (var d = 1; d <= 5; d++) _went(_epn, _day(0, d, 7)),
      ]);
      expect(searches.repeated(_day(0, 6, 12)), isNull);
    });

    test('only the Saturdays, when it is on Saturdays', () {
      final t = _habits([
        for (var w = 0; w < 3; w++) _went(_mall, _day(w, 6, 15), from: _home),
      ]).repeated(_day(2, 7, 12))!;
      expect(t.days, {6});
    });

    test('not one that is saved, or was turned down', () {
      final saved = RecurringTrip(
        id: 't1',
        from: Place.point(_home, name: 'Casa'),
        to: _epn,
        days: const {1, 2, 3, 4, 5},
        arriveBy: const TimeOfDay(hour: 7, minute: 30),
      );
      final now = _day(0, 5, 12);
      expect(classes.repeated(now, saved: [saved]), isNull);
      expect(
        classes.repeated(
          now,
          saved: [
            saved.copyWith(arriveBy: const TimeOfDay(hour: 18, minute: 0)),
          ],
        ),
        isNotNull,
      );
    });
  });
}
