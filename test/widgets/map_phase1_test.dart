// Map phase 1: the Google-Maps-like location button cycle, one shared GPS
// stream, and trip mode that follows the bus along its route.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:muevete_uio/app.dart';
import 'package:muevete_uio/core/geo/geo.dart';
import 'package:muevete_uio/features/map/application/compass.dart';
import 'package:muevete_uio/features/map/application/location_controller.dart';
import 'package:muevete_uio/features/routing/application/route_query.dart';
import 'package:muevete_uio/features/routing/application/trip_progress.dart';
import 'package:muevete_uio/features/routing/presentation/trip_mode_screen.dart';
import 'package:muevete_uio/features/tracking/application/trip_follower.dart';

import 'harness.dart';
import 'screens_test.dart' show routesLocation;

const _epn = LatLng(-0.2105, -78.4890);

MapCamera _camera(WidgetTester tester) => tester
    .widget<FlutterMap>(find.byType(FlutterMap).first)
    .mapController!
    .camera;

Future<void> _frames(WidgetTester tester, [int n = 15]) async {
  for (var i = 0; i < n; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  testWidgets('location button cycles follow → heading-up → north-up', (
    tester,
  ) async {
    final compass = StreamController<double>.broadcast();
    addTearDown(compass.close);
    final c = await pumpApp(
      tester,
      locationService: FakeLocationService(
        current_: LocationStatus.granted,
        position: _epn,
      ),
      compass: FakeCompassService(compass.stream),
    );
    await _frames(tester);
    expect(find.byTooltip('Siguiendo tu ubicación'), findsOneWidget);

    compass.add(90); // facing east
    await _frames(tester, 2);
    expect(c.read(riderHeadingProvider), closeTo(90, 0.01));

    await tester.tap(find.byTooltip('Siguiendo tu ubicación'));
    await _frames(tester);
    expect(find.byTooltip('Siguiendo tu ubicación y rumbo'), findsOneWidget);
    // Heading-up: east points up, so the map turns -90°.
    expect(angleDelta(_camera(tester).rotation, -90).abs(), lessThan(1));
    expect(_camera(tester).zoom, greaterThanOrEqualTo(17));
    expect(find.byTooltip('Orientar el mapa al norte'), findsOneWidget);

    // The rider turns: the map turns with them, smoothly.
    compass.add(120);
    await _frames(tester);
    final h = c.read(compassProvider)!;
    expect(angleDelta(_camera(tester).rotation, -h).abs(), lessThan(1));

    await tester.tap(find.byTooltip('Siguiendo tu ubicación y rumbo'));
    await _frames(tester);
    expect(find.byTooltip('Siguiendo tu ubicación'), findsOneWidget);
    expect(angleDelta(_camera(tester).rotation, 0).abs(), lessThan(1));
    // Back at north the compass hides (it used to stay up, one frame
    // behind the rotation).
    expect(find.byTooltip('Orientar el mapa al norte'), findsNothing);

    // Taking the map releases it.
    await tester.drag(find.byType(FlutterMap).first, const Offset(0, 200));
    await _frames(tester, 3);
    expect(find.byTooltip('Mostrar mi ubicación'), findsOneWidget);
    await tearDownApp(tester);
  });

  testWidgets('one location request at a time: never two system dialogs', (
    tester,
  ) async {
    final service = FakeLocationService(
      current_: LocationStatus.granted,
      position: _epn,
    );
    await pumpApp(tester, locationService: service);
    await _frames(tester);
    expect(service.trackingStarts, 1);
    expect(service.overlapped, isFalse);
    await tearDownApp(tester);
  });

  testWidgets('"No thanks" on the accuracy dialog stops asking until a tap', (
    tester,
  ) async {
    final service = FakeLocationService(
      current_: LocationStatus.granted,
      position: _epn,
      failCurrent: true,
    );
    await pumpApp(tester, locationService: service);
    await _frames(tester);
    // The cached fix still shows the rider; the stream would re-ask.
    expect(service.trackingStarts, 0);
    await tester.tap(find.byTooltip('Siguiendo tu ubicación'));
    await _frames(tester, 3);
    expect(service.trackingStarts, 1);
    await tearDownApp(tester);
  });

  testWidgets('trip mode shares the GPS stream and follows the bus', (
    tester,
  ) async {
    final fixes = StreamController<LocationFix>();
    addTearDown(fixes.close);
    final service = FakeLocationService(
      current_: LocationStatus.granted,
      position: _epn,
      fixes: fixes.stream,
    );
    var now = DateTime.now();
    final c = await pumpApp(tester, locationService: service, clock: () => now);
    await pushTo(tester, c, routesLocation('/0/trip'));
    expect(find.byType(TripModeScreen), findsOneWidget);
    // Home map and trip mode, one GPS subscription: opened again, to go on
    // with the screen off.
    expect(service.trackingStarts, 2);
    expect(service.keptAlive, isTrue);
    expect(service.overlapped, isFalse);

    final q = RouteQuery.fromParams(
      Uri.parse(routesLocation()).queryParameters,
    )!;
    final it = c.read(routeOptionsProvider(q.base)).requireValue.first;
    final plan = TripPlan(it);
    // First ride step that is not the last stop of its leg.
    final ride = plan.steps.indexWhere(
      (s) => s.kind == TripStepKind.ride && s.remainingInLeg >= 2,
    );
    expect(ride, isNot(-1), reason: 'fixture needs a multi-stop ride');
    // The GPS moves the trip, so there is nothing to tap until it is quiet.
    expect(find.byType(FilledButton), findsNothing);
    now = now.add(const Duration(minutes: 1));
    await tester.pump(const Duration(seconds: 15));
    for (var i = 0; i < ride; i++) {
      await tester.tap(find.byType(FilledButton).last);
      await _frames(tester, 3);
    }
    expect(tripStep(tester), startsWith('Paso ${ride + 1} de '));

    // A fix on the route 80 m past the next stop, never within 60 m of it:
    // the bus went by between two fixes, and the stop still counts.
    final step = plan.steps[ride];
    final path = it.legs[step.legIndex].path;
    final cum = GeoUtils.cumulativeDistances(path);
    final stopAlong = GeoUtils.snapToPolyline(
      step.target.position,
      path,
    )!.along;
    final ahead = (stopAlong + 80).clamp(0, cum.last).toDouble();
    final p = GeoUtils.polylinePrefix(
      path,
      ahead / cum.last,
      cumulative: cum,
    ).last;
    expect(GeoUtils.haversine(p, step.target.position), greaterThan(60));
    fixes.add(LocationFix(p, accuracy: 5, time: DateTime(2026)));
    await _frames(tester, 3);
    expect(tripStep(tester), startsWith('Paso ${ride + 2} de '));
    expect(find.byType(FilledButton), findsNothing);
    await tearDownApp(tester);
  });

  testWidgets('far from the trip, it goes on with another one from there', (
    tester,
  ) async {
    final fixes = StreamController<LocationFix>();
    addTearDown(fixes.close);
    var now = DateTime.now();
    final c = await pumpApp(
      tester,
      clock: () => now,
      locationService: FakeLocationService(
        current_: LocationStatus.granted,
        position: _epn,
        fixes: fixes.stream,
      ),
    );
    final q = RouteQuery.fromParams(
      Uri.parse(routesLocation()).queryParameters,
    )!;
    await pushTo(tester, c, routesLocation('/0/trip'));
    // 600 m short of the destination: a walk, and no bus of the first plan.
    final to = q.destination.position;
    final here = LatLng(to.latitude - 0.0054, to.longitude);
    for (var s = 0; s < 8; s++) {
      now = now.add(const Duration(seconds: 1));
      fixes.add(LocationFix(here, accuracy: 5, time: now));
      await _frames(tester, 2);
    }
    expect(find.text('Nueva ruta desde donde estás'), findsOneWidget);
    expect(tripStep(tester), 'Paso 1 de 1');
    await tearDownApp(tester);
  });

  testWidgets('location turned on halfway: the trip follows from there', (
    tester,
  ) async {
    final fixes = StreamController<LocationFix>.broadcast();
    addTearDown(fixes.close);
    final service = FakeLocationService(
      current_: LocationStatus.serviceDisabled,
      position: _epn,
      fixes: fixes.stream,
    );
    final c = await pumpApp(tester, locationService: service);
    await pushTo(tester, c, routesLocation('/0/trip'));
    const byHand = 'Sin GPS: avanza con el botón.';
    expect(find.text(byHand), findsOneWidget);
    expect(service.trackingStarts, 0);

    service.current_ = LocationStatus.granted;
    for (final s in [AppLifecycleState.inactive, AppLifecycleState.resumed]) {
      tester.binding.handleAppLifecycleStateChanged(s);
    }
    await _frames(tester, 5);
    expect(find.text(byHand), findsNothing);
    expect(service.keptAlive, isTrue, reason: 'also with the screen off');
    expect(service.overlapped, isFalse);
    await tearDownApp(tester);
  });

  testWidgets('reaching the stop starts the wait, not the ride', (
    tester,
  ) async {
    final fixes = StreamController<LocationFix>();
    addTearDown(fixes.close);
    var now = DateTime.now();
    final c = await pumpApp(
      tester,
      clock: () => now,
      locationService: FakeLocationService(
        current_: LocationStatus.granted,
        position: _epn,
        fixes: fixes.stream,
      ),
    );
    await pushTo(tester, c, routesLocation('/0/trip'));
    final q = RouteQuery.fromParams(
      Uri.parse(routesLocation()).queryParameters,
    )!;
    final it = c.read(routeOptionsProvider(q.base)).requireValue.first;
    final ride = it.legs.firstWhere((l) => l.line != null);
    for (var s = 0; s < 5; s++) {
      now = now.add(const Duration(seconds: 1));
      fixes.add(LocationFix(ride.from.position, accuracy: 5, time: now));
      await _frames(tester, 2);
    }
    expect(find.textContaining('Toma '), findsOneWidget);
    // The GPS will not see the train leave.
    expect(ride.line!.mode.underground, isTrue);
    expect(find.text('Ya me subí'), findsOneWidget);
    expect(find.textContaining('En el Metro no hay GPS'), findsOneWidget);
    await tearDownApp(tester);
  });

  testWidgets('under the ground the card goes on by the timetable', (
    tester,
  ) async {
    var now = DateTime.now();
    final c = await pumpApp(tester, clock: () => now);
    await pushTo(tester, c, routesLocation('/0/trip'));
    final q = RouteQuery.fromParams(
      Uri.parse(routesLocation()).queryParameters,
    )!;
    final it = c.read(routeOptionsProvider(q.base)).requireValue.first;
    final plan = TripPlan(it);
    final ride = plan.steps.indexWhere((s) => s.kind == TripStepKind.ride);
    final leg = it.legs[plan.steps[ride].legIndex];
    expect(leg.line!.mode.underground, isTrue);
    for (var i = 0; i < ride; i++) {
      await tester.tap(find.byType(FilledButton).last);
      await _frames(tester, 3);
    }
    final first = tripStep(tester);
    // Longer than the whole ride: it stops before the station to get off at.
    for (var s = 0; s < leg.duration.inSeconds + 300; s += 5) {
      now = now.add(const Duration(seconds: 5));
      await tester.pump(const Duration(seconds: 5));
    }
    expect(tripStep(tester), isNot(first));
    expect(find.text('Puede ser la próxima parada'), findsOneWidget);
    expect(find.text('Ya me bajé'), findsOneWidget);
    expect(find.byIcon(Icons.notifications_active), findsNothing);
    expect(find.textContaining('Llegas ~'), findsOneWidget);
    // Below the fold: nothing of a bus in traffic.
    Finder report(String text) => find.text(text, skipOffstage: false);
    expect(report('¿Cómo va el Metro?'), findsOneWidget);
    expect(report('Muy lleno'), findsOneWidget);
    expect(report('Tráfico'), findsNothing);
    expect(
      find.text('En el Metro no hay GPS: te ubicamos por horario.'),
      findsOneWidget,
    );
    await tearDownApp(tester);
  });

  testWidgets('one fix mid-ride catches up from the walk to the right stop', (
    tester,
  ) async {
    // GPS sparse or the rider forgot to tap: still on "walk to the stop",
    // the next fix is already on the bus, past a few stops.
    final fixes = StreamController<LocationFix>();
    addTearDown(fixes.close);
    final c = await pumpApp(
      tester,
      locationService: FakeLocationService(
        current_: LocationStatus.granted,
        position: _epn,
        fixes: fixes.stream,
      ),
    );
    await pushTo(tester, c, routesLocation('/0/trip'));
    expect(tripStep(tester), startsWith('Paso 1 de '));
    final q = RouteQuery.fromParams(
      Uri.parse(routesLocation()).queryParameters,
    )!;
    final it = c.read(routeOptionsProvider(q.base)).requireValue.first;
    final plan = TripPlan(it);
    expect(plan.steps.first.kind, TripStepKind.walk);
    // A ride step whose stop is 200+ m after the previous one: the fix
    // goes halfway between them.
    double along(int i, List<LatLng> path) =>
        GeoUtils.snapToPolyline(plan.steps[i].target.position, path)!.along;
    late int r;
    late LatLng p;
    var found = false;
    for (var i = 2; i < plan.steps.length && !found; i++) {
      final s = plan.steps[i];
      if (s.kind != TripStepKind.ride ||
          plan.steps[i - 1].kind != TripStepKind.ride ||
          plan.steps[i - 1].legIndex != s.legIndex) {
        continue;
      }
      final path = it.legs[s.legIndex].path;
      final a = along(i - 1, path), b = along(i, path);
      if (b - a < 200) continue;
      final cum = GeoUtils.cumulativeDistances(path);
      p = GeoUtils.polylinePrefix(
        path,
        ((a + b) / 2) / cum.last,
        cumulative: cum,
      ).last;
      r = i;
      found = true;
    }
    expect(found, isTrue, reason: 'fixture needs stops 200 m apart');
    fixes.add(LocationFix(p, accuracy: 5, time: DateTime(2026)));
    await _frames(tester, 3);
    expect(tripStep(tester), startsWith('Paso ${r + 1} de '));
    await tearDownApp(tester);
  });

  testWidgets('trip card warns two stops ahead, then says get off now', (
    tester,
  ) async {
    final c = await pumpApp(tester);
    await pushTo(tester, c, routesLocation('/0/trip'));
    final q = RouteQuery.fromParams(
      Uri.parse(routesLocation()).queryParameters,
    )!;
    final it = c.read(routeOptionsProvider(q.base)).requireValue.first;
    final plan = TripPlan(it);
    final two = plan.steps.indexWhere(
      (s) => s.kind == TripStepKind.ride && s.remainingInLeg == 2,
    );
    expect(two, isNot(-1), reason: 'fixture needs a ride of 2+ stops');
    for (var i = 0; i < two; i++) {
      await tester.tap(find.byType(FilledButton).last);
      await _frames(tester, 3);
    }
    expect(find.text('Prepárate para bajar'), findsOneWidget);
    await tester.tap(find.byType(FilledButton).last);
    await _frames(tester, 3);
    expect(find.text('Prepárate para bajar'), findsNothing);
    expect(find.text('En la próxima parada'), findsOneWidget);
    expect(find.byIcon(Icons.notifications_active), findsOneWidget);
    await tearDownApp(tester);
  });

  testWidgets('the GPS goes on in the background from the answer about '
      'notifications until the arrival', (tester) async {
    final alerts = FakeTripAlerts()..dialog = Completer<void>();
    final service = FakeLocationService(
      current_: LocationStatus.granted,
      position: _epn,
    );
    var now = DateTime.now();
    final c = await pumpApp(
      tester,
      locationService: service,
      alerts: alerts,
      clock: () => now,
    );
    await pushTo(tester, c, routesLocation('/0/trip'));
    expect(service.keptAlive, isFalse);
    alerts.dialog!.complete();
    now = now.add(const Duration(minutes: 1));
    await tester.pump(const Duration(seconds: 15));
    await _frames(tester, 3);
    expect(service.keptAlive, isTrue);

    for (var i = 0; i < 40; i++) {
      if (find.text('Terminar viaje').evaluate().isNotEmpty) break;
      expect(service.keptAlive, isTrue);
      await tester.tap(find.byType(FilledButton).last);
      await _frames(tester, 3);
    }
    expect(find.text('Llegaste a tu destino'), findsOneWidget);
    expect(service.keptAlive, isFalse);
    await tester.tap(find.text('Terminar viaje'));
    await _frames(tester, 10);
    expect(currentLocation(c), '/');
    await tearDownApp(tester);
  });

  testWidgets('with the screen off the cues are notifications', (tester) async {
    final fixes = StreamController<LocationFix>();
    addTearDown(fixes.close);
    final alerts = FakeTripAlerts();
    final service = FakeLocationService(
      current_: LocationStatus.granted,
      position: _epn,
      fixes: fixes.stream,
    );
    var now = DateTime.now();
    final c = await pumpApp(
      tester,
      locationService: service,
      alerts: alerts,
      clock: () => now,
    );
    await pushTo(tester, c, routesLocation('/0/trip'));
    expect(alerts.prepared, isTrue);
    final q = RouteQuery.fromParams(
      Uri.parse(routesLocation()).queryParameters,
    )!;
    final it = c.read(routeOptionsProvider(q.base)).requireValue.first;
    final ride = it.legs.firstWhere((l) => l.line != null);
    final stops = [ride.from, ...ride.intermediate, ride.to];
    // A bus stands at each stop: the filter needs more than one reading. The
    // clock goes with them, or the bus would jump from stop to stop and its
    // place would depend on how fast this runs.
    Future<void> at(LatLng p) async {
      for (var i = 0; i < 4; i++) {
        now = now.add(const Duration(minutes: 1));
        fixes.add(LocationFix(p, accuracy: 5, time: now));
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    await at(stops.first.position);
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    for (final s in stops.skip(1).take(stops.length - 2)) {
      await at(s.position);
    }
    expect(alerts.shown.last, (TripCue.getOff, vibrate: true));
    // Aloud only for who asked for it.
    expect(alerts.said, isEmpty);
    // Looking at the phone again, the screen says it.
    for (final state in [
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    await _frames(tester, 3);
    expect(alerts.shown, isEmpty);
    expect(find.text('En la próxima parada'), findsOneWidget);
    // Out of the trip, the home map does not need the GPS in the background.
    c.read(routerProvider).pop();
    await settle(tester);
    expect(service.keptAlive, isFalse);
    await tearDownApp(tester);
  });

  test('a live position goes stale after 30 s without fixes', () {
    final at = DateTime(2026, 11, 19, 8);
    final s = LocationState(
      status: LocationStatus.granted,
      position: _epn,
      fixAt: at,
    );
    expect(s.staleAt(at.add(const Duration(seconds: 29))), isFalse);
    expect(s.staleAt(at.add(const Duration(seconds: 31))), isTrue);
    // A cached / one-shot position has no live clock to go stale on.
    expect(const LocationState(position: _epn).staleAt(at), isFalse);
  });
}
