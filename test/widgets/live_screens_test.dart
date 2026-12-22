import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:movilidad_uio/data/api/muevete_api.dart';
import 'package:movilidad_uio/features/map/application/location_controller.dart';
import 'package:movilidad_uio/features/profile/application/settings_controller.dart';
import 'package:movilidad_uio/features/routing/application/places.dart';
import 'package:movilidad_uio/features/routing/application/route_query.dart';
import 'package:movilidad_uio/features/routing/presentation/results_screen.dart';
import 'package:movilidad_uio/features/routing/presentation/widgets/route_card.dart';

import '../fixtures/fixtures.dart';
import 'harness.dart';

/// An API where [stopped] lines are not coming and the rest are.
MueveteApi fakeApi(List<Map<String, Object?>> posted, {Set<String>? stopped}) =>
    MueveteApi(
      Uri.parse('https://api.example.test'),
      installId: 'phone',
      client: MockClient((r) async {
        if (r.method == 'POST') {
          posted.add({
            'path': r.url.path,
            ...jsonDecode(r.body) as Map<String, Object?>,
          });
          return http.Response('{"id":"1"}', 201);
        }
        return http.Response(
          jsonEncode(switch (r.url.path) {
            '/v1/lines/status' => [
              for (final id in r.url.queryParametersAll['id']!)
                {
                  'line_id': id,
                  'status': (stopped ?? const {}).contains(id)
                      ? 'posible_corte'
                      : 'pasando',
                  'witnesses': 3,
                },
            ],
            '/v1/alerts' => [
              {
                'id': 'a',
                'title': 'Nueva tarifa',
                'body': 'Desde enero.',
                'starts_at': null,
                'line_ids': <String>[],
                'modes': ['metro'],
                'source_url': 'https://example.com/',
              },
            ],
            _ => <Object>[],
          }),
          200,
        );
      }),
    );

void main() {
  final trip = RouteQuery(
    origin: Place.point(ccElRecreo, name: 'CC El Recreo'),
    destination: Place.point(epn, name: 'EPN'),
    departAt: monday(10),
  );

  testWidgets('who is at the stop can say that the bus is not coming', (
    tester,
  ) async {
    final posted = <Map<String, Object?>>[];
    final stop = miniNetwork().stopsOf(miniNetwork().lineById['metro_l1']!);
    final c = await pumpApp(
      tester,
      api: fakeApi(posted, stopped: {'metro_l1'}),
      clock: () => monday(10),
      locationService: FakeLocationService(
        current_: LocationStatus.granted,
        position: stop.first.position,
      ),
    );
    await goTo(tester, c, '/lines/metro_l1');
    expect(find.text('Parece que no está pasando'), findsOneWidget);
    expect(find.text('3 personas lo esperan y no llega'), findsOneWidget);
    expect(find.text('Nueva tarifa'), findsOneWidget);
    await tester.tap(find.text('No pasa'));
    await settle(tester, 6);
    await tester.tap(find.text('20 min'));
    await settle(tester, 70);
    expect(posted.single, containsPair('kind', 'no_pasa'));
    expect(posted.single, containsPair('line_id', 'metro_l1'));
    expect(posted.single, containsPair('waited_min', 20));
    expectNoLayoutErrors(tester);
    await tearDownApp(tester);
  });

  testWidgets('far from its stops there is nothing to report', (tester) async {
    final c = await pumpApp(tester, api: fakeApi([]), clock: () => monday(10));
    await goTo(tester, c, '/lines/metro_l1');
    expect(find.text('Está pasando'), findsOneWidget);
    expect(find.text('No pasa'), findsNothing);
    await tearDownApp(tester);
  });

  testWidgets('a route with a stopped line goes last and says why', (
    tester,
  ) async {
    final c = await pumpApp(tester, api: fakeApi([], stopped: {'metro_l1'}));
    await pushTo(tester, c, trip.location());
    final cards = tester.widgetList<RouteCard>(find.byType(RouteCard)).toList();
    bool usesMetro(RouteCard r) =>
        r.itinerary.lines.any((l) => l.id == 'metro_l1');
    expect(cards.where(usesMetro), isNotEmpty);
    expect(cards.where((r) => !usesMetro(r)), isNotEmpty);
    expect(cards.where(usesMetro).every((r) => r.warning != null), isTrue);
    expect(
      cards.indexWhere(usesMetro),
      greaterThan(cards.lastIndexWhere((r) => !usesMetro(r))),
    );
    await tearDownApp(tester);
  });

  testWidgets('after too long at the stop it offers another way', (
    tester,
  ) async {
    var now = monday(10);
    final posted = <Map<String, Object?>>[];
    final c = await pumpApp(tester, api: fakeApi(posted), clock: () => now);
    await pushTo(tester, c, trip.location('/0/trip'));
    await tester.tap(find.byType(FilledButton).last); // reached the stop
    await settle(tester, 5);
    expect(find.text('Ir por otra ruta'), findsNothing);
    now = now.add(const Duration(minutes: 40));
    await tester.pump(const Duration(seconds: 31));
    await settle(tester, 5);
    expect(find.textContaining('Llevas 40 min'), findsOneWidget);
    await tester.tap(find.text('Avisar que no pasa'));
    await settle(tester, 70);
    expect(posted.single, containsPair('waited_min', 40));
    await tester.tap(find.text('Ir por otra ruta'));
    await settle(tester);
    final results = tester.widget<ResultsScreen>(find.byType(ResultsScreen));
    expect(results.query!.avoid, posted.single['line_id']);
    expect(
      tester
          .widgetList<RouteCard>(find.byType(RouteCard))
          .expand((r) => r.itinerary.lines.map((l) => l.id)),
      isNot(contains(posted.single['line_id'])),
    );
    await tearDownApp(tester);
  });

  testWidgets('helping with rides is off until the rider asks for it', (
    tester,
  ) async {
    final c = await pumpApp(tester, api: fakeApi([]));
    expect(c.read(settingsProvider).shareRides, isFalse);
    await goTo(tester, c, '/profile');
    final option = find.text('Ayudar con mis viajes');
    await tester.scrollUntilVisible(
      option,
      200,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.tap(option);
    await settle(tester, 5);
    expect(c.read(settingsProvider).shareRides, isTrue);
    await tearDownApp(tester);
  });
}
