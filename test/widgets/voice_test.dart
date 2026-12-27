import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:muevete_uio/core/platform/native_channel.dart';
import 'package:muevete_uio/core/platform/say_aloud.dart';
import 'package:muevete_uio/data/models/models.dart';
import 'package:muevete_uio/features/profile/application/settings_controller.dart';
import 'package:muevete_uio/features/routing/application/places.dart';
import 'package:muevete_uio/features/routing/application/route_query.dart';
import 'package:muevete_uio/features/tracking/application/trip_alerts.dart';
import 'package:muevete_uio/features/tracking/application/trip_follower.dart';

import '../fixtures/fixtures.dart';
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

  testWidgets('turning it on is hearing it', (tester) async {
    final said = phone(tester);
    final c = await pumpApp(tester);
    await goTo(tester, c, '/profile');
    await tester.ensureVisible(find.text('Avisos por voz'));
    await tester.tap(find.text('Avisos por voz'));
    await settle(tester, 5);
    expect(said, ['Así te aviso cuándo bajarte.']);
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
    expect(said, ['Bájate aquí. Avenida Amazonas y Santa Lucía.']);
  });

  (String, String) words(TripCue cue, {bool estimated = false}) =>
      cueWords((cue: cue, stop: _stop, estimated: estimated));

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
}
