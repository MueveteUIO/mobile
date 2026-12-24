import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:muevete_uio/features/planner/application/planner_rules.dart';
import 'package:muevete_uio/features/planner/application/recurring_trips.dart';
import 'package:muevete_uio/features/planner/application/saved_places.dart';
import 'package:muevete_uio/features/routing/application/places.dart';

import '../fixtures/fixtures.dart';
import 'harness.dart';

final _home = Place.point(ccElRecreo, name: 'CC El Recreo');
final _uni = Place.point(epn, name: 'EPN');

const _casa = SavedPlace(
  id: 'p1',
  kind: SavedPlaceKind.home,
  label: 'Casa',
  place: Place(
    name: 'CC El Recreo',
    position: ccElRecreo,
    kind: PlaceKind.mapPoint,
  ),
);

Map<String, Object> _seed() => {
  'planner.savedPlaces': jsonEncode([
    _casa.toJson(),
    {'id': 'p2', 'kind': 'uni', 'label': 'U', 'place': _uni.toJson()},
  ]),
  'planner.trips': jsonEncode([
    {
      'id': 't1',
      'from': _home.toJson(),
      'to': _uni.toJson(),
      'days': [1, 2, 3, 4, 5],
      'arriveBy': 8 * 60,
      'criterion': 'fastest',
      'notify': false,
    },
  ]),
};

