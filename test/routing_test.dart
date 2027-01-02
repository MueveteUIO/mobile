import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:muevete_uio/data/models/models.dart';
import 'package:muevete_uio/features/routing/domain/fare_policy.dart';
import 'package:muevete_uio/features/routing/domain/itinerary.dart';
import 'package:muevete_uio/features/routing/domain/network_graph.dart';
import 'package:muevete_uio/features/routing/domain/route_planner.dart';
import 'package:muevete_uio/features/routing/domain/street_graph.dart';

import 'fixtures/fixtures.dart';
import 'fixtures/streets.dart';

void main() {
  final network = miniNetwork();
  final graph = NetworkGraph.build(network);
  final planner = RaptorRoutePlanner(graph);

  List<Itinerary> plan({
    DateTime? at,
    RouteCriterion criterion = RouteCriterion.fastest,
    bool reduced = false,
    LatLng from = ccElRecreo,
    LatLng to = epn,
  }) => planner.planSync(
    origin: from,
    destination: to,
    departAt: at ?? monday(10),
    criterion: criterion,
    reducedFare: reduced,
  );

  group('NetworkGraph', () {
    test('two patterns per bidirectional line, transfers within 500 m', () {
      expect(graph.patterns, hasLength(8));
      final marin = graph.stopIndex['ecovia_la_marin']!;
      final plaza = graph.stopIndex['trole_plaza_grande']!;
      expect(graph.transfers[plaza].map((e) => e.to), contains(marin));
      for (final edges in graph.transfers) {
        for (final e in edges) {
          expect(e.meters, lessThanOrEqualTo(500 * 1.3 + 1e-6));
        }
      }
    });

    test('stop positions along the shape increase monotonically', () {
      for (final p in graph.patterns) {
        for (var i = 1; i < p.stopCum.length; i++) {
          expect(p.stopCum[i], greaterThan(p.stopCum[i - 1]));
        }
        final path = p.pathBetween(0, p.stops.length - 1);
        expect(
          path.first.latitude,
          closeTo(graph.stops[p.stops.first].position.latitude, 0.002),
        );
        expect(
          path.last.latitude,
          closeTo(graph.stops[p.stops.last].position.latitude, 0.002),
        );
      }
    });
  });

  group('Reference case: CC El Recreo → EPN', () {
    final results = plan();

    test('returns a Metro route and a Trole/Ecovía/bus alternative', () {
      expect(results, isNotEmpty);
      expect(results.length, lessThanOrEqualTo(6));
      expect(results.any((i) => i.modes.contains(TransitMode.metro)), isTrue);
      expect(
        results.any(
          (i) =>
              !i.modes.contains(TransitMode.metro) &&
              i.modes.any(
                (m) => {
                  TransitMode.trolebus,
                  TransitMode.ecovia,
                  TransitMode.busUrbano,
                }.contains(m),
              ),
        ),
        isTrue,
      );
    });

    test('itineraries are consistent', () {
      for (final it in results) {
        final sum = it.legs.fold(Duration.zero, (a, l) => a + l.duration);
        expect(sum, it.duration);
        expect(it.legs.first.from.id, 'origin');
        expect(it.legs.last.to.id, 'destination');
        expect(it.transfers, lessThanOrEqualTo(3));
        expect(it.transfers, math.max(0, it.rideCount - 1));
        final legCost = it.legs.fold(0.0, (a, l) => a + l.cost);
        expect(legCost, closeTo(it.cost, 0.011));
        for (var i = 1; i < it.legs.length; i++) {
          expect(it.legs[i].from.id, it.legs[i - 1].to.id);
          expect(it.legs[i].startTime, it.legs[i - 1].endTime);
        }
        for (final r in it.rides) {
          expect(r.path.length, greaterThanOrEqualTo(2));
          expect(r.wait, greaterThan(Duration.zero));
        }
      }
    });

    test('no duplicated line sequences', () {
      final sigs = results.map((i) => i.signature).toList();
      expect(sigs.toSet().length, sigs.length);
    });

    test('trole → ecovía transfer is integrated (no second fare)', () {
      final te = results.where(
        (i) =>
            i.modes.length == 2 &&
            i.modes[0] == TransitMode.trolebus &&
            i.modes[1] == TransitMode.ecovia,
      );
      for (final it in te) {
        expect(it.cost, closeTo(0.35, 1e-9));
      }
    });
  });

  group('Sorting by criterion', () {
    for (final c in RouteCriterion.values) {
      test(c.name, () {
        final r = plan(criterion: c);
        expect(r, isNotEmpty);
        for (var i = 1; i < r.length; i++) {
          final a = r[i - 1], b = r[i];
          switch (c) {
            case RouteCriterion.fastest:
              expect(a.duration, lessThanOrEqualTo(b.duration));
            case RouteCriterion.cheapest:
              expect(a.cost, lessThanOrEqualTo(b.cost + 1e-9));
            case RouteCriterion.fewestTransfers:
              expect(a.transfers, lessThanOrEqualTo(b.transfers));
          }
        }
      });
    }

    test('first result is optimal for its criterion', () {
      final fastest = plan(criterion: RouteCriterion.fastest);
      final cheapest = plan(criterion: RouteCriterion.cheapest);
      final fewest = plan(criterion: RouteCriterion.fewestTransfers);
      expect(
        fastest.first.duration,
        fastest.map((e) => e.duration).reduce((a, b) => a < b ? a : b),
      );
      expect(cheapest.first.cost, cheapest.map((e) => e.cost).reduce(math.min));
      expect(
        fewest.first.transfers,
        fewest.map((e) => e.transfers).reduce(math.min),
      );
    });
  });

  test('reduced fare lowers cost', () {
    final full = plan(criterion: RouteCriterion.cheapest);
    final reduced = plan(criterion: RouteCriterion.cheapest, reduced: true);
    expect(reduced.first.cost, lessThan(full.first.cost));
    final metroFull = full.firstWhere(
      (i) => i.modes.contains(TransitMode.metro),
    );
    final metroRed = reduced.firstWhere(
      (i) => i.signature == metroFull.signature,
    );
    expect(metroRed.cost, lessThan(metroFull.cost));
  });

  group('Operating hours', () {
    test('bus excluded on Sunday (no service) and after 20:00', () {
      for (final at in [sunday(10), monday(21)]) {
        final r = plan(at: at);
        expect(r, isNotEmpty);
        expect(
          r.expand((i) => i.lines).map((l) => l.id),
          isNot(contains('bus_recreo_floresta')),
        );
      }
      // …but used on a weekday morning.
      expect(
        plan(at: monday(10)).expand((i) => i.lines).map((l) => l.id),
        contains('bus_recreo_floresta'),
      );
    });

    test('nothing runs at 03:00 → no transit itineraries', () {
      final r = plan(at: monday(3));
      expect(r.where((i) => !i.isWalkOnly), isEmpty);
    });

    test('peak hours use the peak headway for the wait', () {
      final peak = plan(at: monday(7, 30));
      final metro = peak.firstWhere((i) => i.modes.first == TransitMode.metro);
      // Half of 4 min, plus 1 % for the Metro's small irregularity.
      expect(metro.rides.first.wait, const Duration(seconds: 121));
      final off = plan(at: monday(11));
      final metroOff = off.firstWhere(
        (i) => i.modes.first == TransitMode.metro,
      );
      expect(metroOff.rides.first.wait, const Duration(seconds: 242)); // of 8
    });
  });

  test('walk-only option offered for short trips (< 2 km)', () {
    final r = plan(
      from: const LatLng(-0.2200, -78.5125), // Plaza Grande
      to: const LatLng(-0.2140, -78.5030), // La Alameda
    );
    expect(r.any((i) => i.isWalkOnly), isTrue);
    expect(plan().any((i) => i.isWalkOnly), isFalse); // 6 km
  });

  test('no integration policy makes trole → ecovía cost two fares', () {
    final p = RaptorRoutePlanner(graph, farePolicy: FarePolicy.none);
    final r = p.planSync(
      origin: ccElRecreo,
      destination: epn,
      departAt: sunday(10),
      criterion: RouteCriterion.cheapest,
    );
    for (final it in r.where(
      (i) =>
          i.modes.length == 2 && i.modes.every((m) => m != TransitMode.metro),
    )) {
      expect(it.cost, closeTo(0.70, 1e-9));
    }
  });

  test('plan() async API works', () async {
    final r = await planner.plan(
      origin: ccElRecreo,
      destination: epn,
      departAt: monday(9),
    );
    expect(r, isNotEmpty);
  });

  test('performance: ~1500 stops / 60 lines plans in < 300 ms', () {
    final big = _syntheticNetwork(stops: 1500, lines: 60, seed: 3);
    final sw = Stopwatch()..start();
    final g = NetworkGraph.build(big);
    final buildMs = sw.elapsedMilliseconds;
    final p = RaptorRoutePlanner(g);
    final rnd = math.Random(11);
    var worst = 0;
    var found = 0;
    for (var i = 0; i < 10; i++) {
      LatLng rp() => LatLng(
        -0.33 + rnd.nextDouble() * 0.22,
        -78.56 + rnd.nextDouble() * 0.10,
      );
      sw.reset();
      final r = p.planSync(
        origin: rp(),
        destination: rp(),
        departAt: monday(8),
      );
      worst = math.max(worst, sw.elapsedMilliseconds);
      if (r.any((i) => !i.isWalkOnly)) found++;
    }
    // ignore: avoid_print
    print('graph build: $buildMs ms, worst plan: $worst ms, found: $found/10');
    expect(found, greaterThan(5));
    expect(worst, lessThan(300));
  });

  group('A stop up the hill', () {
    // One bus passes the door; a quicker one, the top of the hill.
    Map<String, Object> stop(String id, LatLng at) => {
      'id': id,
      'name': id,
      'lat': at.latitude,
      'lng': at.longitude,
      'modes': ['bus_urbano'],
    };
    Map<String, Object> bus(String id, String from, String to, int kmh) => {
      'id': id,
      'mode': 'bus_urbano',
      'code': id,
      'name': id,
      'stopIds': [from, to],
      'avgSpeedKmh': kmh,
    };
    final home = spot(0, 0), office = spot(700, 5100);
    List<Itinerary> options({
      int doorKmh = 20,
      double top = 2860,
      RoutingConfig config = const RoutingConfig(),
    }) {
      final net = TransitNetwork.fromJson({
        'stops': [
          stop('door', spot(0, 100)),
          stop('top', spot(700, 0)),
          stop('there', spot(700, 5000)),
        ],
        'lines': [
          bus('low', 'door', 'there', doorKmh),
          bus('high', 'top', 'there', 40),
        ],
      });
      final ground = streets(
        [
          (north: 0, east: 0, height: 2800),
          (north: 0, east: 100, height: 2800),
          (north: 700, east: 0, height: top),
          (north: 700, east: 5000, height: top),
          (north: 700, east: 5100, height: top),
        ],
        [
          (a: 0, b: 1, kind: StreetKind.street),
          (a: 0, b: 2, kind: StreetKind.street),
          (a: 3, b: 4, kind: StreetKind.street),
        ],
      );
      return RaptorRoutePlanner(
        NetworkGraph.build(net, config: config, streets: ground),
      ).planSync(origin: home, destination: office, departAt: monday(10));
    }

    Set<String> lines(List<Itinerary> options) => {
      for (final o in options) ...o.lines.map((l) => l.id),
    };

    test('is not offered when a bus passes the door for the same money', () {
      expect(lines(options()), {'low'});
    });

    test('stays when the other bus takes far longer', () {
      expect(lines(options(doorKmh: 6)), contains('high'));
    });

    test('is no trouble when there is no hill', () {
      expect(lines(options(top: 2800)), contains('high'));
    });
  });

  group('A line that comes back along other streets', () {
    // There along the south pavement, back along the north one, 300 m apart.
    Map<String, Object> stop(String id, double lat, double lng) => {
      'id': id,
      'name': id,
      'lat': lat,
      'lng': lng,
      'modes': ['bus_urbano'],
    };
    Map<String, Object> bus(String id) => {
      'id': id,
      'mode': 'bus_urbano',
      'code': id,
      'name': id,
      'stopIds': ['a', 'b', 'c'],
      'shape': [
        [-0.200, -78.500],
        [-0.200, -78.460],
      ],
      'returnStopIds': ['c2', 'b2', 'a2'],
      'returnShape': [
        [-0.197, -78.460],
        [-0.197, -78.500],
      ],
    };
    final net = TransitNetwork.fromJson({
      'stops': [
        stop('a', -0.200, -78.500),
        stop('b', -0.200, -78.480),
        stop('c', -0.200, -78.460),
        stop('a2', -0.197, -78.500),
        stop('b2', -0.197, -78.480),
        stop('c2', -0.197, -78.460),
      ],
      'lines': [bus('one'), bus('two')],
    });
    final planner = RaptorRoutePlanner.fromNetwork(net);
    Leg ride(String from, String to, {Set<String> avoid = const {}}) => planner
        .planSync(
          origin: net.stopById[from]!.position,
          destination: net.stopById[to]!.position,
          departAt: monday(10),
          avoid: avoid,
        )
        .expand((i) => i.legs)
        .firstWhere((l) => l.type == LegType.ride);

    test('boards, rides and heads the right way in each direction', () {
      final there = ride('a', 'c');
      expect(there.from.id, 'a');
      expect(there.towards, net.stopById['c']!.name);
      expect(there.path.every((p) => p.latitude == -0.200), isTrue);
      final back = ride('c2', 'a2');
      expect(back.from.id, 'c2');
      expect(back.intermediate.single.id, 'b2');
      expect(back.towards, net.stopById['a2']!.name);
      expect(back.path.every((p) => (p.latitude + 0.197).abs() < 1e-6), isTrue);
    });

    test('its return stops know the line, and saving it keeps them', () {
      expect(net.linesAt('b2').map((l) => l.id), ['one', 'two']);
      final line = net.lines.first;
      final again = TransitLine.fromJson(line.toJson());
      expect(again.returnStopIds, line.returnStopIds);
      expect(again.returnShape, line.returnShape);
    });

    test('half a return is no return', () {
      final half = TransitLine.fromJson({...bus('x'), 'returnShape': []});
      expect(half.hasOwnReturn, isFalse);
      expect(half.stopIdsOf(back: true), ['c', 'b', 'a']);
    });

    test('a line to avoid does not shorten the wait', () {
      final both = ride('a', 'c');
      final alone = ride('a', 'c', avoid: {'two'});
      expect(both.alternatives, hasLength(1));
      expect(alone.alternatives, isEmpty);
      expect(alone.wait, greaterThan(both.wait));
    });
  });

  group('Whichever comes first', () {
    const west = -78.500, east = -78.460;
    Map<String, Object> stop(String id, double lng) => {
      'id': id,
      'name': id,
      'lat': -0.200,
      'lng': lng,
      'modes': ['bus_urbano'],
    };
    Map<String, Object> bus(
      String id, {
      double detour = 0,
      int every = 10,
      String until = '22:00',
    }) => {
      'id': id,
      'mode': 'bus_urbano',
      'code': id,
      'name': id,
      'stopIds': ['a', 'b'],
      'oneWay': true,
      'avgSpeedKmh': 18,
      'headwayMin': every,
      'schedule': {
        'weekday': {'start': '05:30', 'end': until},
      },
      'shape': [
        [-0.200, west],
        if (detour > 0) [-0.200 + detour, (west + east) / 2],
        [-0.200, east],
      ],
    };
    Leg ride(List<Map<String, Object>> lines) =>
        RaptorRoutePlanner.fromNetwork(
              TransitNetwork.fromJson({
                'stops': [stop('a', west), stop('b', east)],
                'lines': lines,
              }),
            )
            .planSync(
              origin: const LatLng(-0.200, west),
              destination: const LatLng(-0.200, east),
              departAt: monday(21),
            )
            .first
            .legs
            .firstWhere((l) => l.type == LegType.ride);
    List<String> others(Leg l) => [for (final a in l.alternatives) a.id];

    test('a bus that goes round about is not as good', () {
      final leg = ride([bus('one'), bus('two'), bus('round', detour: 0.06)]);
      expect([leg.line!.id, ...others(leg)]..sort(), ['one', 'two']);
      expect(
        leg.wait.inSeconds,
        closeTo(ride([bus('one')]).wait.inSeconds / 2, 1),
      );
    });

    test('nor one that no longer runs', () {
      final leg = ride([bus('one'), bus('early', until: '20:00')]);
      expect(others(leg), isEmpty);
      expect(leg.wait, ride([bus('one')]).wait);
    });

    test('what a slower one loses on the way counts', () {
      final alone = ride([bus('one')]);
      final leg = ride([bus('one'), bus('slower', detour: 0.012)]);
      expect(leg.line!.id, 'one');
      expect(others(leg), ['slower']);
      expect(leg.wait, lessThan(alone.wait));
      expect(leg.wait.inSeconds, greaterThan(alone.wait.inSeconds / 2 + 20));
    });

    test('many slow buses can beat a quick one that hardly comes', () {
      final many = [for (var i = 0; i < 4; i++) bus('$i', detour: 0.006)];
      final leg = ride([bus('rare', every: 60), ...many]);
      expect(leg.wait.inMinutes, lessThan(4));
      expect(others(leg).length, greaterThanOrEqualTo(3));
    });
  });
}

