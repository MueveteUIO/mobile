import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:muevete_uio/core/geo/geo.dart';
import 'package:muevete_uio/data/providers.dart';
import 'package:muevete_uio/features/map/application/map_state.dart';
import 'package:muevete_uio/features/reports/application/corrections.dart';
import 'package:muevete_uio/features/routing/domain/routing.dart';

import 'fixtures/fixtures.dart';
import 'fixtures/streets.dart';

const _street = StreetKind.street;

/// A block of 200 x 200 steps: 0 south-west, 1 south-east, 2 north-east,
/// 3 north-west. Its west side is missing.
StreetGraph _block({double east = 0, StreetKind north = _street}) => streets(
  [
    (north: 0, east: 0, height: 2800),
    (north: 0, east: 200, height: 2800),
    (north: 200, east: 200, height: 2800 + east),
    (north: 200, east: 0, height: 2800 + east),
  ],
  [
    (a: 0, b: 1, kind: _street),
    (a: 1, b: 2, kind: _street),
    (a: 2, b: 3, kind: north),
  ],
);

/// Two streets 60 steps apart that meet 400 steps to the east.
StreetGraph _avenue({bool highway = false}) => streets(
  [
    (north: 0, east: 0, height: 2800),
    (north: 0, east: 400, height: 2800),
    (north: 60, east: 400, height: 2800),
    (north: 60, east: 0, height: 2800),
    (north: 30, east: -100, height: 2800),
    (north: 30, east: 300, height: 2800),
  ],
  [
    (a: 0, b: 1, kind: _street),
    (a: 1, b: 2, kind: _street),
    (a: 2, b: 3, kind: _street),
    if (highway) (a: 4, b: 5, kind: StreetKind.highway),
  ],
);

