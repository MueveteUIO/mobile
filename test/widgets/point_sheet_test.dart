import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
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

  test('a name without a proper noun goes in lower case', () {
    expect(Place.point(epn).spoken, 'un punto en el mapa');
    expect(Place.current(epn).spoken, 'tu ubicación');
    expect(Place.point(epn, name: 'EPN').spoken, 'EPN');
  });
}
