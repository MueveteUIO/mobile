import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:muevete_uio/data/providers.dart';
import 'package:muevete_uio/features/planner/application/departure_notices.dart';
import 'package:muevete_uio/features/planner/application/monthly_spend.dart';
import 'package:muevete_uio/features/planner/application/recurring_trips.dart';
import 'package:muevete_uio/features/profile/presentation/profile_screen.dart';
import 'package:muevete_uio/features/routing/application/places.dart';
import 'package:muevete_uio/features/routing/domain/rider_choice.dart';
import 'package:muevete_uio/features/routing/domain/routing.dart';
import 'package:muevete_uio/features/routing/presentation/results_screen.dart';

import '../fixtures/fixtures.dart';
import 'harness.dart';

RecurringTrip _trip({
  String id = 't1',
  Set<int> days = const {1, 2, 3, 4, 5},
  TimeOfDay arriveBy = const TimeOfDay(hour: 8, minute: 0),
  bool notify = true,
}) => RecurringTrip(
  id: id,
  from: Place.point(ccElRecreo, name: 'CC El Recreo'),
  to: Place.point(epn, name: 'EPN'),
  days: days,
  arriveBy: arriveBy,
  criterion: RouteCriterion.fastest,
  notify: notify,
);

Map<String, Object> _prefs(List<RecurringTrip> trips) => {
  'planner.trips': jsonEncode([for (final t in trips) t.toJson()]),
};

RoutePlanner _planner() =>
    RaptorRoutePlanner(NetworkGraph.build(miniNetwork()));

