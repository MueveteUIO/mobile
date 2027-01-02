import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:muevete_uio/core/platform/native_channel.dart';
import 'package:muevete_uio/core/platform/say_aloud.dart';
import 'package:muevete_uio/data/models/models.dart';
import 'package:muevete_uio/features/map/application/location_controller.dart';
import 'package:muevete_uio/features/profile/application/settings_controller.dart';
import 'package:muevete_uio/features/routing/application/places.dart';
import 'package:muevete_uio/features/routing/application/route_query.dart';
import 'package:muevete_uio/features/routing/domain/routing.dart';
import 'package:muevete_uio/features/tracking/application/live_trip.dart';
import 'package:muevete_uio/features/tracking/application/trip_alerts.dart';
import 'package:muevete_uio/features/tracking/application/trip_follower.dart';

import '../fixtures/fixtures.dart';
import '../fixtures/straight_trip.dart';
import 'harness.dart';

const _stop = Stop(
  id: 's',
  name: 'Av. 6 de Diciembre',
  position: LatLng(-.2, -78.5),
);

void main() {
  /// What the phone was asked to say. [speaks]: it has a voice in Spanish.
  List<String> phone(WidgetTester tester, {bool speaks = true}) {
    final said = <String>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(nativeChannel, (call) async {
      if (call.method != 'say') return null;
      said.add((call.arguments as Map)['text'] as String);
      return speaks;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(nativeChannel, null));
    return said;
  }

  Future<List<TripCue>> ride(WidgetTester tester, {required bool voice}) async {
    final alerts = FakeTripAlerts();
    final c = await pumpApp(
      tester,
      alerts: alerts,
      prefs: {'settings.voice': voice},
    );
    await startTrip(
      tester,
      c,
      RouteQuery(
        origin: Place.point(ccElRecreo, name: 'El Recreo'),
        destination: Place.point(epn, name: 'EPN'),
        departAt: monday(10),
      ),
    );
    for (var i = 0; i < 20; i++) {
      if (find.text('Terminar viaje').evaluate().isNotEmpty) break;
      await tester.tap(find.byType(FilledButton).last);
      await settle(tester, 5);
    }
    expect(find.text('Llegaste a tu destino'), findsOneWidget);
    await tearDownApp(tester);
    return alerts.said;
  }

  testWidgets('a trip speaks when asked to, first two stops ahead', (
    tester,
  ) async {
    final said = await ride(tester, voice: true);
    expect(said.take(2), [TripCue.prepare, TripCue.getOff]);
  });

  testWidgets('and is quiet otherwise', (tester) async {
    expect(await ride(tester, voice: false), isEmpty);
  });

  testWidgets('a screen reader is not talked over', (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(accessibleNavigation: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    expect(await ride(tester, voice: true), isEmpty);
  });

  /// 200 m north, 200 m east to the stop, and the bus from there. What is
  /// heard walking all of it, a step back at the corner included.
  Future<List<String>> walk(WidgetTester tester, {required bool voice}) async {
    final route = straightTrip(line: miniNetwork().lines.first);
    final ride = route.legs.first, stop = ride.from.position;
    final corner = LatLng(stop.latitude, metres(-200, 0).longitude);
    final start = LatLng(metres(0, -200).latitude, corner.longitude);
    final leg = Leg(
      type: LegType.walk,
      from: namedStop('origin', start),
      to: ride.from,
      path: [start, corner, stop],
      duration: const Duration(minutes: 5),
      startTime: tripStart,
      distanceMeters: 400,
      steps: const [
        WalkStep(
          turn: WalkTurn.start,
          way: WalkWay.street,
          street: 'Venezuela',
          along: 0,
          meters: 200,
          heading: 0,
        ),
        WalkStep(
          turn: WalkTurn.right,
          way: WalkWay.street,
          street: 'Carchi',
          landmark: 'la iglesia San Blas',
          along: 200,
          meters: 200,
          heading: 90,
        ),
      ],
    );
    var now = tripStart;
    final alerts = FakeTripAlerts();
    final fixes = StreamController<LocationFix>();
    final c = await pumpApp(
      tester,
      alerts: alerts,
      clock: () => now,
      prefs: {'settings.voice': voice},
      locationService: FakeLocationService(
        current_: LocationStatus.granted,
        position: start,
        fixes: fixes.stream,
      ),
    );
    c
        .read(liveTripProvider.notifier)
        .start(
          RouteQuery(
            origin: Place.point(start, name: 'Casa'),
            destination: Place.point(route.legs.last.to.position, name: 'Cine'),
            departAt: now,
          ),
          Itinerary(
            legs: [leg, ...route.legs],
            duration: leg.duration + route.duration,
            cost: route.cost,
            transfers: 0,
            walkMeters: 600,
            departAt: tripStart,
          ),
        );
    await settle(tester);
    for (final m in [for (var m = 0; m <= 200; m += 10) m, 180, 190]) {
      now = now.add(const Duration(seconds: 8));
      fixes.add(
        LocationFix(
          LatLng(metres(0, m - 200).latitude, corner.longitude),
          accuracy: 5,
          time: now,
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
    for (var m = 10; m <= 200; m += 10) {
      now = now.add(const Duration(seconds: 8));
      fixes.add(
        LocationFix(
          LatLng(stop.latitude, metres(m - 200, 0).longitude),
          accuracy: 5,
          time: now,
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
    await settle(tester);
    await tearDownApp(tester);
    unawaited(fixes.close());
    return alerts.told;
  }

  testWidgets('on foot it tells each corner once, and the bus to take', (
    tester,
  ) async {
    final told = await walk(tester, voice: true);
    expect(told, [
      'Ve por Venezuela hacia el norte',
      'En 30 m, gira a la derecha en Carchi, junto a la iglesia San Blas',
      startsWith('Toma '),
    ]);
  });

  testWidgets('corners are quiet too', (tester) async {
    expect(await walk(tester, voice: false), isEmpty);
  });

  testWidgets('turning it on is hearing it', (tester) async {
    final said = phone(tester);
    final c = await pumpApp(tester);
    await goTo(tester, c, '/profile');
    await tester.ensureVisible(find.text('Avisos por voz'));
    await tester.tap(find.text('Avisos por voz'));
    await settle(tester, 5);
    expect(said, ['Así te aviso dónde girar y cuándo bajarte.']);
    expect(c.read(settingsProvider).voice, isTrue);
    expect(find.byType(SnackBar), findsNothing);

    await tester.tap(find.text('Avisos por voz'));
    await settle(tester, 5);
    expect(said, hasLength(1));
    expect(c.read(settingsProvider).voice, isFalse);
    await tearDownApp(tester);
  });

  testWidgets('a phone without Spanish says so and leaves it off', (
    tester,
  ) async {
    phone(tester, speaks: false);
    final c = await pumpApp(tester);
    await goTo(tester, c, '/profile');
    await tester.ensureVisible(find.text('Avisos por voz'));
    await tester.tap(find.text('Avisos por voz'));
    await settle(tester, 5);
    expect(find.textContaining('no tiene una voz en español'), findsOneWidget);
    expect(c.read(settingsProvider).voice, isFalse);
    await tearDownApp(tester);
  });

  testWidgets('a name is said whole, not as the sign has it', (tester) async {
    final said = phone(tester);
    await tester.runAsync(() async {
      expect(await sayAloud('Bájate aquí. Av. Amazonas y Sta. Lucía.'), isTrue);
    });
    await tester.runAsync(() => sayAloud('En 40 m, gira en 3 min.'));
    expect(said, [
      'Bájate aquí. Avenida Amazonas y Santa Lucía.',
      'En 40 metros, gira en 3 min.',
    ]);
  });

  (String, String) words(
    TripCue cue, {
    bool estimated = false,
    Duration? left,
  }) => cueWords((cue: cue, stop: _stop, estimated: estimated, left: left));

  test('when something goes wrong, first what to do', () {
    expect(words(TripCue.here), ('Bájate aquí', 'Av. 6 de Diciembre'));
    expect(words(TripCue.missed), (
      'Bájate en la próxima parada',
      'Te pasaste de Av. 6 de Diciembre',
    ));
    for (final cue in [TripCue.backwards, TripCue.otherBus]) {
      final (title, body) = words(cue);
      // The way of the bus is a guess: some go round a block first.
      expect(title, startsWith('Parece que'));
      expect(body, 'Bájate en Av. 6 de Diciembre');
    }
  });

  test('by the timetable nobody is told to get off', () {
    expect(words(TripCue.prepare), (
      'Prepárate para bajar',
      'Av. 6 de Diciembre, en 2 paradas',
    ));
    expect(words(TripCue.getOff).$1, 'Bájate en la próxima parada');
    expect(
      words(TripCue.prepare, estimated: true).$2,
      'Av. 6 de Diciembre, en unas 2 paradas',
    );
    expect(
      words(TripCue.getOff, estimated: true).$1,
      'La próxima puede ser la tuya',
    );
  });

  test('where the stops cannot be counted, how long is left', () {
    expect(words(TripCue.prepare, left: const Duration(seconds: 290)), (
      'Prepárate para bajar',
      'Av. 6 de Diciembre, en unos 5 minutos',
    ));
    expect(words(TripCue.getOff, left: const Duration(seconds: 110)), (
      'Bájate en unos 2 minutos',
      'Av. 6 de Diciembre',
    ));
    expect(
      words(TripCue.getOff, left: const Duration(seconds: 40)).$1,
      'Bájate en un minuto',
    );
  });
}
