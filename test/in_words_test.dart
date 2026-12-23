import 'package:flutter_test/flutter_test.dart';
import 'package:muevete_uio/features/routing/application/in_words.dart';
import 'package:muevete_uio/features/routing/application/places.dart';
import 'package:muevete_uio/features/routing/domain/network_graph.dart';
import 'package:muevete_uio/features/routing/domain/route_planner.dart';

import 'fixtures/fixtures.dart';

void main() {
  final planner = RaptorRoutePlanner(NetworkGraph.build(miniNetwork()));
  final it = planner
      .planSync(origin: ccElRecreo, destination: epn, departAt: monday(10))
      .firstWhere((it) => it.rideCount == 1);
  final recreo = Place.point(ccElRecreo, name: 'El Recreo');
  final poli = Place.point(epn, name: 'EPN');

  test('a route tells each step, the hours and the fare', () {
    final lines = routeInWords(
      it,
      from: recreo,
      to: poli,
      now: monday(9),
    ).split('\n');
    expect(lines.first, 'Cómo llegar desde El Recreo a EPN');
    expect(lines[1], startsWith('Sales a las 10:00 y llegas a eso de las 10:'));
    expect(lines[1], endsWith(r'Cuesta $0.45.'));
    expect(lines[3], startsWith('1. Camina '));
    expect(
      lines[4],
      '2. Toma Metro L1 hacia Universidad Central y bájate en El Ejido',
    );
    expect(lines[5], startsWith('3. Camina '));
    expect(lines[5], endsWith(' hasta EPN'));
  });

  test('on another day it says which', () {
    String words(DateTime now) =>
        routeInWords(it, from: recreo, to: poli, now: now);
    expect(
      words(monday(9).subtract(const Duration(days: 1))),
      contains('Sales mañana a las 10:00'),
    );
    expect(
      words(monday(9).subtract(const Duration(days: 3))),
      contains('Sales el lunes a las 10:00'),
    );
  });

  test('"Tu ubicación" and a nameless point mean nothing to someone else', () {
    final route = routeInWords(
      it,
      from: Place.current(ccElRecreo),
      to: Place.point(epn),
      now: monday(9),
      reduced: true,
    );
    expect(route, startsWith('Cómo llegar\n'));
    expect(route, contains('hasta el destino'));
    expect(route, contains('con tarifa reducida'));
    expect(route.toLowerCase(), isNot(contains('tu ubicación')));
    expect(route, isNot(contains('Punto en el mapa')));
    expect(
      arrivalInWords(it, to: Place.point(epn), at: monday(10, 30)),
      startsWith('Voy en camino y llego a eso de las 10:30.'),
    );
    expect(arrivalInWords(it, to: Place.point(epn), at: null), 'Ya llegué.');
  });

  test('an arrival says when and where to wait, until the last ride', () {
    expect(
      arrivalInWords(it, to: poli, at: monday(10, 30)),
      'Voy a EPN y llego a eso de las 10:30. Me bajo en El Ejido (Metro L1).',
    );
    // On foot at the end there is no stop left to wait at.
    expect(
      arrivalInWords(it, to: poli, at: monday(10, 30), leg: it.legs.length - 1),
      'Voy a EPN y llego a eso de las 10:30.',
    );
    expect(arrivalInWords(it, to: poli, at: null), 'Ya llegué a EPN.');
  });
}
