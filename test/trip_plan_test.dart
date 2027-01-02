import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:muevete_uio/data/models/models.dart';
import 'package:muevete_uio/features/routing/application/trip_progress.dart';
import 'package:muevete_uio/features/routing/domain/routing.dart';

import 'fixtures/straight_trip.dart';

const _a = Stop(id: 'origin', name: 'Tu ubicación', position: LatLng(0, 0));
const _b = Stop(id: 'b', name: 'Parada B', position: LatLng(0, 0.001));
const _c = Stop(id: 'c', name: 'Parada C', position: LatLng(0, 0.01));
const _d = Stop(id: 'destination', name: 'Casa', position: LatLng(0, 0.0101));

const _line = TransitLine(
  id: 'x',
  code: '1',
  name: 'Alborada',
  badge: 'Alborada',
  mode: TransitMode.busUrbano,
  stopIds: ['b', 'c'],
  shape: [],
);

Itinerary _trip({required double lastWalk}) {
  final t = DateTime(2026, 11, 19, 8);
  Leg leg(LegType type, Stop from, Stop to, double m) => Leg(
    type: type,
    from: from,
    to: to,
    line: type == LegType.ride ? _line : null,
    towards: type == LegType.ride ? 'La Marín' : null,
    path: [from.position, to.position],
    duration: const Duration(minutes: 5),
    startTime: t,
    distanceMeters: m,
  );
  return Itinerary(
    legs: [
      leg(LegType.walk, _a, _b, 120),
      leg(LegType.ride, _b, _c, 1100),
      leg(LegType.walk, _c, _d, lastWalk),
    ],
    duration: const Duration(minutes: 15),
    cost: 0.35,
    transfers: 0,
    walkMeters: 120 + lastWalk,
    departAt: t,
  );
}

