import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:muevete_uio/features/routing/application/places.dart';
import 'package:muevete_uio/features/routing/application/route_query.dart';

import '../fixtures/fixtures.dart';
import 'harness.dart';

void main() {
  final trips = <String, (LatLng, LatLng)>{
    'northbound': (ccElRecreo, epn),
    'southbound': (epn, ccElRecreo),
  };
  for (final MapEntry(key: name, value: (from, to)) in trips.entries) {
    for (final (size, scale) in const [
      (Size(360, 640), 1.0),
      (Size(375, 833), 1.0),
      (Size(360, 760), 2.0),
    ]) {
      testWidgets('$name, the pin is clear of the buttons on $size, ×$scale', (
        tester,
      ) async {
        await loadBodyFont(tester);
        final c = await pumpApp(tester, size: size, textScale: scale);
        await pushTo(
          tester,
          c,
          RouteQuery(
            origin: Place.point(from, name: 'Origen'),
            destination: Place.point(to, name: 'Destino'),
            departAt: monday(10),
          ).location('/0'),
        );
        await settle(tester, 5);
        final pin = tester.getRect(find.byIcon(Icons.location_on).first);
        final credits = tester.getRect(find.text('© OpenStreetMap'));
        expect(pin.overlaps(credits), isFalse, reason: '$credits, pin $pin');
        for (final button in ['Volver', 'Compartir la ruta']) {
          final b = tester.getRect(find.byTooltip(button));
          expect(pin.overlaps(b), isFalse, reason: '$button $b, pin $pin');
          expect(credits.overlaps(b), isFalse, reason: '$button, $credits');
        }
        // Nor is it under the sheet, which opens half way up.
        expect(pin.bottom, lessThan(size.height / 2));
        // The buttons' row lets the finger through to the credits.
        await tester.tap(find.text('© OpenStreetMap'));
        await settle(tester);
        expect(find.text('Datos del mapa'), findsOneWidget);
        await tearDownApp(tester);
      });
    }
  }
}