/// Grid-like synthetic city: N–S and E–W lines over a Quito-sized area.
TransitNetwork _syntheticNetwork({
  required int stops,
  required int lines,
  required int seed,
}) {
  final rnd = math.Random(seed);
  final perLine = stops ~/ lines;
  final allStops = <Stop>[];
  final allLines = <TransitLine>[];
  for (var l = 0; l < lines; l++) {
    final vertical = l.isEven;
    final offset = rnd.nextDouble();
    final ids = <String>[];
    for (var i = 0; i < perLine; i++) {
      final t = i / (perLine - 1);
      final lat = vertical ? -0.35 + 0.26 * t : -0.35 + 0.26 * offset;
      final lng = vertical ? -78.57 + 0.12 * offset : -78.57 + 0.12 * t;
      final id = 's${l}_$i';
      allStops.add(
        Stop(
          id: id,
          name: id,
          position: LatLng(
            lat + (rnd.nextDouble() - .5) * 0.002,
            lng + (rnd.nextDouble() - .5) * 0.002,
          ),
        ),
      );
      ids.add(id);
    }
    allLines.add(
      TransitLine(
        id: 'l$l',
        code: 'L$l',
        name: 'Línea $l',
        mode: l % 3 == 0 ? TransitMode.trolebus : TransitMode.busUrbano,
        stopIds: ids,
        shape: const [],
        hasExplicitShape: false,
      ),
    );
  }
  return TransitNetwork(
    stops: allStops,
    lines: allLines,
    fares: const [
      Fare(mode: TransitMode.busUrbano, full: 0.35, reduced: 0.17),
      Fare(mode: TransitMode.trolebus, full: 0.35, reduced: 0.17),
    ],
  );
}