void main() {
  int rideStep(TripPlan p) =>
      p.steps.indexWhere((s) => s.kind == TripStepKind.ride);

  test('on the bus, a last walk of a few metres is not "next"', () {
    final p = TripPlan(_trip(lastWalk: 8));
    expect(p.nextLegHeadline(rideStep(p)), startsWith('Llegas a'));
  });

  test('a real last walk is still announced', () {
    final p = TripPlan(_trip(lastWalk: 400));
    expect(p.nextLegHeadline(rideStep(p)), startsWith('Camina'));
  });

  test('waiting for the bus, "next" says where to get off', () {
    final p = TripPlan(_trip(lastWalk: 400));
    final board = p.steps.indexWhere((s) => s.kind == TripStepKind.board);
    // In more than a kilometre there must be stops that the map lacks.
    expect(p.nextLegHeadline(board), 'Bájate en Parada C, a ~5 min');
    final near = TripPlan(straightTrip());
    expect(near.nextLegHeadline(0), 'Bájate en s6, a 6 paradas');
  });

  test('the bus to take comes with its direction and its stop', () {
    final p = TripPlan(_trip(lastWalk: 400));
    final board = p.steps.indexWhere((s) => s.kind == TripStepKind.board);
    expect(p.nextLegHeadline(board - 1), 'Toma el bus Alborada hacia La Marín');
    final card = p.instruction(board);
    expect(card.title, 'Toma el bus Alborada hacia La Marín');
    expect(card.boardAt, 'Parada B');
  });

  group('walking, corner by corner', () {
    // Down Venezuela, right on Carchi, left on García Moreno, and across the
    // square, that has no name.
    const steps = [
      WalkStep(
        turn: WalkTurn.start,
        way: WalkWay.street,
        street: 'Venezuela',
        along: 0,
        meters: 120,
        heading: 180,
      ),
      WalkStep(
        turn: WalkTurn.right,
        way: WalkWay.street,
        street: 'Carchi',
        along: 120,
        meters: 30,
        heading: 270,
      ),
      WalkStep(
        turn: WalkTurn.left,
        way: WalkWay.street,
        street: 'García Moreno',
        along: 150,
        meters: 450,
        heading: 180,
      ),
    ];

    TripPlan plan([List<WalkStep> steps = steps]) {
      final whole = _trip(lastWalk: 600);
      final last = whole.legs.last.copyWith(steps: steps);
      return TripPlan(
        Itinerary(
          legs: [...whole.legs.take(2), last],
          duration: whole.duration,
          cost: whole.cost,
          transfers: 0,
          walkMeters: whole.walkMeters,
          departAt: whole.departAt,
        ),
      );
    }

    TripInstruction at(double? along, {List<WalkStep> of = steps}) {
      final p = plan(of);
      return p.instruction(
        p.steps.length - 1,
        along: along,
        metersLeft: along == null ? null : 600 - along,
        timeLeft: along == null ? null : const Duration(minutes: 7),
      );
    }

    test('starts by the street to take, and says the first corner', () {
      final card = at(0);
      expect(card.title, 'Ve por Venezuela hacia el sur');
      expect(card.subtitle, 'En 120 m gira a la derecha en Carchi');
      // The hour of arrival is on the same screen.
      expect(card.goal, 'Hasta tu destino, 600 m');
      expect(card.turn, same(steps.first));
      expect(card.atTurn, isFalse);
    });

    test('says the next corner and how far it is', () {
      final card = at(60);
      expect(card.title, 'Gira a la derecha en Carchi');
      expect(card.subtitle, 'En 60 m, y enseguida a la izquierda');
      expect(card.turn, same(steps[1]));
      expect(card.atTurn, isFalse);
    });

    test('says what there is at the corner', () {
      final marked = [
        steps.first,
        const WalkStep(
          turn: WalkTurn.right,
          way: WalkWay.street,
          street: 'Carchi',
          along: 120,
          meters: 480,
          heading: 270,
          landmark: 'el mercado',
        ),
      ];
      expect(
        at(0, of: marked).subtitle,
        'En 120 m gira a la derecha en Carchi',
      );
      final card = at(60, of: marked);
      expect(card.title, 'Gira a la derecha en Carchi');
      expect(card.subtitle, 'En 60 m, junto al mercado');
      expect(at(115, of: marked).subtitle, 'Aquí, junto al mercado');
    });

    test('a corner is heard when it is close', () {
      expect(at(0).aloud, 'Ve por Venezuela hacia el sur');
      expect(at(60).aloud, isNull);
      expect(
        at(90).aloud,
        'En 30 m, gira a la derecha en Carchi, y enseguida a la izquierda',
      );
      expect(
        at(118).aloud,
        'Gira a la derecha en Carchi, y enseguida a la izquierda',
      );
      expect(at(300).aloud, isNull);
      const renamed = WalkStep(
        turn: WalkTurn.straight,
        way: WalkWay.street,
        street: 'Bolívar',
        along: 120,
        meters: 480,
        heading: 180,
      );
      final card = at(118, of: [steps.first, renamed]);
      expect(card.title, 'Sigue recto por Bolívar');
      expect(card.aloud, isNull, reason: 'nothing to do there');
    });

    test('at the corner it is here, also a few metres past it', () {
      for (final along in [110.0, 125.0]) {
        final card = at(along);
        expect(card.title, 'Gira a la derecha en Carchi');
        expect(card.subtitle, startsWith('Aquí'));
        expect(card.atTurn, isTrue);
      }
      expect(at(135).title, 'Gira a la izquierda en García Moreno');
    });

    test('on the last street there is only the way to the end', () {
      final card = at(300);
      expect(card.title, 'Camina hasta tu destino');
      expect(card.subtitle, '300 m por García Moreno, ~7 min');
      expect(card.turn, isNull);
      expect(card.goal, isNull);
    });

    test('without GPS, or without streets, the walk is told as a whole', () {
      expect(at(null).title, 'Camina hasta tu destino');
      expect(at(null).subtitle, '600 m, ~5 min');
      expect(at(60, of: const []).title, 'Camina hasta tu destino');
      expect(at(60, of: const []).turn, isNull);
    });
  });
}
