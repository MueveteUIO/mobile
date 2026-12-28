import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:muevete_uio/data/models/models.dart';
import 'package:muevete_uio/features/routing/domain/routing.dart';

import 'fixtures/fixtures.dart';

DateTime toMinute(DateTime t) =>
    DateTime(t.year, t.month, t.day, t.hour, t.minute);

void main() {
  final graph = NetworkGraph.build(
    TransitNetwork.parse(
      File('assets/data/transit_uio.json').readAsStringSync(),
    ),
  );
  final planner = RaptorRoutePlanner(graph);

  const quitumbe = LatLng(-0.2965, -78.5563);
  const carapungo = LatLng(-0.0985, -78.4490);
  const cumbaya = LatLng(-0.2010, -78.4290);
  const cotocollao = LatLng(-0.1130, -78.4960);
  const elEjido = LatLng(-0.2100, -78.4990);

  bool byBus(LatLng from, LatLng to, DateTime at) => planner
      .planSync(origin: from, destination: to, departAt: at)
      .any((it) => !it.isWalkOnly);

  final trips = {
    'El Recreo → EPN': (ccElRecreo, epn),
    'EPN → Quitumbe': (epn, quitumbe),
    'Cumbayá → Cotocollao': (cumbaya, cotocollao),
    'Carapungo → El Ejido': (carapungo, elEjido),
  };
  for (final MapEntry(key: name, value: (from, to)) in trips.entries) {
    for (final day in [monday(0), sunday(0)]) {
      test(
        '$name, ${dayKind(day).name}: is the last one the planner finds',
        () {
          final last = lastDeparture(
            graph,
            origin: from,
            destination: to,
            day: day,
          )!;
          printOnFailure('$last');
          expect(
            byBus(from, to, last.subtract(const Duration(minutes: 3))),
            true,
          );
          for (var late = 3; late <= 60; late += 3) {
            expect(byBus(from, to, last.add(Duration(minutes: late))), false);
          }
        },
      );
    }
  }

  for (final MapEntry(key: name, value: (from, to)) in trips.entries) {
    for (final day in [monday(0), sunday(0)]) {
      test(
        '$name, ${dayKind(day).name}: is the first one the planner finds',
        () {
          final first = firstDeparture(
            graph,
            origin: from,
            destination: to,
            day: day,
            // Who leaves too early for the stop nearby is sent further.
            config: graph.config.walkingFurther,
          )!;
          printOnFailure('$first');
          expect(byBus(from, to, first.add(const Duration(minutes: 3))), true);
          for (var early = 3; early <= 60; early += 3) {
            expect(
              byBus(from, to, first.subtract(Duration(minutes: early))),
              false,
            );
          }
        },
      );
    }
  }

  test('a line nobody wants to take opens no way', () {
    final mini = NetworkGraph.build(miniNetwork());
    DateTime? first([Set<String> avoid = const {}]) => firstDeparture(
      mini,
      origin: epn,
      destination: ccElRecreo,
      day: monday(0),
      avoid: avoid,
    );
    expect(first(), isNotNull);
    expect(first({for (final l in mini.network.lines) l.id}), isNull);
  });

  test('each day closes at its own hour', () {
    final mini = NetworkGraph.build(miniNetwork());
    DateTime? last(DateTime day) =>
        lastDeparture(mini, origin: epn, destination: ccElRecreo, day: day);
    // By metro until 23:00; on Sundays it closes at 21:00 and what is left is
    // the Ecovía and then the trolley, whose last one is at 22:00.
    expect(toMinute(last(monday(0))!), monday(22, 45));
    expect(toMinute(last(sunday(0))!), sunday(21, 35));
    expect(
      lastDeparture(
        mini,
        origin: epn,
        destination: const LatLng(0.3, -78.1),
        day: monday(0),
      ),
      isNull,
    );
  });
}
