import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:muevete_uio/features/map/application/location_controller.dart';
import 'package:muevete_uio/features/planner/application/habits.dart';
import 'package:muevete_uio/features/planner/application/recurring_trips.dart';
import 'package:muevete_uio/features/routing/application/places.dart';

import '../fixtures/fixtures.dart';
import 'harness.dart';

final _epn = Place.point(epn, name: 'EPN');
final _mall = Place.point(ccElRecreo, name: 'CC El Recreo');

/// To the EPN on [days] of the last days, at the hour of [now].
Map<String, Object> _went(DateTime now, List<int> days, {LatLng? from}) => {
  'habits.outings': jsonEncode([
    for (final d in days)
      Outing(
        to: _epn,
        at: now.subtract(Duration(days: d)),
        from: from,
        arriveAt: from == null
            ? null
            : now.subtract(Duration(days: d, minutes: -50)),
      ).toJson(),
  ]),
};

final _home = {
  'planner.savedPlaces': jsonEncode([
    {'id': 'p1', 'kind': 'home', 'label': 'Casa', 'place': _mall.toJson()},
  ]),
};

/// What the chips say, from left to right.
List<String> _chips(WidgetTester tester) => [
  for (final c in tester.widgetList<ActionChip>(find.byType(ActionChip)))
    if (c.tooltip case final t? when t.startsWith('Ir a ')) t.substring(5),
];

