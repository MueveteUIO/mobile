import 'dart:convert';

import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:muevete_uio/data/providers.dart';
import 'package:muevete_uio/features/planner/application/saved_places.dart';
import 'package:muevete_uio/features/routing/application/places.dart';

import '../fixtures/fixtures.dart';
import 'harness.dart';

void main() {
  testWidgets('a long press on the map opens what can be done there', (
    tester,
  ) async {
    await pumpApp(tester);
    final map = tester.getTopLeft(find.byType(FlutterMap));
    await tester.longPressAt(map + const Offset(180, 200));
    // The numbers of the coordinates follow the Numerals Rule: see settle.
    await settle(tester);
    expect(find.text('Punto en el mapa'), findsOneWidget);
    for (final action in ['Ir aquí', 'Salir desde aquí', 'Hasta dónde llego']) {
      expect(find.text(action), findsOneWidget);
    }

    await tester.tap(find.text('Hasta dónde llego'));
    await settle(tester);
    expect(find.text('Desde un punto en el mapa'), findsOneWidget);
    await tearDownApp(tester);
  });

  testWidgets('points searched before they had names get one', (tester) async {
    final c = await pumpApp(
      tester,
      prefs: {
        'search.recents': jsonEncode([
          // Two taps on the same spot, and somewhere with nothing around.
          Place.point(ccElRecreo).toJson(),
          Place.point(
            LatLng(ccElRecreo.latitude + 0.0001, ccElRecreo.longitude),
          ).toJson(),
          Place.point(epn, name: 'EPN').toJson(),
          Place.point(const LatLng(-0.1, -78.2)).toJson(),
        ]),
      },
    );
    // The places are read in another isolate.
    List<Place> recents() => c.read(recentPlacesProvider);
    for (var i = 0; i < 100 && recents().first.unnamed; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 20));
    }
    final names = [for (final p in recents()) p.name];
    expect(names, [startsWith('Cerca de '), 'EPN', 'Punto en el mapa']);
    expect(
      c.read(sharedPreferencesProvider).getString('search.recents'),
      contains(names.first),
    );
    await tearDownApp(tester);
  });

  testWidgets('two points called by the same corner are one', (tester) async {
    Place near(double metres) => Place.near(
      LatLng(ccElRecreo.latitude + metres / 111195, ccElRecreo.longitude),
      'Av. Maldonado y Ayapamba',
    );
    final c = await pumpApp(
      tester,
      prefs: {
        'search.recents': jsonEncode([
          near(0).toJson(),
          near(300).toJson(),
          near(2000).toJson(),
        ]),
      },
    );
    List<double> recents() => [
      for (final p in c.read(recentPlacesProvider)) p.position.latitude,
    ];
    expect(recents(), [
      near(0).position.latitude,
      near(2000).position.latitude,
    ]);
    c.read(recentPlacesProvider.notifier).add(near(-200));
    expect(recents(), [
      near(-200).position.latitude,
      near(2000).position.latitude,
    ]);
    await tearDownApp(tester);
  });

  testWidgets('holding a recent search takes only that one away', (
    tester,
  ) async {
    final c = await pumpApp(
      tester,
      prefs: {
        'search.recents': jsonEncode([
          Place.point(epn, name: 'EPN').toJson(),
          Place.point(ccElRecreo, name: 'El Recreo').toJson(),
        ]),
      },
    );
    await pushTo(tester, c, '/search');
    await tester.longPress(find.text('EPN'));
    await settle(tester);
    expect(find.text('¿Quitar «EPN»?'), findsOneWidget);
    await tester.tap(find.text('Eliminar'));
    await settle(tester);
    expect(find.text('EPN'), findsNothing);
    expect(find.text('El Recreo'), findsOneWidget);
    expect(
      c.read(sharedPreferencesProvider).getString('search.recents'),
      isNot(contains('EPN')),
    );
    await tearDownApp(tester);
  });

  test('a name without a proper noun goes in lower case', () {
    expect(Place.point(epn).spoken, 'un punto en el mapa');
    expect(Place.current(epn).spoken, 'tu ubicación');
    expect(Place.point(epn, name: 'EPN').spoken, 'EPN');
  });
}
