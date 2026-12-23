import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:muevete_uio/data/models/models.dart';
import 'package:muevete_uio/features/routing/domain/routing.dart';

import 'fixtures/fixtures.dart';

/// Rural lines charge by the stretch ridden from 1 January 2027.
void main() {
  // Four stops on a straight road, 2 km apart: a and a1 in one zone.
  Map<String, Object> stop(String id, double lng) => {
    'id': id,
    'name': id,
    'lat': -0.2,
    'lng': lng,
    'modes': ['interparroquial'],
  };
  const sections = {
    'validFrom': '2026-01-01',
    'points': ['A', 'B', 'C'],
    'stops': [0, 1, 2],
    'full': [
      [0.4, 0.6, 0.9],
      [0.6, 0.4, 0.45],
      [0.9, 0.45, 0.4],
    ],
    'reduced': [
      [0.2, 0.3, 0.45],
      [0.3, 0.2, 0.22],
      [0.45, 0.22, 0.2],
    ],
  };
  Map<String, Object> bus(String id, {Map<String, Object>? sections}) => {
    'id': id,
    'mode': 'interparroquial',
    'code': id,
    'name': id,
    'stopIds': ['a', 'b', 'c'],
    'sections': ?sections,
  };
  TransitNetwork networkOf(List<Map<String, Object>> lines) =>
      TransitNetwork.fromJson({
        'stops': [stop('a', -78.5), stop('b', -78.49), stop('c', -78.46)],
        'fares': [
          {'mode': 'interparroquial', 'full': 0.5, 'reduced': 0.25},
        ],
        'lines': lines,
      });

  group('Reading them', () {
    test('a stop that is dropped takes its zone along', () {
      final net = TransitNetwork.fromJson({
        'stops': [stop('a', -78.5), stop('c', -78.46)],
        'lines': [bus('one', sections: sections)],
      });
      final line = net.lines.single;
      expect(line.stopIds, ['a', 'c']);
      expect(line.sections!.zonesOf(back: false), [0, 2]);
      expect(line.sections!.zonesOf(back: true), [2, 0]);
    });

    test('what does not add up is not a price', () {
      for (final broken in <Map<String, Object>>[
        {
          ...sections,
          'stops': [0, 1],
        },
        {
          ...sections,
          'stops': [0, 1, 3],
        },
        {
          ...sections,
          'full': [
            [0.4],
          ],
        },
        {...sections, 'points': <String>[]},
      ]) {
        final line = networkOf([bus('one', sections: broken)]).lines.single;
        expect(line.sections, isNull, reason: jsonEncode(broken));
      }
    });

    test('saving a line keeps them', () {
      final line = networkOf([bus('one', sections: sections)]).lines.single;
      final again = TransitLine.fromJson(line.toJson()).sections!;
      expect(again.toJson(), line.sections!.toJson());
      expect(again.validFrom, DateTime(2026));
    });
  });

  group('Planning with them', () {
    List<Itinerary> plan(
      TransitNetwork net,
      String from,
      String to, {
      DateTime? at,
      bool reduced = false,
      RouteCriterion criterion = RouteCriterion.fastest,
    }) => RaptorRoutePlanner.fromNetwork(net)
        .planSync(
          origin: net.stopById[from]!.position,
          destination: net.stopById[to]!.position,
          departAt: at ?? monday(10),
          reducedFare: reduced,
          criterion: criterion,
        )
        .where((i) => !i.isWalkOnly)
        .toList();

    final net = networkOf([bus('one', sections: sections)]);

    test('the price is the one of the stretch, either way', () {
      expect(plan(net, 'a', 'c').first.cost, 0.9);
      expect(plan(net, 'c', 'a').first.cost, 0.9);
      expect(plan(net, 'c', 'b').first.cost, 0.45);
      expect(plan(net, 'a', 'c', reduced: true).first.cost, 0.45);
      final ride = plan(
        net,
        'a',
        'c',
      ).first.legs.firstWhere((l) => l.type == LegType.ride);
      expect(ride.cost, 0.9);
    });

    test('before their first day the line charges the fare of its mode', () {
      final later = networkOf([
        bus('one', sections: {...sections, 'validFrom': '2026-11-17'}),
      ]);
      expect(plan(later, 'a', 'c').first.cost, 0.5);
      final next = monday(10).add(const Duration(days: 1));
      expect(plan(later, 'a', 'c', at: next).first.cost, 0.9);
    });

    test('walking to where the cheap stretch starts is an option', () {
      // a and b are 1.1 km apart, both within reach of a point in between.
      List<Itinerary> from(RouteCriterion criterion) =>
          RaptorRoutePlanner.fromNetwork(net).planSync(
            origin: const LatLng(-0.2, -78.4965),
            destination: net.stopById['c']!.position,
            departAt: monday(10),
            criterion: criterion,
          );
      expect(from(RouteCriterion.cheapest).first.cost, 0.45);
    });

    test('a dearer bus is not offered as the same one', () {
      final dear = {
        ...sections,
        'full': [
          for (final row in sections['full']! as List<List<double>>)
            [for (final v in row) v + 0.1],
        ],
      };
      List<String> others(Map<String, Object> second) => [
        for (final l in plan(
          networkOf([
            bus('one', sections: sections),
            bus('two', sections: second),
          ]),
          'a',
          'c',
          criterion: RouteCriterion.cheapest,
        ).first.legs.expand((l) => l.alternatives))
          l.id,
      ];
      expect(others(sections), hasLength(1));
      expect(others(dear), isEmpty);
    });
  });

  group('In Quito', () {
    final raw = File('assets/data/transit_uio.json').readAsStringSync();
    final net = TransitNetwork.parse(raw);
    final planner = RaptorRoutePlanner.fromNetwork(net);
    final lines = [
      for (final l in net.lines)
        if (l.sections != null) l,
    ];

    test('every line of the file with prices by stretch is read', () {
      final inFile = [
        for (final l
            in (jsonDecode(raw) as Map<String, dynamic>)['lines'] as List)
          if ((l as Map<String, dynamic>)['sections'] != null) l['id'],
      ];
      expect(inFile, isNotEmpty);
      expect([for (final l in lines) l.id], inFile);
    });

    test('from 1 January a ride costs what its stretch costs', () {
      var checked = 0;
      for (final line in lines) {
        final stops = net.stopsOf(line);
        for (final at in [
          DateTime(2026, 12, 28, 10),
          DateTime(2027, 1, 4, 10),
        ]) {
          final trips = planner.planSync(
            origin: stops.first.position,
            destination: stops.last.position,
            departAt: at,
          );
          for (final leg in trips.expand((t) => t.legs)) {
            final s = leg.line?.sections;
            if (s == null) continue;
            checked++;
            final prices = {
              for (final back in [false, true])
                if (leg.line!.stopIdsOf(back: back) case final ids
                    when ids.contains(leg.from.id) && ids.contains(leg.to.id))
                  s.price(
                    s.zonesOf(back: back)[ids.indexOf(leg.from.id)],
                    s.zonesOf(back: back)[ids.indexOf(leg.to.id)],
                  ),
            };
            if (at.year == 2027) {
              expect(prices, contains(leg.cost), reason: '${leg.line!.id} $at');
            } else {
              final fare = net.fareFor(leg.line!.mode, at: at)!;
              expect(leg.cost, fare.full, reason: '${leg.line!.id} $at');
            }
          }
          for (final t in trips) {
            final sum = t.legs.fold(0.0, (a, l) => a + l.cost);
            expect(t.cost, closeTo(sum, 0.006));
          }
        }
      }
      expect(checked, greaterThan(50));
    });
  });
}
