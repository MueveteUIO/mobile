import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:muevete_uio/data/models/models.dart';
import 'package:muevete_uio/features/routing/application/route_query.dart';
import 'package:muevete_uio/features/routing/domain/rider_choice.dart';
import 'package:muevete_uio/features/routing/domain/routing.dart';
import 'package:latlong2/latlong.dart';

TransitLine _line(String id, {TrustLevel level = TrustLevel.backed}) =>
    TransitLine(
      id: id,
      code: id,
      name: id,
      mode: TransitMode.busUrbano,
      stopIds: const ['a', 'b'],
      shape: const [],
      trust: LineTrust(level: level),
    );

Itinerary _trip(
  TransitLine line, {
  List<TransitLine> others = const [],
  int minutes = 20,
}) {
  const a = Stop(id: 'a', name: 'A', position: LatLng(0, 0));
  const b = Stop(id: 'b', name: 'B', position: LatLng(0, 0.01));
  final at = DateTime(2027, 1, 4, 8);
  return Itinerary(
    legs: [
      Leg(
        type: LegType.ride,
        line: line,
        from: a,
        to: b,
        path: [a.position, b.position],
        duration: Duration(minutes: minutes),
        startTime: at,
        distanceMeters: 1000,
        alternatives: others,
      ),
    ],
    duration: Duration(minutes: minutes),
    cost: 0.4,
    transfers: 0,
    walkMeters: 0,
    departAt: at,
  );
}

void main() {
  test('reads who backs a line, and keeps it', () {
    final trust = LineTrust.tryFromJson({
      'level': 'debil',
      'hours': 'municipio',
      'by': [
        {'kind': 'municipio', 'date': '2021-10'},
        {'kind': 'mapa', 'date': '2026-03'},
      ],
      'doubt': 'Pregunta al conductor.',
    })!;
    expect(trust.level, TrustLevel.weak);
    expect(trust.hours, HoursSource.city);
    expect(trust.by.first, (kind: 'municipio', month: DateTime(2021, 10)));
    expect(trust.doubt, 'Pregunta al conductor.');
    expect(LineTrust.tryFromJson(trust.toJson())!.toJson(), trust.toJson());
    expect(LineTrust.tryFromJson({'level': 'otro'}), isNull);
    expect(LineTrust.tryFromJson(null), isNull);
  });

  test('a trip is in doubt only when no surer bus does as well', () {
    final weak = _line('w', level: TrustLevel.weak), sure = _line('s');
    expect(_trip(weak).weakLine, weak);
    expect(_trip(weak, others: [sure]).weakLine, isNull);
    expect(_trip(sure).weakLine, isNull);
  });

  test('a bus that may not run goes first only when it saves a lot', () {
    final weak = _line('w', level: TrustLevel.weak), sure = _line('s');
    final choice = RiderChoice();
    final certain = _trip(sure, minutes: 28);
    expect(choice.rank([_trip(weak), certain]).first, certain);
    final slow = _trip(sure, minutes: 50);
    expect(choice.rank([slow, _trip(weak)]).first.weakLine, weak);
  });

  test('a trip that walks much less is offered beside the fastest', () {
    final at = DateTime(2027, 1, 4, 8);
    Itinerary walking(int meters, int minutes) {
      final ride = _trip(_line('l$meters'), minutes: 10).legs.single;
      return Itinerary(
        legs: [
          Leg(
            type: LegType.walk,
            from: ride.from,
            to: ride.from,
            path: const [],
            duration: Duration(minutes: minutes - 10),
            startTime: at,
            distanceMeters: meters.toDouble(),
          ),
          ride,
        ],
        duration: Duration(minutes: minutes),
        cost: 0.4,
        transfers: 0,
        walkMeters: meters.toDouble(),
        departAt: at,
      );
    }

    final far = walking(1300, 30), near = walking(300, 38);
    expect(near.sparesTheWalk(far), isTrue);
    expect(near.backupFor([far, near]), isNull);
    expect(leastWalk([far, near]), near);
    // Half an hour more for a kilometre is not a favour.
    expect(leastWalk([far, walking(300, 60)]), isNull);
    expect(leastWalk([far]), isNull);
  });

  test('every line of the city says who backs it', () {
    final json = jsonDecode(
      File('assets/data/transit_uio.json').readAsStringSync(),
    ) as Map<String, Object?>;
    final lines = [
      for (final l in json['lines']! as List)
        TransitLine.tryFromJson(l as Map<String, Object?>)!,
    ];
    for (final l in lines) {
      expect(l.trust.by, isNotEmpty, reason: l.id);
      expect(
        l.trust.by.every((w) => w.kind == 'pasajeros' || w.kind == 'app'),
        isFalse,
        reason: 'comments alone: ${l.id}',
      );
      expect(l.verified, l.trust.level == TrustLevel.confirmed);
      expect(l.sign, isNotNull, reason: l.id);
    }
    expect(lines.where((l) => l.isWeak).length, lessThan(lines.length * 0.1));
  });

  test('a doubtful line never heads a ride that a confirmed one makes', () {
    final net = TransitNetwork.fromJson(
      jsonDecode(File('assets/data/transit_uio.json').readAsStringSync())
          as Map<String, Object?>,
    );
    final planner = RaptorRoutePlanner(NetworkGraph.build(net));
    // From La Santiago to La Jota without the company that goes straight.
    final found = planner.planSync(
      origin: const LatLng(-0.2505, -78.54),
      destination: const LatLng(-0.26627, -78.53772),
      departAt: DateTime(2027, 1, 4, 8),
      avoid: {
        for (final l in net.lines)
          if (l.id.contains('disutran')) l.id,
      },
    );
    expect(found.where((it) => it.rides.isNotEmpty), isNotEmpty);
    for (final it in found) {
      var at = it.legs.first.startTime;
      for (final leg in it.legs) {
        expect(leg.startTime.difference(at).inSeconds.abs(), lessThan(2));
        expect(leg.wait.inSeconds, greaterThanOrEqualTo(0));
        at = leg.startTime.add(leg.duration);
        if (leg.line?.isWeak ?? false) {
          expect(leg.alternatives.where((l) => !l.isWeak), isEmpty);
        }
      }
    }
  });
}
