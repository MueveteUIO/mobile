import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:muevete_uio/data/models/models.dart';
import 'package:muevete_uio/features/routing/application/trip_progress.dart';
import 'package:muevete_uio/features/routing/domain/routing.dart';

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
    expect(p.nextLegHeadline(board), 'Bájate en Parada C, la próxima parada');
  });

  test('the bus to take comes with its direction and its stop', () {
    final p = TripPlan(_trip(lastWalk: 400));
    final board = p.steps.indexWhere((s) => s.kind == TripStepKind.board);
    expect(p.nextLegHeadline(board - 1), 'Toma el bus Alborada hacia La Marín');
    final card = p.instruction(board);
    expect(card.title, 'Toma el bus Alborada hacia La Marín');
    expect(card.boardAt, 'Parada B');
  });
}
