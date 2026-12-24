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
    for (final size in const [Size(360, 640), Size(375, 833)]) {
      testWidgets('$name, the pin is clear of the buttons on $size', (
        tester,
      ) async {
        final c = await pumpApp(tester, size: size);
        await pushTo(
          tester,
          c,
          RouteQuery(
            origin: Place.point(from, name: 'Origen'),
            destination: Place.point(to, name: 'Destino'),
            departAt: monday(10),
          ).location('/0'),
        );
        await settle(tester, 20);
        final pin = tester.getRect(find.byIcon(Icons.location_on).first);
        for (final button in ['Volver', 'Compartir la ruta']) {
          final b = tester.getRect(find.byTooltip(button));
          expect(pin.overlaps(b), isFalse, reason: '$button $b, pin $pin');
        }
        // Nor is it under the sheet, which opens half way up.
        expect(pin.bottom, lessThan(size.height / 2));
        await tearDownApp(tester);
      });
    }
  }
}
