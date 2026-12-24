import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:muevete_uio/core/theme/app_theme.dart';
import 'package:muevete_uio/features/map/vector/route_vector_map.dart';

import 'fake_map_engine.dart';

const _south = [LatLng(-0.30, -78.55), LatLng(-0.25, -78.52)];
const _north = [LatLng(-0.15, -78.49), LatLng(-0.10, -78.47)];

Widget _map(List<LatLng> path, {LatLng? end, bool still = false}) =>
    MaterialApp(
      theme: AppTheme.light(),
      home: MediaQuery(
        data: MediaQueryData(disableAnimations: still),
        child: RouteVectorMap(
          parts: [RoutePart(path, Colors.red)],
          stops: [for (final p in path) RouteStop(p, Colors.red)],
          destination: end,
        ),
      ),
    );

List<(double, double)> _drawn(List<LatLng> path) => [
  for (final p in path) (p.longitude, p.latitude),
];

/// The images of the map are drawn outside the clock of the tests.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    await tester.pump(const Duration(milliseconds: 200));
  }
}

void main() {
  for (final still in [false, true]) {
    testWidgets('another route on the same map takes the place of the first, '
        '${still ? 'without' : 'with'} animations', (tester) async {
      final engine = FakeMapEngine.install();
      await tester.pumpWidget(_map(_south, end: _south.last, still: still));
      await _settle(tester);
      expect(engine.pointsOf('route'), _drawn(_south));
      expect(engine.pointsOf('route-stops'), _drawn(_south));
      expect(engine.pointsOf('route-end'), _drawn([_south.last]));
      final framed = engine.cameras.last;

      await tester.pumpWidget(_map(_north, end: _north.last, still: still));
      await _settle(tester);
      expect(engine.pointsOf('route'), _drawn(_north));
      expect(engine.pointsOf('route-stops'), _drawn(_north));
      expect(engine.pointsOf('route-end'), _drawn([_north.last]));
      expect(engine.cameras.last, isNot(framed));
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 6));
    });
  }

  testWidgets('the same route again does not move the map', (tester) async {
    final engine = FakeMapEngine.install();
    await tester.pumpWidget(_map(_south));
    await _settle(tester);
    final moves = engine.cameras.length;
    // A new list with the same points, as every rebuild of the page makes.
    await tester.pumpWidget(_map([..._south]));
    await _settle(tester);
    expect(engine.cameras, hasLength(moves));
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 6));
  });
}