void main() {
  group('pace', () {
    const pace = WalkPace();

    test('5 km/h on the flat, faster down a gentle slope, slower up', () {
      expect(pace.speed(0) * 3.6, closeTo(5, 1e-9));
      expect(pace.speed(-.05) * 3.6, closeTo(5.96, .01));
      expect(pace.speed(.10) * 3.6, closeTo(3.52, .01));
      expect(pace.speed(.10), lessThan(pace.speed(.05)));
      expect(pace.speed(-.30), lessThan(pace.speed(0)));
    });

    test('an absurd slope is noise, not a wall', () {
      expect(pace.speed(3), pace.speed(.35));
      expect(pace.seconds(_street, 0, 4), 0);
    });

    test('steps take their own time', () {
      expect(pace.seconds(StreetKind.steps, 30, 12), closeTo(60, 1e-9));
      expect(pace.seconds(StreetKind.steps, 30, -12), closeTo(50, 1e-9));
    });
  });

  group('the streets file', () {
    test('is read whole', () {
      final g = _block();
      expect((g.version, g.nodes, g.edges), ('2026-12-21', 4, 3));
      expect(g.metersOf(0), closeTo(222.6, .1));
      expect(g.edgesAt(1), [0, 1]);
      expect(g.riseOf(1), 0);
    });

    test('is refused when it is not one, is cut or has something left', () {
      final file = streetsFile(
        [(north: 0, east: 0, height: 2800), (north: 0, east: 90, height: 2801)],
        [(a: 0, b: 1, kind: _street)],
        landmarks: {1: 'la iglesia San Blas'},
      );
      final read = StreetGraph.parse(file);
      expect(read.edges, 1);
      expect(
        [read.landmarkOf(0), read.landmarkOf(1)],
        [null, 'la iglesia San Blas'],
      );
      expect(
        () => StreetGraph.parse(Uint8List.fromList([1, 2, 3])),
        throwsFormatException,
      );
      expect(
        () => StreetGraph.parse(Uint8List.fromList([...file]..[4] = 1)),
        throwsFormatException,
      );
      expect(
        () => StreetGraph.parse(Uint8List.fromList([...file, 0])),
        throwsFormatException,
      );
      for (var n = 0; n < file.length; n++) {
        expect(
          () => StreetGraph.parse(Uint8List.sublistView(file, 0, n)),
          throwsA(anything),
          reason: '$n bytes',
        );
      }
    });

    test('a point is on its nearest street, not behind a gate', () {
      final g = streets(
        [
          (north: 0, east: 0, height: 0),
          (north: 0, east: 100, height: 0),
          (north: 40, east: 0, height: 0),
          (north: 40, east: 100, height: 0),
        ],
        [(a: 0, b: 1, kind: _street), (a: 2, b: 3, kind: StreetKind.private)],
      );
      final at = g.snap(spot(25, 25))!;
      expect(g.kindOf(at.edge), _street);
      expect(at.at, closeTo(.25, .001));
      expect(at.offset, closeTo(27.6, .1));
      expect(g.kindOf(g.snap(spot(40, 25))!.edge), StreetKind.private);
      expect(g.snap(spot(900, 25)), isNull);
    });
  });

  group('walks', () {
    test('go around the block, and the line drawn is the way walked', () {
      final from = StreetWalks(_block()).from(spot(0, 0), reach: 2000);
      final walk = from.walk(spot(200, 0))!;
      expect(walk.meters, closeTo(222.6 + 221.1 + 222.6, 1));
      expect(walk.seconds, closeTo(walk.meters / (5 / 3.6), 1));
      expect(climbOf(from.pieces(spot(200, 0))), 0);
      final path = from.path(spot(200, 0));
      expect(path.first, spot(0, 0));
      expect(path.last, spot(200, 0));
      expect(path, hasLength(4));
      expect(GeoUtils.polylineLength(path), closeTo(walk.meters, 2));
    });

    test('do not leave the street they start on', () {
      final from = StreetWalks(_block()).from(spot(0, 20), reach: 2000);
      final walk = from.walk(spot(0, 180))!;
      expect(walk.meters, closeTo(178.1, .5));
      expect(from.path(spot(0, 180)), hasLength(2));
    });

    test('take longer uphill than back down', () {
      final router = StreetWalks(_block(east: 22));
      final foot = spot(0, 0), top = spot(200, 0);
      final rising = router.from(foot, reach: 2000);
      final falling = router.from(top, reach: 2000);
      final up = rising.walk(top)!, down = falling.walk(foot)!;
      expect(climbOf(rising.pieces(top)), closeTo(22, .1));
      expect(climbOf(falling.pieces(foot)), 0);
      expect(up.meters, closeTo(down.meters, .01));
      expect(up.seconds, greaterThan(down.seconds + 30));

      // Looked at from where it ends, the walk is the same.
      final into = router.into(top, reach: 2000);
      expect(into.walk(foot)!.seconds, closeTo(up.seconds, .01));
      expect(climbOf(into.pieces(foot)), closeTo(22, .1));
      expect(into.path(foot).first, foot);
      expect(into.path(foot).last, top);
    });

    test(
      'avoid a private street but tell its real time when it is the way',
      () {
        final open = StreetWalks(_block()).from(spot(0, 0), reach: 2000);
        final shut = StreetWalks(_block(north: StreetKind.private))
            .from(spot(0, 0), reach: 2000);
        expect(
          shut.walk(spot(200, 0))!.seconds,
          closeTo(open.walk(spot(200, 0))!.seconds, .01),
        );

        // Straight on through the estate, or a bit longer around it.
        final estate = streets(
          [
            (north: 0, east: 0, height: 0),
            (north: 0, east: 300, height: 0),
            (north: 100, east: 150, height: 0),
          ],
          [
            (a: 0, b: 1, kind: StreetKind.private),
            (a: 0, b: 2, kind: _street),
            (a: 2, b: 1, kind: _street),
          ],
        );
        final around = StreetWalks(estate).from(spot(0, 0), reach: 2000);
        expect(around.path(spot(0, 300)), contains(spot(100, 150)));
      },
    );

    test('go along the avenue rather than by an alley or a back street', () {
      // North 200, or round by the east: 283 steps.
      StreetWalks round({Set<int> avenues = const {}, bool alley = false}) =>
          StreetWalks(
            streets(
              [
                (north: 0, east: 0, height: 0),
                (north: 200, east: 0, height: 0),
                (north: 100, east: 50, height: 0),
              ],
              [
                (a: 0, b: 1, kind: _street),
                (a: 0, b: 2, kind: _street),
                (a: 2, b: 1, kind: _street),
              ],
              avenues: avenues,
              hidden: {if (alley) 0},
            ),
          );
      bool turns(StreetWalks walks) => walks
          .from(spot(0, 0), reach: 2000)
          .path(spot(200, 0))
          .contains(spot(100, 50));
      expect(turns(round()), isFalse);
      expect(turns(round(avenues: {1, 2})), isTrue);
      expect(turns(round(alley: true)), isTrue);
      // What it feels like is not what it takes.
      final walk = round(alley: true)
          .from(spot(0, 0), reach: 2000)
          .walk(spot(200, 0))!;
      expect(walk.seconds, closeTo(walk.meters / (5 / 3.6), 1));
    });

    test('tire more uphill', () {
      final up = StreetWalks(_block(east: 22))
          .from(spot(0, 0), reach: 2000)
          .walk(spot(200, 0))!;
      expect(up.climb, closeTo(22, .1));
      expect(up.effort, closeTo(up.meters + 8 * 22, 1));
    });

    test('there is none to a place no street reaches in time', () {
      final from = StreetWalks(_block()).from(spot(0, 0), reach: 400);
      expect(from.walk(spot(0, 200)), isNotNull);
      expect(from.walk(spot(200, 0)), isNull);
    });

    test('cross an avenue in sight even if the map has no crossing', () {
      final from = StreetWalks(_avenue()).from(spot(0, 0), reach: 2000);
      final walk = from.walk(spot(60, 0))!;
      expect(walk.meters, closeTo(66.3 * 1.3, 1));
      expect(walk.seconds, closeTo(walk.meters / (5 / 3.6) + 60, 1));
      expect(from.path(spot(60, 0)), [spot(0, 0), spot(60, 0)]);
      // Near where the streets meet, they are the way.
      final near = StreetWalks(_avenue()).from(spot(0, 380), reach: 2000);
      expect(near.path(spot(60, 380)), hasLength(4));
    });

    test('never cross a highway', () {
      final g = _avenue(highway: true);
      expect(g.crossesHighway(spot(0, 0), spot(60, 0)), isTrue);
      expect(g.crossesHighway(spot(0, 0), spot(25, 100)), isFalse);
      expect(g.crossesHighway(spot(0, 350), spot(60, 350)), isFalse);
      final walk = StreetWalks(g)
          .from(spot(0, 0), reach: 2000)
          .walk(spot(60, 0))!;
      expect(walk.meters, greaterThan(900));
    });

    test('are estimated away from every street', () {
      final from = StreetWalks(_block()).from(spot(5000, 0), reach: 2000);
      final walk = from.walk(spot(5300, 0))!;
      expect(walk.meters, closeTo(333.6 * 1.3, 1));
      expect(from.path(spot(5300, 0)), [spot(5000, 0), spot(5300, 0)]);
    });
  });

  group('in the real city', () {
    late TransitNetwork network;
    late NetworkGraph graph;
    late RaptorRoutePlanner planner;

    setUpAll(() {
      network = TransitNetwork.parse(
        File('assets/data/transit_uio.json').readAsStringSync(),
      );
      graph = NetworkGraph.build(
        network,
        streets: StreetGraph.parse(
          File('assets/data/walk_uio.bin').readAsBytesSync(),
        ),
      );
      planner = RaptorRoutePlanner(graph);
    });

    test('every stop is next to a street', () {
      final g = (graph.walks as StreetWalks).streets;
      for (final s in network.stops) {
        expect(g.snap(s.position)?.offset ?? 999, lessThan(60), reason: s.id);
      }
    });

    test('from the Plaza Grande up to San Juan is a climb', () {
      const plaza = LatLng(-0.2202, -78.5123),
          sanJuan = LatLng(-0.2142, -78.5113);
      final walks = graph.walks;
      final rising = walks.from(plaza, reach: 2500);
      final up = rising.walk(sanJuan)!;
      final down = walks.from(sanJuan, reach: 2500).walk(plaza)!;
      expect(climbOf(rising.pieces(sanJuan)), inInclusiveRange(40, 160));
      expect(up.seconds, greaterThan(down.seconds * 1.1));
    });

    test('El Recreo to the EPN is walked along the streets', () {
      final trips = planner.planSync(
        origin: ccElRecreo,
        destination: epn,
        departAt: monday(7),
      );
      expect(trips, isNotEmpty);
      for (final it in trips) {
        for (final leg in it.legs.where((l) => l.type == LegType.walk)) {
          expect(leg.path.first, leg.from.position);
          expect(leg.path.last, leg.to.position);
          final drawn = GeoUtils.polylineLength(leg.path);
          expect(leg.distanceMeters, greaterThanOrEqualTo(drawn * .98));
          if (drawn > 150) {
            expect(leg.path.length, greaterThan(2));
            expect(leg.distanceMeters, closeTo(drawn, drawn * .02 + 5));
          }
        }
        expect(
          it.walkMeters,
          closeTo(
            it.legs
                .where((l) => l.type == LegType.walk)
                .fold(0.0, (m, l) => m + l.distanceMeters),
            1,
          ),
        );
      }
    });
  });

  group('around the rider', () {
    Future<ProviderContainer> open(Uint8List? file) async {
      final c = ProviderContainer(
        overrides: [
          correctionsProvider.overrideWithBuild((_, _) => const []),
          transitNetworkProvider.overrideWith((ref) async => miniNetwork()),
          streetsSourceProvider.overrideWithValue(() async => file),
        ],
      );
      addTearDown(c.dispose);
      await c.read(networkGraphProvider.future);
      return c;
    }

    test('a broken streets file leaves walks in a straight line', () async {
      final c = await open(Uint8List.fromList([1, 2, 3]));
      final graph = await c.read(networkGraphProvider.future);
      expect(graph.walks, isA<StraightWalks>());
    });

    test('stops come by how long the walk takes', () async {
      final c = await open(File('assets/data/walk_uio.bin').readAsBytesSync());
      final graph = await c.read(networkGraphProvider.future);
      expect(graph.walks, isA<StreetWalks>());
      final at = miniNetwork().stops.first.position;
      final list = c.listen(stopsOnFootProvider(at), (_, _) {}).read()!;
      expect(list, isNotEmpty);
      expect(list.first.walk.meters, lessThan(60));
      for (var i = 1; i < list.length; i++) {
        expect(
          list[i].walk.seconds,
          greaterThanOrEqualTo(list[i - 1].walk.seconds),
        );
      }
    });
  });
}
