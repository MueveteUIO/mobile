import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:muevete_uio/core/platform/native_channel.dart';
import 'package:muevete_uio/data/providers.dart';
import 'package:muevete_uio/features/planner/application/departure_notices.dart';
import 'package:muevete_uio/features/planner/application/departures.dart';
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

Future<List<Departure>> _departures(List<RecurringTrip> trips, DateTime now) =>
    planDepartures(
      _planner(),
      trips,
      now: now,
      choice: RiderChoice(),
      reducedFare: false,
    );

Future<List<DepartureNotice>> _notices(
  List<RecurringTrip> trips,
  DateTime now,
) async => noticesOf(await _departures(trips, now), {
  for (final t in trips)
    if (t.notify) t.id,
}, now);

/// The rider leaves the app and opens it again.
Future<void> _comeBack(WidgetTester tester) async {
  const away = [
    AppLifecycleState.inactive,
    AppLifecycleState.hidden,
    AppLifecycleState.paused,
  ];
  for (final state in [...away, ...away.reversed.skip(1)]) {
    tester.binding.handleAppLifecycleStateChanged(state);
  }
  tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  await settle(tester);
}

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

  group('The notices', () {
    test('one a week for each day, ten minutes before leaving', () async {
      final now = monday(5);
      final list = await _notices([_trip()], now);
      expect([for (final n in list) n.at.weekday], [1, 2, 3, 4, 5]);
      for (final n in list) {
        expect(n.at.isAfter(now), isTrue);
        final leave = n.at.add(kNoticeLead);
        final hour =
            '${'${leave.hour}'.padLeft(2, '0')}:'
            '${'${leave.minute}'.padLeft(2, '0')}';
        expect(n.title, 'Sal a las $hour');
        expect(
          n.body,
          matches(r'^(Toma .+ en .+|Camina) para llegar a las 08'),
        );
        expect(n.body, endsWith(' a EPN.'));
        // Gone at eight, when it is of no use any more.
        final gone = n.at.add(n.stale);
        expect((gone.hour, gone.minute), (8, 0));
      }
    });

    test('today has gone by: the next one is in a week', () async {
      final list = await _notices([
        _trip(days: {1}),
      ], monday(7, 55));
      expect(list.single.at.day, monday(0).day + 7);
      expect(list.single.at.weekday, DateTime.monday);
      expect(list.single.at.isBefore(monday(7, 55)), isFalse);
    });

    test('a tap leads to the routes of the hour it says', () async {
      final notice = (await _notices([_trip()], monday(5))).first;
      final link = Uri.parse(notice.link);
      expect(link.path, '/routes');
      expect(
        link.queryParameters['at'],
        '${notice.at.add(kNoticeLead).millisecondsSinceEpoch}',
      );
      expect(link.queryParameters['toName'], 'EPN');
    });

    test('a trip without notice has none', () async {
      expect(await _notices([_trip(notify: false)], monday(5)), isEmpty);
    });
  });

  group('The departures', () {
    test('are one for each date, in order, whether told or not', () async {
      final now = monday(5);
      final list = await _departures([
        _trip(id: 'back', arriveBy: const TimeOfDay(hour: 18, minute: 0)),
        _trip(notify: false),
      ], now);
      expect(list.first.trip, 't1');
      expect({for (final d in list) d.trip}, {'t1', 'back'});
      for (var i = 1; i < list.length; i++) {
        expect(list[i].leave.isBefore(list[i - 1].leave), isFalse);
      }
      for (final d in list) {
        expect(d.arrive.isAfter(now), isTrue);
        expect(d.arrive.isBefore(now.add(kDeparturesAhead)), isTrue);
        expect(d.leave.isBefore(d.arrive), isTrue);
        expect(d.leave.second, 0);
      }
    });

    test('survive being stored', () async {
      final list = await _departures([_trip()], monday(5));
      final back = [
        for (final d in jsonDecode(jsonEncode(list)) as List)
          Departure.tryFromJson(d),
      ];
      expect(back, list);
      expect(Departure.tryFromJson(const {'leave': 'x'}), isNull);
    });
  });

  group('The home screen', () {
    late List<MethodCall> calls;
    late bool canPin;
    String? tapped;

    void listen(WidgetTester tester) {
      calls = [];
      canPin = true;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        nativeChannel,
        (call) async {
          calls.add(call);
          switch (call.method) {
            case 'canPinWidget':
              return canPin;
            case 'widgetLink':
              final link = tapped;
              tapped = null;
              return link;
            default:
              return null;
          }
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          nativeChannel,
          null,
        ),
      );
    }

    List<Object?> shown() => jsonDecode(
      (calls.lastWhere((c) => c.method == 'departures').arguments
              as Map)['json']
          as String,
    ) as List;

    testWidgets('has every trip, and none once they are gone', (tester) async {
      listen(tester);
      final phone = FakeDepartureNotices();
      final c = await pumpApp(
        tester,
        prefs: _prefs([_trip(notify: false)]),
        notices: phone,
        clock: () => monday(5),
      );
      final first = shown().first! as Map;
      expect(first['time'], matches(r'^0[67]:\d\d$'));
      expect(first['how'], matches(r'^(Toma .+ en .+|Camina)$'));
      expect(first['reach'], 'para llegar a las 08:00 a EPN');
      expect(first['link'], startsWith('/routes?'));
      expect(
        DateTime.fromMillisecondsSinceEpoch(first['until']! as int),
        monday(8),
      );
      expect(phone.scheduled, isEmpty);

      c.read(recurringTripsProvider.notifier).remove('t1');
      await settle(tester);
      expect(shown(), isEmpty);
      await tearDownApp(tester);
    });

    testWidgets('takes the widget from Planes, once', (tester) async {
      listen(tester);
      final c = await pumpApp(
        tester,
        size: const Size(360, 1400),
        prefs: _prefs([_trip()]),
        notices: FakeDepartureNotices(),
        clock: () => monday(5),
      );
      await _comeBack(tester);
      await goTo(tester, c, '/planner');
      final offer = find.text('Ver la próxima salida en el inicio');
      await tester.tap(offer);
      await settle(tester);
      expect(calls.map((c) => c.method), contains('pinWidget'));
      // Nothing came on top: this phone does not let apps ask.
      expect(find.textContaining('Mantén pulsada'), findsOneWidget);

      canPin = false;
      await _comeBack(tester);
      expect(offer, findsNothing);
      await tearDownApp(tester);
    });

    testWidgets('a tap leads to the routes, with the map underneath', (
      tester,
    ) async {
      final next = (await tester.runAsync(
        () => _departures([_trip()], monday(5)),
      ))!.first;
      final link = next.link;
      var now = monday(5);
      listen(tester);
      await pumpApp(
        tester,
        prefs: _prefs([_trip()]),
        notices: FakeDepartureNotices(),
        clock: () => now,
      );
      expect(find.byType(ResultsScreen), findsNothing);
      DateTime? leaving() => tester
          .widget<ResultsScreen>(find.byType(ResultsScreen))
          .query!
          .departAt;

      tapped = link;
      await _comeBack(tester);
      expect(leaving(), next.leave);
      // Tapped again: it is already there.
      tapped = link;
      await _comeBack(tester);
      await tester.binding.handlePopRoute();
      await settle(tester);
      expect(find.byType(ResultsScreen), findsNothing);

      // Running late: that bus has gone, the ones of now.
      now = next.leave.add(const Duration(minutes: 5));
      tapped = link;
      await _comeBack(tester);
      expect(leaving(), isNull);
      await tester.binding.handlePopRoute();
      await settle(tester);

      tapped = '/profile';
      await _comeBack(tester);
      expect(find.byType(ProfileScreen), findsNothing);
      await tearDownApp(tester);
    });

    testWidgets('is not offered without trips', (tester) async {
      listen(tester);
      final c = await pumpApp(tester, clock: () => monday(5));
      await goTo(tester, c, '/planner');
      expect(find.text('Ver la próxima salida en el inicio'), findsNothing);
      await tearDownApp(tester);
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
          .getString('planner.departures');

      // Back to the app the same day: the same list, nothing worked out.
      await _comeBack(tester);
      expect(phone.scheduled, first);
      expect(
        c.read(sharedPreferencesProvider).getString('planner.departures'),
        kept,
      );

      now = monday(5).add(const Duration(days: 1));
      await _comeBack(tester);
      expect(phone.scheduled.first, first[1]);
      expect(phone.scheduled.last.at.day, first.first.at.day + 7);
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
      expect(c.read(refusedTripsProvider), hasLength(1));
      await tester.tap(find.text('Borrar'));
      await settle(tester);
      expect(phone.scheduled, isEmpty);
      expect(c.read(refusedTripsProvider), isEmpty);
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
        () => _notices([_trip()], monday(5)),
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