void main() {
  group('Home', () {
    testWidgets('two of the same name are one chip', (tester) async {
      // The stop, and the neighbourhood it is named after.
      final stop = Place.point(epn, name: 'La Floresta');
      final area = Place.point(
        LatLng(epn.latitude + .008, epn.longitude),
        name: 'La Floresta',
      );
      await pumpApp(
        tester,
        prefs: {
          'search.recents': jsonEncode([stop.toJson(), area.toJson()]),
        },
      );
      expect(_chips(tester), ['La Floresta']);
      await tearDownApp(tester);
    });

    testWidgets('a point on the map goes by its street', (tester) async {
      final corner = Place.near(epn, 'Av. Colón y Reina Victoria');
      await pumpApp(
        tester,
        prefs: {
          'search.recents': jsonEncode([corner.toJson()]),
        },
      );
      final chip = find.byTooltip('Ir a Cerca de Av. Colón y Reina Victoria');
      expect(
        find.descendant(
          of: chip,
          matching: find.text('Av. Colón y Reina Victoria', findRichText: true),
        ),
        findsOneWidget,
      );
      await tearDownApp(tester);
    });

    testWidgets('larger text gets a wider chip', (tester) async {
      final corner = Place.near(epn, 'Av. Universitaria y Av. La Gasca');
      final widths = <double>[];
      for (final scaler in const [TextScaler.noScaling, LargestAndroidText()]) {
        await pumpApp(
          tester,
          textScaler: scaler,
          prefs: {
            'search.recents': jsonEncode([corner.toJson()]),
          },
        );
        final name = find.descendant(
          of: find.byTooltip('Ir a ${corner.name}'),
          matching: find.text(corner.brief, findRichText: true),
        );
        widths.add(tester.getSize(name.first).width);
        expectNoLayoutErrors(tester);
        await tearDownApp(tester);
      }
      expect(widths, [180, 240]);
    });

    testWidgets('the place of this hour jumps ahead, and only then', (
      tester,
    ) async {
      var now = monday(7);
      final c = await pumpApp(
        tester,
        clock: () => now,
        prefs: {
          ..._home,
          ..._went(monday(7), [6, 7]),
        },
      );
      expect(_chips(tester), ['EPN', 'Casa']);
      // The app stays open until the afternoon.
      now = monday(15);
      await tester.pump(const Duration(minutes: 1));
      await tester.pump();
      expect(_chips(tester), ['Casa']);
      expect(c.read(habitsProvider).outings, hasLength(2));
      await tearDownApp(tester);
    });

    testWidgets('a saved place keeps its name, and is there once', (
      tester,
    ) async {
      await pumpApp(
        tester,
        clock: () => monday(7),
        prefs: {
          'planner.savedPlaces': jsonEncode([
            for (final (kind, label, place) in [
              ('home', 'Casa', _mall),
              ('uni', 'La Poli', _epn),
            ])
              {
                'id': kind,
                'kind': kind,
                'label': label,
                'place': place.toJson(),
              },
          ]),
          ..._went(monday(7), [6, 7]),
        },
      );
      expect(_chips(tester), ['La Poli', 'Casa']);
      await tearDownApp(tester);
    });

    testWidgets('who is already there goes somewhere else', (tester) async {
      await pumpApp(
        tester,
        clock: () => monday(7),
        prefs: {
          ..._home,
          ..._went(monday(7), [6, 7]),
        },
        locationService: FakeLocationService(
          current_: LocationStatus.granted,
          position: epn,
        ),
      );
      expect(_chips(tester), ['Casa']);
      await tearDownApp(tester);
    });

    testWidgets('a chip and the trip that follows are one outing', (
      tester,
    ) async {
      final c = await pumpApp(tester, prefs: _home);
      await tester.tap(find.byType(ActionChip).first);
      await settle(tester);
      final outing = c.read(habitsProvider).outings.single;
      expect(outing.to.name, 'Casa');
      expect(outing.from, isNull);

      await startTrip(tester, c);
      await startTrip(tester, c);
      final outings = c.read(habitsProvider).outings;
      expect([for (final o in outings) o.to.name], ['Casa', 'EPN']);
      expect(outings.last.from, ccElRecreo);
      expect(outings.last.arriveAt, isNotNull);
      await tearDownApp(tester);
    });

    testWidgets('the hour to leave does not stay behind', (tester) async {
      var now = monday(6);
      await pumpApp(
        tester,
        clock: () => now,
        prefs: {
          'planner.trips': jsonEncode([
            RecurringTrip(
              id: 't1',
              from: _mall,
              to: _epn,
              days: const {1},
              arriveBy: const TimeOfDay(hour: 8, minute: 0),
            ).toJson(),
          ]),
        },
      );
      final card = find.textContaining('Para llegar a EPN');
      String said() => tester.widgetList<Text>(card).isNotEmpty
          ? tester.widget<Text>(card).textSpan?.toPlainText() ??
                tester.widget<Text>(card).data!
          : '';
      expect(said(), contains('sal a las 07:'));
      now = monday(7, 55);
      await tester.pump(const Duration(minutes: 1));
      await tester.pump();
      expect(said(), endsWith('sal ya'));
      now = monday(12);
      await tester.pump(const Duration(minutes: 1));
      await tester.pump();
      expect(card, findsNothing);
      await tearDownApp(tester);
    });
  });

  group('Mis viajes', () {
    final often = {
      ..._home,
      ..._went(monday(7), [3, 4, 5], from: ccElRecreo),
    };

    testWidgets('offers to save the trip made again and again', (tester) async {
      final c = await pumpApp(
        tester,
        clock: () => monday(10),
        location: '/planner',
        prefs: often,
      );
      expect(find.text('Casa → EPN'), findsOneWidget);
      expect(
        find.textContaining('Lo hiciste 3 días en las últimas 4 semanas'),
        findsOneWidget,
      );
      await tester.tap(find.text('Guardar viaje'));
      await settle(tester);
      expect(find.text('Nuevo viaje frecuente'), findsOneWidget);
      expect(find.text('08:00'), findsOneWidget);
      final save = find.widgetWithText(FilledButton, 'Guardar viaje');
      await tester.dragUntilVisible(
        save,
        find.byType(ListView).last,
        const Offset(0, -200),
      );
      await settle(tester);
      await tester.tap(save);
      await settle(tester);
      final trip = c.read(recurringTripsProvider).single;
      expect(trip.from.name, 'Casa');
      expect(trip.to.name, 'EPN');
      expect(trip.arriveBy, const TimeOfDay(hour: 8, minute: 0));
      expect(trip.id, isNot('suggested'));
      expect(find.text('Guardar viaje'), findsNothing);

      // Deleted: it does not come back as an offer.
      c.read(recurringTripsProvider.notifier).remove(trip.id);
      await settle(tester);
      expect(find.text('Guardar viaje'), findsNothing);
      expectNoLayoutErrors(tester);
      await tearDownApp(tester);
    });

    testWidgets('a no is a no', (tester) async {
      await pumpApp(
        tester,
        clock: () => monday(10),
        location: '/planner',
        prefs: often,
        textScale: 1.3,
      );
      await tester.drag(find.byType(ListView).last, const Offset(0, -600));
      await settle(tester);
      await tester.tap(find.text('No, gracias'));
      await settle(tester);
      expect(find.text('Guardar viaje'), findsNothing);
      expect(find.textContaining('Guarda un viaje'), findsOneWidget);
      expectNoLayoutErrors(tester);
      await tearDownApp(tester);
    });
  });
}
