// Window size classes: phones keep the bottom NavigationBar; from 600 dp
// (tablets, foldables, phones in landscape) the sections move to a
// NavigationRail and list content stops at a readable width.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:movilidad_uio/core/widgets/adaptive.dart';

import 'harness.dart';
import 'screens_test.dart' show routesLocation;

void main() {
  testWidgets('phone keeps the bottom navigation bar', (tester) async {
    await pumpApp(tester);
    expect(find.byType(NavigationBar), findsOneWidget);
    expect(find.byType(NavigationRail), findsNothing);
    await tearDownApp(tester);
  });

  const tablet = Size(1024, 768);
  const landscape = Size(800, 360);

  for (final (name, size) in [
    ('tablet', tablet),
    ('landscape phone', landscape),
  ]) {
    testWidgets('$name uses a navigation rail and does not overflow', (
      tester,
    ) async {
      final c = await pumpApp(tester, size: size);
      expect(find.byType(NavigationRail), findsOneWidget);
      expect(find.byType(NavigationBar), findsNothing);
      expectNoLayoutErrors(tester);
      await tester.tap(find.text('Líneas'));
      await settle(tester);
      expectNoLayoutErrors(tester);
      expect(currentLocation(c), startsWith('/lines'));
      await tearDownApp(tester);
    });
  }

  testWidgets('tablet lists stop at a readable width', (tester) async {
    final c = await pumpApp(tester, size: tablet);
    await pushTo(tester, c, routesLocation());
    final w = tester
        .getSize(
          find
              .descendant(
                of: find.byType(ReadableWidth),
                matching: find.byType(ConstrainedBox),
              )
              .first,
        )
        .width;
    expect(w, greaterThan(400));
    expect(w, lessThanOrEqualTo(AppBreakpoints.readable));
    expectNoLayoutErrors(tester);
    await tearDownApp(tester);
  });
}