void main() {
  group('PlannerRules (business rules)', () {
    test('place name: required, max length, unique ignoring case', () {
      expect(PlannerRules.placeLabel('  ', const []), isNotNull);
      expect(PlannerRules.placeLabel('x' * 31, const []), contains('30'));
      expect(
        PlannerRules.placeLabel(' casa ', const [_casa]),
        contains('Casa'),
      );
      expect(PlannerRules.placeLabel('Gimnasio', const [_casa]), isNull);
    });

    test('Casa, U and Trabajo are unique; Lugar can repeat', () {
      expect(
        PlannerRules.placeKind(SavedPlaceKind.home, const [_casa]),
        isNotNull,
      );
      expect(
        PlannerRules.placeKind(SavedPlaceKind.work, const [_casa]),
        isNull,
      );
      expect(
        PlannerRules.placeKind(SavedPlaceKind.other, const [_casa]),
        isNull,
      );
    });

    test('location is required and cannot repeat another saved place', () {
      expect(PlannerRules.placeLocation(null, const []), isNotNull);
      expect(
        PlannerRules.placeLocation(Place.point(ccElRecreo), const [_casa]),
        contains('Casa'),
      );
      expect(PlannerRules.placeLocation(_uni, const [_casa]), isNull);
    });

    test('trip needs two different places, a day and service hours', () {
      expect(PlannerRules.tripPlaces(null, _uni), isNotNull);
      expect(
        PlannerRules.tripPlaces(_home, Place.point(ccElRecreo)),
        isNotNull,
      );
      expect(PlannerRules.tripPlaces(_home, _uni), isNull);
      expect(PlannerRules.tripDays(const {}), isNotNull);
      expect(PlannerRules.tripDays(const {1}), isNull);
      expect(
        PlannerRules.tripArrival(const TimeOfDay(hour: 5, minute: 59)),
        isNotNull,
      );
      expect(
        PlannerRules.tripArrival(const TimeOfDay(hour: 22, minute: 1)),
        isNotNull,
      );
      expect(
        PlannerRules.tripArrival(const TimeOfDay(hour: 6, minute: 0)),
        isNull,
      );
      expect(
        PlannerRules.tripArrival(const TimeOfDay(hour: 22, minute: 0)),
        isNull,
      );
    });

    test('same trip at the same time on a shared day is a duplicate', () {
      final t = RecurringTrip(
        id: 't1',
        from: _home,
        to: _uni,
        days: const {1, 2},
        arriveBy: const TimeOfDay(hour: 8, minute: 0),
      );
      String? dup(Set<int> days, int hour) => PlannerRules.tripDuplicate(
        from: _home,
        to: _uni,
        days: days,
        arriveBy: TimeOfDay(hour: hour, minute: 0),
        others: [t],
      );
      expect(dup({2, 3}, 8), contains('08:00'));
      expect(dup({3}, 8), isNull); // other day
      expect(dup({1}, 9), isNull); // other time
    });
  });

  group('Planner CRUD screens', () {
    testWidgets('create place shows every validation error', (tester) async {
      final c = await pumpApp(tester, prefs: _seed());
      await goTo(tester, c, '/planner/place/new?kind=home');
      await tester.enterText(find.byType(TextField), 'u');
      await tester.tap(find.text('Guardar'));
      await settle(tester);
      expect(find.textContaining('Ya guardaste tu Casa'), findsOneWidget);
      expect(find.text('Ya tienes un lugar llamado «U».'), findsOneWidget);
      expect(find.text('Elige la ubicación del lugar.'), findsOneWidget);
      expect(c.read(savedPlacesProvider), hasLength(2));
      await tearDownApp(tester);
    });

    testWidgets('update place renames it in memory', (tester) async {
      final c = await pumpApp(tester, prefs: _seed());
      await goTo(tester, c, '/planner/place/p1');
      expect(find.text('Editar lugar'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'Casa de mis papás');
      await tester.tap(find.text('Guardar cambios'));
      await settle(tester);
      expect(
        c.read(savedPlacesProvider.notifier).byId('p1')!.label,
        'Casa de mis papás',
      );
      expect(find.text('Casa de mis papás'), findsOneWidget); // back in list
      await tearDownApp(tester);
    });

    testWidgets('duplicate trip is rejected', (tester) async {
      final c = await pumpApp(tester, prefs: _seed());
      await goTo(tester, c, '/planner/trip/new');
      // Defaults: Casa → U, L–V, 08:00 — same as the seeded trip.
      await tester.scrollUntilVisible(find.text('Guardar viaje'), 200);
      await tester.tap(find.text('Guardar viaje'));
      await settle(tester);
      expect(
        find.textContaining('Ya tienes este viaje a las 08:00'),
        findsOneWidget,
      );
      expect(c.read(recurringTripsProvider), hasLength(1));
      await tearDownApp(tester);
    });

    for (final scale in [1.0, 1.3, 2.0]) {
      testWidgets('the week stays in one row at text x$scale', (tester) async {
        await pumpApp(
          tester,
          location: '/planner/trip/new',
          prefs: _seed(),
          textScale: scale,
          size: const Size(360, 800),
        );
        final days = [for (final d in kDayNames) find.bySemanticsLabel(d)];
        final first = tester.getRect(days.first);
        for (final d in days) {
          final r = tester.getRect(d);
          expect(r.top, closeTo(first.top, 1));
          expect(r.width, closeTo(first.width, 0.5));
          expect(r.height, greaterThanOrEqualTo(48));
        }
        expect(tester.takeException(), isNull);

        // A screen reader can turn a day on, too.
        final handle = tester.ensureSemantics();
        final saturday = tester.getSemantics(days[5]);
        expect(
          saturday,
          isSemantics(isButton: true, isSelected: false, hasTapAction: true),
        );
        tester.semantics.tap(find.semantics.byLabel(kDayNames[5]));
        await tester.pump();
        expect(tester.getSemantics(days[5]), isSemantics(isSelected: true));
        handle.dispose();
        await tearDownApp(tester);
      });
    }

    testWidgets('leaving an edited form asks to discard', (tester) async {
      final c = await pumpApp(tester, prefs: _seed());
      await goTo(tester, c, '/planner/place/p1');
      await tester.enterText(find.byType(TextField), 'Otro nombre');
      await tester.pump(); // PopScope rebuilds with canPop: false
      await tester.tap(find.byType(BackButton));
      await settle(tester);
      expect(find.text('¿Descartar los cambios?'), findsOneWidget);
      await tester.tap(find.text('Seguir editando'));
      await settle(tester);
      expect(find.text('Editar lugar'), findsOneWidget);
      await tester.tap(find.byType(BackButton));
      await settle(tester);
      await tester.tap(find.text('Descartar'));
      await settle(tester);
      expect(find.text('Mis viajes'), findsWidgets);
      expect(c.read(savedPlacesProvider.notifier).byId('p1')!.label, 'Casa');
      await tearDownApp(tester);
    });

    testWidgets('delete trip from its form after confirming', (tester) async {
      final c = await pumpApp(tester, prefs: _seed());
      await goTo(tester, c, '/planner/trip/t1');
      await tester.tap(find.byTooltip('Eliminar viaje'));
      await settle(tester);
      expect(find.text('¿Eliminar este viaje?'), findsOneWidget);
      await tester.tap(find.text('Eliminar'));
      await settle(tester);
      expect(c.read(recurringTripsProvider), isEmpty);
      await tearDownApp(tester);
    });
  });
}
