import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:muevete_uio/core/widgets/widgets.dart';
import 'package:muevete_uio/features/map/application/location_controller.dart';
import 'package:muevete_uio/features/routing/application/places.dart';
import 'package:muevete_uio/features/routing/application/route_query.dart';
import 'package:muevete_uio/features/routing/presentation/reach_screen.dart';
import 'package:muevete_uio/features/routing/presentation/results_screen.dart';
import 'package:muevete_uio/features/routing/presentation/widgets/depart_time_button.dart';

import '../fixtures/fixtures.dart';
import 'harness.dart';

String _from(DateTime? at) =>
    RouteQuery.reach(Place.point(ccElRecreo, name: 'CC El Recreo'), at: at);

/// Taps the map at a place, whatever the camera shows.
Future<void> _tapAt(WidgetTester tester, LatLng p) async {
  final map = find.byType(FlutterMap);
  final camera = MapCamera.of(tester.element(find.byType(PolygonLayer)));
  await tester.tapAt(tester.getTopLeft(map) + camera.latLngToScreenOffset(p));
  await settle(tester);
}

Future<void> _press(WidgetTester tester, Finder f) async {
  await tester.ensureVisible(f);
  await settle(tester, 5);
  await tester.tap(f);
  await settle(tester);
}

void main() {
  testWidgets('draws four areas and sorts the places by time', (tester) async {
    final c = await pumpApp(
      tester,
      clock: () => monday(10),
      prefs: {
        'planner.savedPlaces': jsonEncode([
          {
            'id': 'p1',
            'kind': 'uni',
            'label': 'Mi facultad',
            'place': Place.point(epn, name: 'EPN').toJson(),
          },
        ]),
      },
    );
    await pushTo(tester, c, _from(null));
    expect(find.text('Desde CC El Recreo'), findsOneWidget);
    final labels = ['15 min', '30 min', '45 min', '60 min'];
    for (final l in labels) {
      expect(
        find.descendant(of: find.byType(MarkerLayer), matching: find.text(l)),
        findsOneWidget,
      );
    }
    expect(find.text('Mi facultad'), findsOneWidget);
    final minutes = [
      for (final t in tester.widgetList<ListTile>(find.byType(ListTile)))
        int.parse((t.trailing! as NumText).data.replaceAll(' min', '')),
    ];
    expect(minutes, isNotEmpty);
    expect(minutes, orderedEquals([...minutes]..sort()));
    expectNoLayoutErrors(tester);
    await tearDownApp(tester);
  });

  testWidgets('a tap on the map tells how long it takes there', (tester) async {
    final c = await pumpApp(tester, clock: () => monday(10));
    await pushTo(tester, c, _from(null));
    await _tapAt(tester, epn);
    expect(find.textContaining('Llegas a las 1'), findsOneWidget);

    // Back only takes the point away.
    await tester.tap(find.byTooltip('Volver'));
    await settle(tester);
    expect(find.textContaining('Llegas a las'), findsNothing);
    expect(find.byType(ReachScreen), findsOneWidget);

    await _tapAt(tester, epn);
    await _press(tester, find.text('Ver rutas'));
    expect(find.byType(ResultsScreen), findsOneWidget);
    expectNoLayoutErrors(tester);
    await tearDownApp(tester);
  });

  testWidgets('one can go on from the point asked about', (tester) async {
    final c = await pumpApp(tester, clock: () => monday(10));
    await pushTo(tester, c, _from(null));
    await _tapAt(tester, epn);
    await _press(tester, find.text('Salir desde aquí'));
    expect(find.text('Desde CC El Recreo'), findsNothing);
    expect(find.byType(PolygonLayer), findsOneWidget);
    // El Recreo is now a place to go to.
    expect(find.byType(ListTile), findsWidgets);
    await tearDownApp(tester);
  });

  testWidgets('at night it says when the buses are back', (tester) async {
    final c = await pumpApp(
      tester,
      clock: () => monday(2),
      size: const Size(400, 1600),
    );
    await pushTo(tester, c, _from(null));
    expect(find.text('A esta hora casi no pasan buses.'), findsOneWidget);
    await _press(tester, find.textContaining('Ver a las 0'));
    expect(find.text('A esta hora casi no pasan buses.'), findsNothing);
    expect(
      tester.widget<DepartTimeButton>(find.byType(DepartTimeButton)).at,
      monday(5),
    );
    await tearDownApp(tester);
  });

  testWidgets('from where the rider is, or from where they say', (
    tester,
  ) async {
    final here = FakeLocationService(
      current_: LocationStatus.granted,
      position: ccElRecreo,
    );
    var c = await pumpApp(
      tester,
      clock: () => monday(10),
      locationService: here,
    );
    await pushTo(tester, c, '/reach');
    expect(find.byType(ReachScreen), findsOneWidget);
    await tearDownApp(tester);

    c = await pumpApp(tester, clock: () => monday(10));
    await pushTo(tester, c, '/reach');
    expect(find.byType(ReachScreen), findsNothing);
    expect(find.text('Elegir desde dónde salgo'), findsOneWidget);
    await tearDownApp(tester);
  });

  testWidgets('it is one tap away from the layers of the map', (tester) async {
    await pumpApp(
      tester,
      clock: () => monday(10),
      locationService: FakeLocationService(
        current_: LocationStatus.granted,
        position: ccElRecreo,
      ),
    );
    await tester.tap(find.byTooltip('Capas y tipo de mapa'));
    await settle(tester);
    await tester.ensureVisible(find.text('Hasta dónde llego'));
    await settle(tester, 5);
    await tester.tap(find.text('Hasta dónde llego'));
    await settle(tester);
    expect(find.byType(ReachScreen), findsOneWidget);
    expectNoLayoutErrors(tester);
    await tearDownApp(tester);
  });

  for (final mode in [ThemeMode.light, ThemeMode.dark]) {
    testWidgets('large text fits on a small phone, ${mode.name}', (
      tester,
    ) async {
      final c = await pumpApp(
        tester,
        clock: () => monday(2),
        size: const Size(320, 640),
        textScale: 2,
        themeMode: mode,
      );
      await pushTo(tester, c, _from(null));
      expectNoLayoutErrors(tester);
      await _tapAt(tester, ccElRecreo);
      expect(find.text('Ver rutas'), findsOneWidget);
      expectNoLayoutErrors(tester);
      await tearDownApp(tester);
    });
  }
}
