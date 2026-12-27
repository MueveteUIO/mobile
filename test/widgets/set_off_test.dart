import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:muevete_uio/features/map/application/location_controller.dart';
import 'package:muevete_uio/features/routing/application/places.dart';
import 'package:muevete_uio/features/routing/application/route_query.dart';

import '../fixtures/fixtures.dart';
import 'harness.dart';

/// The button of a route, for someone who may be anywhere.
void main() {
  /// Opens El Recreo - EPN with the rider at [here], [ahead] of the hour.
  Future<ProviderContainer> open(
    WidgetTester tester,
    LatLng here, {
    Duration ahead = Duration.zero,
  }) async {
    final now = monday(10);
    final c = await pumpApp(
      tester,
      clock: () => now,
      locationService: FakeLocationService(
        current_: LocationStatus.granted,
        position: here,
      ),
    );
    unawaited(c.read(locationControllerProvider.notifier).locate());
    await settle(tester, 3);
    await pushTo(
      tester,
      c,
      RouteQuery(
        origin: Place.point(ccElRecreo, name: 'CC El Recreo'),
        destination: Place.point(epn, name: 'EPN'),
        departAt: now.add(ahead),
      ).location('/0'),
    );
    expectNoLayoutErrors(tester);
    return c;
  }

  testWidgets('at the start the trip begins', (tester) async {
    final c = await open(tester, ccElRecreo);
    await tester.tap(find.text('Iniciar viaje'));
    await settle(tester);
    expect(currentLocation(c), '/trip');
    await tearDownApp(tester);
  });

  testWidgets('at the destination, it is the way back that begins', (
    tester,
  ) async {
    await open(tester, epn);
    expect(find.text('Iniciar viaje'), findsNothing);
    expect(find.text('Ya estás en el destino'), findsOneWidget);
    await tester.tap(find.text('Invertir el viaje'));
    await settle(tester);
    expect(
      find.bySemanticsLabel(RegExp('^Rutas de EPN a CC El Recreo')),
      findsOneWidget,
    );
    await tearDownApp(tester);
  });

  testWidgets('from anywhere else, a trip from there', (tester) async {
    await open(tester, const LatLng(-0.2900, -78.5300));
    expect(find.text('Iniciar viaje'), findsNothing);
    expect(
      find.text('Empieza a 4,2 km de ti', findRichText: true),
      findsOneWidget,
    );
    await tester.tap(find.text('Salir desde aquí'));
    await settle(tester);
    expect(
      find.bySemanticsLabel(RegExp('^Rutas de tu ubicación a EPN')),
      findsOneWidget,
    );
    await tearDownApp(tester);
  });

  testWidgets('one for later is looked up from anywhere', (tester) async {
    await open(tester, epn, ahead: const Duration(hours: 5));
    expect(find.text('Iniciar viaje'), findsOneWidget);
    await tearDownApp(tester);
  });
}
