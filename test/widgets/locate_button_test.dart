// The "mi ubicación" button must move the camera even when the rider has
// not touched the map yet. flutter_map only reports camera changes after a
// move, so a screen that waited for that callback to call the map "ready"
// silently dropped every flight at launch.

import 'package:flutter/widgets.dart' show AppLifecycleState;
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:muevete_uio/features/map/application/location_controller.dart';

import 'harness.dart';

const _epn = LatLng(-0.2105, -78.4890);
const _distance = Distance();

MapCamera _camera(WidgetTester tester) =>
    tester.widget<FlutterMap>(find.byType(FlutterMap)).mapController!.camera;

Future<void> _fly(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  testWidgets('first fix at launch flies to the rider without a gesture', (
    tester,
  ) async {
    await pumpApp(
      tester,
      locationService: FakeLocationService(
        current_: LocationStatus.granted,
        position: _epn,
      ),
    );
    await _fly(tester);
    expect(_distance(_camera(tester).center, _epn), lessThan(5));
    expect(find.byTooltip('Siguiendo tu ubicación'), findsOneWidget);
    await tearDownApp(tester);
  });

  testWidgets('tapping the button recenters after the rider panned away', (
    tester,
  ) async {
    await pumpApp(
      tester,
      locationService: FakeLocationService(
        current_: LocationStatus.granted,
        position: _epn,
      ),
    );
    await _fly(tester);
    await tester.drag(find.byType(FlutterMap), const Offset(-250, 300));
    await _fly(tester);
    expect(_distance(_camera(tester).center, _epn), greaterThan(200));
    expect(find.byTooltip('Mostrar mi ubicación'), findsOneWidget);

    await tester.tap(find.byTooltip('Mostrar mi ubicación'));
    await _fly(tester);
    expect(_distance(_camera(tester).center, _epn), lessThan(5));
    expect(find.byTooltip('Siguiendo tu ubicación'), findsOneWidget);
    await tearDownApp(tester);
  });

  testWidgets('after a look around the map goes back to the rider', (
    tester,
  ) async {
    await pumpApp(
      tester,
      locationService: FakeLocationService(
        current_: LocationStatus.granted,
        position: _epn,
      ),
    );
    await _fly(tester);
    await tester.drag(find.byType(FlutterMap), const Offset(-250, 300));
    await _fly(tester);
    await tester.pump(const Duration(seconds: 12));
    expect(find.byTooltip('Mostrar mi ubicación'), findsOneWidget);
    // Still looking: every touch starts the wait again.
    await tester.drag(find.byType(FlutterMap), const Offset(-40, 0));
    await _fly(tester);
    await tester.pump(const Duration(seconds: 12));
    expect(find.byTooltip('Mostrar mi ubicación'), findsOneWidget);
    await tester.pump(const Duration(seconds: 9));
    await _fly(tester);
    expect(_distance(_camera(tester).center, _epn), lessThan(5));
    expect(find.byTooltip('Siguiendo tu ubicación'), findsOneWidget);
    await tearDownApp(tester);
  });

  testWidgets('back with location turned on, the map goes to the rider', (
    tester,
  ) async {
    final service = FakeLocationService(
      current_: LocationStatus.serviceDisabled,
      position: _epn,
    );
    await pumpApp(tester, locationService: service);
    await _fly(tester);
    expect(find.byTooltip('Usar mi ubicación (está apagada)'), findsOneWidget);

    service.current_ = LocationStatus.granted;
    for (final s in [AppLifecycleState.inactive, AppLifecycleState.resumed]) {
      tester.binding.handleAppLifecycleStateChanged(s);
    }
    await _fly(tester);
    expect(find.byTooltip('Siguiendo tu ubicación'), findsOneWidget);
    expect(_distance(_camera(tester).center, _epn), lessThan(5));
    expect(service.overlapped, isFalse);
    await tearDownApp(tester);
  });

  testWidgets('outside Quito the button explains instead of pinning', (
    tester,
  ) async {
    await pumpApp(
      tester,
      locationService: FakeLocationService(
        current_: LocationStatus.granted,
        position: const LatLng(-2.1700, -79.9224), // Guayaquil
      ),
    );
    await _fly(tester);
    await tester.tap(find.byTooltip('Mostrar mi ubicación'));
    await _fly(tester);
    expect(find.textContaining('fuera del área'), findsOneWidget);
    await tearDownApp(tester);
  });

  testWidgets('a failed fix stream is not restarted on its own', (
    tester,
  ) async {
    final service = FakeLocationService(
      current_: LocationStatus.granted,
      position: _epn,
      failTracking: true,
    );
    final c = await pumpApp(tester, locationService: service);
    await _fly(tester);
    final starts = service.trackingStarts;
    expect(starts, greaterThan(0));
    final loc = c.read(locationControllerProvider.notifier);
    loc.startTracking();
    loc.startTracking();
    await tester.pump();
    expect(service.trackingStarts, starts, reason: 'no dialog loop');
    loc.startTracking(userInitiated: true);
    await tester.pump();
    expect(service.trackingStarts, starts + 1);
    await tearDownApp(tester);
  });
}
