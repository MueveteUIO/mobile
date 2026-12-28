import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:muevete_uio/features/routing/application/way_back.dart';
import 'package:muevete_uio/features/routing/domain/routing.dart';

import 'fixtures/fixtures.dart';

void main() {
  final graph = NetworkGraph.build(miniNetwork());
  final planner = RaptorRoutePlanner(graph);

  ServiceGap gap(
    DateTime from, {
    LatLng origin = epn,
    LatLng destination = ccElRecreo,
    Set<String> avoid = const {},
  }) => ServiceGap.find(
    graph,
    origin: origin,
    destination: destination,
    from: from,
    day: serviceDay(from),
    avoid: avoid,
  );

  /// The hour offered is the first one from the stops nearby.
  void expectWay(DateTime next) {
    bool way(DateTime at) => planner
        .planSync(origin: epn, destination: ccElRecreo, departAt: at)
        .isNotEmpty;
    expect(way(next), isTrue, reason: '$next');
    final first = firstDeparture(
      graph,
      origin: epn,
      destination: ccElRecreo,
      day: next,
    )!;
    expect(next.difference(first).inMinutes, inInclusiveRange(1, 7));
    expect(next.minute % 5, 0);
  }

  test('after the last one it says when the next is', () {
    final late = gap(monday(23, 58));
    expect(late.last!.isBefore(monday(23, 58)), isTrue);
    expect(late.next!.day, 17);
    expectWay(late.next!);
    expect(late.far, isNull);
  });

  test('past midnight it is still the night before', () {
    final late = gap(DateTime(2026, 11, 17, 1, 30));
    expect(late.last!.day, 16);
    expect(late.next!.day, 17);
  });

  test('before the first one there was no last', () {
    final early = gap(monday(4, 5));
    expect(early.last, isNull);
    expect(early.next!.day, 16);
    expectWay(early.next!);
  });

  test('in the middle of the day the hour is not to blame', () {
    final gapAtTen = gap(monday(10));
    expect((gapAtTen.last, gapAtTen.next, gapAtTen.far), (null, null, null));
  });

  test('without the lines there are, no day has a way', () {
    final none = gap(
      monday(10),
      avoid: {for (final l in graph.network.lines) l.id},
    );
    expect((none.last, none.next, none.far), (null, null, null));
  });

  test('where no bus gets near of, the nearest stop', () {
    const away = LatLng(-0.33, -78.60);
    final there = gap(monday(10), destination: away).far!;
    expect(there.arriving, isTrue);
    expect(there.meters, greaterThan(2500));
    for (final s in graph.stops) {
      expect(
        const Distance().distance(s.position, away),
        greaterThan(there.meters * .98),
      );
    }
    expect(gap(monday(10), origin: away).far!.arriving, isFalse);
  });

  test('from another city there is no nearest stop', () {
    const guayaquil = LatLng(-2.19, -79.88);
    expect(gap(monday(10), destination: guayaquil).far!.stop, isNull);
  });
}
