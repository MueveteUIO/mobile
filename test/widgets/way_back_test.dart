import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:muevete_uio/features/map/application/location_controller.dart';
import 'package:muevete_uio/features/routing/application/places.dart';
import 'package:muevete_uio/features/routing/application/route_query.dart';
import 'package:muevete_uio/features/routing/presentation/widgets/route_card.dart';

import '../fixtures/fixtures.dart';
import 'harness.dart';

String _trip(DateTime at, [String suffix = '']) => RouteQuery(
  origin: Place.point(ccElRecreo, name: 'CC El Recreo'),
  destination: Place.point(epn, name: 'EPN'),
  departAt: at,
).location(suffix);

Map<String, Object> _home(LatLng at) => {
  'planner.savedPlaces': jsonEncode([
    {
      'id': 'p1',
      'kind': 'home',
      'label': 'Casa',
      'place': Place.point(at, name: 'Mi calle').toJson(),
    },
  ]),
};

void main() {
  group('Going out', () {
    testWidgets('in the morning nobody asks about the last bus', (
      tester,
    ) async {
      final c = await pumpApp(tester);
      await pushTo(tester, c, _trip(monday(10), '/0'));
      expect(find.textContaining('volver'), findsNothing);
      await tearDownApp(tester);
    });

    testWidgets('in the evening it says until when to come back', (
      tester,
    ) async {
      final c = await pumpApp(tester);
      await pushTo(tester, c, _trip(monday(21), '/0'));
      expect(
        find.textContaining(RegExp(r'^Para volver, sal antes de las 2[23]:')),
        findsOneWidget,
      );
      await tester.tap(find.text('Ver vuelta'));
      await settle(tester);
      expect(find.byType(RouteCard), findsWidgets);
      // The way back that is offered is the last one, and it is there.
      expect(find.textContaining('Sal antes de las'), findsWidgets);
      expectNoLayoutErrors(tester);
      await tearDownApp(tester);
    });

    testWidgets('and when it is too late to', (tester) async {
      final c = await pumpApp(tester);
      await pushTo(tester, c, _trip(sunday(21, 50), '/0'));
      expect(
        find.text('Cuando llegues, casi no habrá buses para volver.'),
        findsOneWidget,
      );
      expect(find.text('Ver vuelta'), findsNothing);
      await tearDownApp(tester);
    });

    testWidgets('going home there is no way back to look for', (tester) async {
      final c = await pumpApp(tester, prefs: _home(epn));
      await pushTo(tester, c, _trip(monday(21), '/0'));
      expect(find.textContaining('volver'), findsNothing);
      await tearDownApp(tester);
    });

    testWidgets('only a trip near closing time is in a hurry', (tester) async {
      final c = await pumpApp(tester);
      await pushTo(tester, c, _trip(sunday(21, 30)));
      expect(find.textContaining('Sal antes de las 21:'), findsWidgets);
      await goTo(tester, c, '/');
      await pushTo(tester, c, _trip(sunday(12)));
      expect(find.byType(RouteCard), findsWidgets);
      expect(find.textContaining('Sal antes de las'), findsNothing);
      await tearDownApp(tester);
    });
  });

  group('At home screen', () {
    Future<void> open(WidgetTester tester, DateTime now, LatLng at) => pumpApp(
      tester,
      size: const Size(360, 1200),
      prefs: _home(ccElRecreo),
      clock: () => now,
      locationService: FakeLocationService(
        current_: LocationStatus.granted,
        position: at,
      ),
    );
    final card = find.textContaining('Para volver a Casa, sal antes de las');

    testWidgets('at night, away: until when there are buses home', (
      tester,
    ) async {
      await open(tester, sunday(20, 30), epn);
      expect(card, findsOneWidget);
      await tester.tap(find.text('Ver ruta'));
      await settle(tester);
      expect(find.byType(RouteCard), findsWidgets);
      expectNoLayoutErrors(tester);
      await tearDownApp(tester);
    });

    testWidgets('not at noon, nor already home', (tester) async {
      await open(tester, sunday(12), epn);
      expect(card, findsNothing);
      await tearDownApp(tester);
      await open(tester, sunday(20, 30), ccElRecreo);
      expect(card, findsNothing);
      await tearDownApp(tester);
    });
  });
}
