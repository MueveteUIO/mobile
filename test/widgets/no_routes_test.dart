import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:muevete_uio/data/models/models.dart';
import 'package:muevete_uio/data/repositories/transit_repository.dart';
import 'package:muevete_uio/features/routing/application/places.dart';
import 'package:muevete_uio/features/routing/application/route_query.dart';
import 'package:muevete_uio/features/routing/presentation/widgets/route_card.dart';

import '../fixtures/fixtures.dart';
import 'harness.dart';

String _trip({DateTime? at, LatLng to = ccElRecreo, String avoid = ''}) =>
    RouteQuery(
      origin: Place.point(epn, name: 'EPN'),
      destination: Place.point(to, name: 'Allá'),
      departAt: at,
      avoid: avoid,
    ).location();

void main() {
  testWidgets('too late: until when it was, and the first one after', (
    tester,
  ) async {
    final c = await pumpApp(tester, clock: () => monday(23, 58));
    await pushTo(tester, c, _trip());
    expect(find.text('A esta hora ya no hay buses hasta allá'), findsOneWidget);
    expect(
      find.textContaining(
        RegExp(
          r'^Había que salir antes de las 2[23]:\d\d\. '
          r'Vuelve a haber buses mañana a las 0[4-6]:\d\d, más o menos\.$',
        ),
      ),
      findsOneWidget,
    );
    expectNoLayoutErrors(tester);
    await tester.tap(find.textContaining('Salir mañana a las 0'));
    await settle(tester);
    expect(find.byType(RouteCard), findsWidgets);
    await tearDownApp(tester);
  });

  testWidgets('planned for the night while the last one is still to come', (
    tester,
  ) async {
    final c = await pumpApp(tester);
    await pushTo(tester, c, _trip(at: monday(23, 50)));
    expect(find.text('A esa hora ya no hay buses hasta allá'), findsOneWidget);
    expect(find.textContaining('Hay que salir antes de las 2'), findsOneWidget);
    await tester.tap(find.textContaining('Salir a las 2'));
    await settle(tester);
    expect(find.byType(RouteCard), findsWidgets);
    await tearDownApp(tester);
  });

  testWidgets('too early: from when', (tester) async {
    final c = await pumpApp(tester, clock: () => monday(4, 10));
    await pushTo(tester, c, _trip());
    expect(
      find.text('A esta hora todavía no hay buses hasta allá'),
      findsOneWidget,
    );
    expect(
      find.textContaining('Empieza a haber buses a las 0'),
      findsOneWidget,
    );
    await tearDownApp(tester);
  });

  testWidgets('too far from any stop: the nearest one, and the way to it', (
    tester,
  ) async {
    final c = await pumpApp(tester);
    await pushTo(tester, c, _trip(to: const LatLng(-0.33, -78.60)));
    expect(find.text('No conocemos buses hasta allá'), findsOneWidget);
    expect(find.textContaining('en línea recta'), findsOneWidget);
    await tester.tap(find.text('Ver rutas hasta esa parada'));
    await settle(tester);
    expect(find.byType(RouteCard), findsWidgets);
    await tearDownApp(tester);
  });

  testWidgets('another city is not a stop far away', (tester) async {
    final c = await pumpApp(tester);
    await pushTo(tester, c, _trip(to: const LatLng(-2.19, -79.88)));
    expect(find.text('Ese lugar queda lejos de Quito'), findsOneWidget);
    expect(find.text('Cambiar la búsqueda'), findsOneWidget);
    await tearDownApp(tester);
  });

  testWidgets('from a place to itself there is nothing to ride', (
    tester,
  ) async {
    final c = await pumpApp(tester);
    await pushTo(tester, c, _trip(to: epn));
    expect(find.text('Ya estás ahí'), findsOneWidget);
    expect(find.byType(RouteCard), findsNothing);
    await tearDownApp(tester);
  });

  testWidgets('without the only line, that is said', (tester) async {
    final c = await pumpApp(tester);
    await pushTo(
      tester,
      c,
      _trip(avoid: [for (final l in miniNetwork().lines) l.id].join(',')),
    );
    expect(
      find.text('Sin esa línea no conocemos otra forma de ir.'),
      findsOneWidget,
    );
    expect(find.byType(OutlinedButton), findsOneWidget);
    await tearDownApp(tester);
  });

  testWidgets('a link to nowhere says so, and leads back to the map', (
    tester,
  ) async {
    final c = await pumpApp(tester);
    await pushTo(tester, c, '/paradas/la-que-no-existe');
    expect(find.text('Esta pantalla no existe'), findsOneWidget);
    expect(find.textContaining('Page'), findsNothing);
    expectNoLayoutErrors(tester);
    await tester.tap(find.text('Ir al mapa'));
    await settle(tester);
    expect(find.text('Esta pantalla no existe'), findsNothing);
    expect(find.text('¿A dónde vas?'), findsWidgets);
    await tearDownApp(tester);
  });

  testWidgets('the last bus is a long walk away: nobody is sent, but may go', (
    tester,
  ) async {
    Map<String, Object?> stop(String id, double lat, double lng) => {
      'id': id,
      'name': id,
      'lat': lat,
      'lng': lng,
      'modes': ['bus_urbano'],
    };
    Map<String, Object?> line(String id, String from, String until) => {
      'id': id,
      'code': id,
      'name': id,
      'mode': 'bus_urbano',
      'stopIds': [from, 'Fin'],
      'avgSpeedKmh': 20,
      'headwayMin': {'peak': 10, 'offPeak': 10},
      'schedule': {
        'weekday': {'start': '05:00', 'end': until},
      },
    };
    final network = TransitNetwork.parse(
      jsonEncode({
        'fares': [
          {'mode': 'bus_urbano', 'full': 0.40, 'reduced': 0.20},
        ],
        'stops': [
          stop('Puerta', -0.2000, -78.5000),
          stop('Avenida', -0.2000, -78.4885),
          stop('Fin', -0.2500, -78.5000),
        ],
        'lines': [line('1', 'Puerta', '19:00'), line('2', 'Avenida', '23:00')],
      }),
    );
    final c = await pumpApp(
      tester,
      clock: () => monday(21),
      repository: StaticTransitRepository(network),
    );
    await pushTo(
      tester,
      c,
      RouteQuery(
        origin: Place.point(const LatLng(-0.2, -78.5), name: 'Casa'),
        destination: Place.point(const LatLng(-0.25, -78.5), name: 'Allá'),
      ).location(),
    );
    expect(find.byType(RouteCard), findsNothing);
    final walk = find.textContaining(RegExp(r'^Caminar \d+ min a un bus$'));
    expect(walk, findsOneWidget);
    expectNoLayoutErrors(tester);
    await tester.tap(walk);
    await settle(tester);
    expect(find.byType(RouteCard), findsWidgets);
    await tearDownApp(tester);
  });
}
