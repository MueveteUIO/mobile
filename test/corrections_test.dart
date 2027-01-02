import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:muevete_uio/data/api/muevete_api.dart';
import 'package:muevete_uio/data/providers.dart';
import 'package:muevete_uio/features/map/presentation/widgets/stop_sheet.dart';
import 'package:muevete_uio/features/reports/application/corrections.dart';
import 'package:muevete_uio/features/routing/application/trip_progress.dart';
import 'package:muevete_uio/features/routing/domain/routing.dart';
import 'package:muevete_uio/features/tracking/application/live_trip.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fixtures/fixtures.dart';
import 'widgets/harness.dart';

/// What riders correct: kept, sent once, and true for them at once.
void main() {
  const bus = 'bus_recreo_floresta';

  Future<ProviderContainer> start(MueveteApi? api) async {
    final c = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(
          await SharedPreferences.getInstance(),
        ),
        mueveteApiProvider.overrideWithValue(api),
      ],
    );
    addTearDown(c.dispose);
    return c;
  }

  test('waits for a server, goes once, and the last word counts', () async {
    SharedPreferences.setMockInitialValues({});
    final alone = (await start(null)).read(correctionsProvider.notifier);
    await alone.add(
      const Correction.stop('bus_el_trebol', stops: true, lineId: bus),
    );
    await alone.add(
      const Correction.stop('bus_el_trebol', stops: false, lineId: bus),
    );
    await alone.add(const Correction.missing('Solanda, La Y'));

    final posted = <Object?>[];
    var signal = false;
    final api = MueveteApi(
      Uri.parse('https://api.example.test'),
      installId: 'phone',
      client: MockClient((r) async {
        if (!signal) throw http.ClientException('no signal');
        expect(r.url.path, '/v1/corrections');
        posted.add(jsonDecode(r.body));
        return http.Response('', 204);
      }),
    );
    final c = await start(api);
    expect(c.read(correctionsProvider), hasLength(2));
    await pumpEventQueue();
    expect(posted, isEmpty);

    signal = true;
    final online = c.read(correctionsProvider.notifier);
    await online.add(const Correction.stop('bus_epn', stops: true));
    await online.add(const Correction.stop('bus_epn', stops: true));
    expect(posted, [
      {'kind': 'no_para', 'stop_id': 'bus_el_trebol', 'line_id': bus},
      {'kind': 'falta_ruta', 'sign': 'Solanda, La Y'},
      {'kind': 'para', 'stop_id': 'bus_epn'},
    ]);
    expect(online.stopsAt('bus_el_trebol', bus), isFalse);
    expect(online.stopsAt('bus_el_trebol', 'otra'), isNull);
    expect(online.stopsAt('bus_epn', bus), isTrue);

    // Nothing is sent again the next time the app opens.
    final sent = posted.length;
    final again = await start(api);
    expect(again.read(correctionsProvider).every((c) => c.sent), isTrue);
    await pumpEventQueue();
    expect(posted, hasLength(sent));
  });

  test('a line no longer stops where the rider says it does not', () {
    List<String> stopsOf(Set<(String?, String)> refused) {
      final g = NetworkGraph.build(miniNetwork(), refused: refused);
      final p = g.patterns.firstWhere((p) => p.line.id == bus);
      return [for (final s in p.stops) g.stops[s].id];
    }

    final all = stopsOf(const {});
    expect(all, contains('bus_el_trebol'));
    final less = [...all]..remove('bus_el_trebol');
    expect(stopsOf({(bus, 'bus_el_trebol')}), less);
    expect(stopsOf({(null, 'bus_el_trebol')}), less);
    expect(stopsOf({('otra', 'bus_el_trebol')}), all);
  });

  testWidgets('a corner asks, and the answer can be changed', (tester) async {
    final c = await pumpApp(tester);
    final stop = miniNetwork().stopById['bus_el_trebol']!;
    final corner = Stop(
      id: stop.id,
      name: stop.name,
      position: stop.position,
      modes: stop.modes,
      approx: true,
    );
    showStopSheet(tester.element(find.byType(Scaffold).first), corner).ignore();
    await settle(tester);
    await tester.tap(find.text('No para'));
    await settle(tester);
    expect(find.textContaining('Dijiste que aquí no para'), findsOneWidget);
    expect(refusedStops(c.read(correctionsProvider)), {(bus, stop.id)});
    expect(find.textContaining('hazle señas'), findsNothing);
    // One tap by mistake is undone with another, without saying the opposite.
    await tester.tap(find.text('Deshacer'));
    await settle(tester);
    expect(c.read(correctionsProvider), isEmpty);
    expect(find.textContaining('hazle señas'), findsOneWidget);
    await tester.tap(find.text('Sí para'));
    await settle(tester);
    expect(refusedStops(c.read(correctionsProvider)), isEmpty);
    expect(find.text('Dijiste que aquí sí para.'), findsOneWidget);
    expectNoLayoutErrors(tester);
    await tearDownApp(tester);
  });

  testWidgets('waiting at a corner, the trip asks too', (tester) async {
    final json = jsonDecode(miniNetworkJson()) as Map<String, Object?>;
    json['lines'] = [
      for (final l in json['lines']! as List)
        if ((l as Map)['id'] == bus) l,
    ];
    for (final s in json['stops']! as List) {
      (s as Map)['approx'] = true;
    }
    final c = await pumpApp(
      tester,
      repository: StaticTransitRepository(
        TransitNetwork.parse(jsonEncode(json)),
      ),
    );
    final trip = await startTrip(tester, c);
    while (trip.follower.current?.kind != TripStepKind.board) {
      trip.advance();
      await settle(tester);
    }
    final corner = trip.follower.current!.target.id;
    await tester.tap(find.text('No para'));
    await settle(tester);
    expect(refusedStops(c.read(correctionsProvider)), {(bus, corner)});
    expect(c.read(liveTripProvider), same(trip), reason: 'the plan stays');
    expectNoLayoutErrors(tester);
    await tearDownApp(tester);
  });

  testWidgets('who does not find a line can say that it is missing', (
    tester,
  ) async {
    final c = await pumpApp(tester, location: '/lines');
    await tester.enterText(find.byType(TextField).first, 'Solanda La Y');
    await settle(tester);
    await tester.tap(find.text('Avisar que falta'));
    await settle(tester);
    expect(find.text('¿Qué ruta falta?'), findsOneWidget);
    await tester.tap(find.text('Avisar'));
    await settle(tester);
    expect(c.read(correctionsProvider).single.sign, 'Solanda La Y');
    // There is nowhere to send it in this build, and it says so.
    expect(find.textContaining('Todavía no podemos recibirla'), findsOneWidget);
    expectNoLayoutErrors(tester);
    await tearDownApp(tester);
  });
}