void main() {
  group('The way each trip goes', () {
    RecurringTrip trip(Map<String, Object?> saved) => RecurringTrip.tryFromJson(
      {..._trip().toJson()..remove('prefer'), ...saved},
    )!;

    test('is the one this rider would pick, not the fastest', () async {
      Future<Itinerary> way(RiderChoice choice) async =>
          (await suggestDeparture(
            _planner(),
            trip({}),
            monday(8),
            choice: choice,
            reducedFare: false,
          ))!.itinerary;
      final options = await _planner().plan(
        origin: ccElRecreo,
        destination: epn,
        departAt: monday(7),
        criterion: RouteCriterion.fastest,
      );
      int least(Iterable<num> xs) =>
          (xs.reduce((a, b) => a < b ? a : b) * 100).round();
      final savesMoney = await way(RiderChoice([1, 1, 1, 1, 400]));
      expect(
        (savesMoney.cost * 100).round(),
        least([for (final o in options) o.cost]),
      );
      final hatesWalking = await way(RiderChoice([1, 1, 400, 1, 1]));
      expect(hatesWalking.walkMeters, lessThanOrEqualTo(savesMoney.walkMeters));
    });

    test('keeps what was asked for, not the old default', () {
      expect(trip({'criterion': 'fastest'}).criterion, isNull);
      expect(
        trip({'criterion': 'cheapest'}).criterion,
        RouteCriterion.cheapest,
      );
      expect(trip({'prefer': 'fastest'}).criterion, RouteCriterion.fastest);
      expect(trip({'prefer': 'no-such'}).criterion, isNull);
      expect(trip({}).toJson(), isNot(contains('prefer')));
    });
  });

  group('planNotices', () {
    Future<List<DepartureNotice>> plan(
      List<RecurringTrip> trips,
      DateTime now,
    ) => planNotices(
      _planner(),
      trips,
      now: now,
      choice: RiderChoice(),
      reducedFare: false,
    );

    test('one a week for each day, ten minutes before leaving', () async {
      final now = monday(5);
      final list = await plan([_trip()], now);
      expect([for (final n in list) n.at.weekday], [1, 2, 3, 4, 5]);
      for (final n in list) {
        expect(n.at.isAfter(now), isTrue);
        final leave = n.at.add(kNoticeLead);
        final hour =
            '${'${leave.hour}'.padLeft(2, '0')}:'
            '${'${leave.minute}'.padLeft(2, '0')}';
        expect(n.title, 'Sal a las $hour');
        expect(n.body, matches(r'^(Toma .+ en .+|Camina) para llegar a EPN'));
        expect(n.body, endsWith('a las 08:00.'));
        // Gone at eight, when it is of no use any more.
        final gone = n.at.add(n.stale);
        expect((gone.hour, gone.minute), (8, 0));
      }
    });

    test('today has gone by: the next one is in a week', () async {
      final list = await plan([
        _trip(days: {1}),
      ], monday(7, 55));
      expect(list.single.at.day, monday(0).day + 7);
      expect(list.single.at.weekday, DateTime.monday);
      expect(list.single.at.isBefore(monday(7, 55)), isFalse);
    });

    test('a tap plans from that moment, not from when it was set', () async {
      final list = await plan([_trip()], monday(5));
      final link = Uri.parse(list.first.link);
      expect(link.path, '/routes');
      expect(link.queryParameters, isNot(contains('at')));
      expect(link.queryParameters['toName'], 'EPN');
    });

    test('a trip without notice has none', () async {
      expect(await plan([_trip(notify: false)], monday(5)), isEmpty);
    });

    test('survives being stored', () async {
      final list = await plan([_trip()], monday(5));
      final back = [
        for (final n in jsonDecode(jsonEncode(list)) as List)
          DepartureNotice.tryFromJson(n),
      ];
      expect(back, list);
      expect(DepartureNotice.tryFromJson(const {'at': 'x'}), isNull);
    });
  });

  group('What the phone holds', () {
    testWidgets('scheduled on start and planned only once a day', (
      tester,
    ) async {
      final phone = FakeDepartureNotices();
      var now = monday(5);
      final c = await pumpApp(
        tester,
        prefs: _prefs([_trip()]),
        notices: phone,
        clock: () => now,
      );
      expect(phone.scheduled, hasLength(5));
      final first = phone.scheduled;
      final kept = c
          .read(sharedPreferencesProvider)
          .getString('planner.notices');

      // Back to the app the same day: the same list, nothing worked out.
      c.invalidate(noticeAccessProvider);
      await settle(tester);
      expect(phone.scheduled, first);
      expect(
        c.read(sharedPreferencesProvider).getString('planner.notices'),
        kept,
      );

      now = monday(5).add(const Duration(days: 1));
      c.invalidate(noticeAccessProvider);
      await settle(tester);
      expect(phone.scheduled.first.at.day, first.first.at.day + 7);
      await tearDownApp(tester);
    });

    testWidgets('turning it off, deleting the trip or wiping empties it', (
      tester,
    ) async {
      final phone = FakeDepartureNotices();
      final c = await pumpApp(
        tester,
        prefs: _prefs([_trip()]),
        notices: phone,
        clock: () => monday(5),
      );
      final trips = c.read(recurringTripsProvider.notifier);
      trips.upsert(_trip(notify: false));
      await settle(tester);
      expect(phone.scheduled, isEmpty);

      trips.upsert(_trip());
      await settle(tester);
      expect(phone.scheduled, hasLength(5));
      trips.remove('t1');
      await settle(tester);
      expect(phone.scheduled, isEmpty);

      trips.upsert(_trip());
      await settle(tester);
      expect(phone.scheduled, hasLength(5));
      await goTo(tester, c, '/profile');
      final wipe = find.text('Borrar mis datos');
      await tester.scrollUntilVisible(
        wipe,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(wipe);
      await settle(tester);
      await tester.tap(find.text('Borrar'));
      await settle(tester);
      expect(phone.scheduled, isEmpty);
      await tearDownApp(tester);
    });

    testWidgets('a tapped notice opens its routes and nothing else', (
      tester,
    ) async {
      final system = FakeAppNotifications();
      await pumpApp(tester, notifications: system);
      system.tapped.add('/profile');
      await settle(tester);
      expect(find.byType(ProfileScreen), findsNothing);
      final link = (await tester.runAsync(
        () => planNotices(
          _planner(),
          [_trip()],
          now: monday(5),
          choice: RiderChoice(),
          reducedFare: false,
        ),
      ))!.first.link;
      system.tapped.add(link);
      await settle(tester);
      expect(find.byType(ResultsScreen), findsOneWidget);
      await tearDownApp(tester);
    });
  });

  group('The switch', () {
    bool on(WidgetTester tester) =>
        tester.widget<Switch>(find.byType(Switch).first).value;

    testWidgets('stays off when the phone says no, and says how to fix it', (
      tester,
    ) async {
      final phone = FakeDepartureNotices(allowed: false)..answer = false;
      final c = await pumpApp(
        tester,
        prefs: _prefs([_trip(notify: false)]),
        notices: phone,
        clock: () => monday(5),
      );
      await goTo(tester, c, '/planner');
      await tester.tap(find.byType(Switch).first);
      await settle(tester, 8);
      expect(on(tester), isFalse);
      expect(find.text('Las notificaciones están apagadas.'), findsOneWidget);
      expect(find.text('Ajustes'), findsWidgets);
      expect(phone.scheduled, isEmpty);

      phone.answer = true;
      ScaffoldMessenger.of(tester.element(find.byType(Switch).first))
          .removeCurrentSnackBar();
      await settle(tester);
      await tester.tap(find.byType(Switch).first);
      await settle(tester);
      expect(on(tester), isTrue);
      expect(phone.scheduled, hasLength(5));
      expect(find.textContaining('hora tarde'), findsNothing);
      await tearDownApp(tester);
    });

    testWidgets('warns when they cannot be on time and offers to fix it', (
      tester,
    ) async {
      final phone = FakeDepartureNotices(exact: false);
      final c = await pumpApp(
        tester,
        prefs: _prefs([_trip()]),
        notices: phone,
        clock: () => monday(5),
      );
      await goTo(tester, c, '/planner');
      expect(find.textContaining('una hora tarde'), findsOneWidget);
      await tester.tap(find.text('Corregir'));
      await settle(tester);
      expect(find.textContaining('una hora tarde'), findsNothing);
      await tearDownApp(tester);
    });
  });

  group('Monthly spend', () {
    testWidgets('today and from the day the new fares start', (tester) async {
      final json = jsonDecode(miniNetworkJson()) as Map<String, dynamic>;
      json['fares'] = [
        for (final mode in ['metro', 'trolebus', 'ecovia', 'bus_urbano']) ...[
          {
            'mode': mode,
            'full': 0.35,
            'reduced': 0.17,
            'validUntil': '2026-12-31',
          },
          {
            'mode': mode,
            'full': 0.40,
            'reduced': 0.20,
            'validFrom': '2027-01-01',
          },
        ],
      ];
      final c = await pumpApp(
        tester,
        size: const Size(360, 1400),
        prefs: _prefs([_trip()]),
        repository: StaticTransitRepository(
          TransitNetwork.parse(jsonEncode(json)),
        ),
        clock: () => monday(5),
      );
      await goTo(tester, c, '/planner');
      final spend = c.read(monthlySpendProvider).value!;
      expect(spend.next!.from, DateTime(2027));
      expect(spend.next!.amount, greaterThan(spend.now));
      expect(find.text('Pasajes al mes'), findsOneWidget);
      expect(find.text('Desde el 1 de enero'), findsOneWidget);
      expect(
        find.bySemanticsLabel(RegExp('^Pasajes al mes, unos ')),
        findsOneWidget,
      );
      await tearDownApp(tester);
    });

    testWidgets('no trips, no bill', (tester) async {
      final c = await pumpApp(tester, clock: () => monday(5));
      await goTo(tester, c, '/planner');
      expect(find.text('Pasajes al mes'), findsNothing);
      await tearDownApp(tester);
    });
  });
}
