import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:muevete_uio/core/geo/geo.dart';
import 'package:muevete_uio/core/widgets/widgets.dart';
import 'package:muevete_uio/data/models/models.dart';
import 'package:muevete_uio/features/map/vector/route_marks.dart';
import 'package:muevete_uio/features/map/vector/signs.dart';
import 'package:muevete_uio/features/map/vector/transit_layers.dart';
import 'package:muevete_uio/features/routing/domain/routing.dart';
import 'package:muevete_uio/features/routing/presentation/widgets/itinerary_stops.dart';

/// Some 2.2 km due north, with a corner in the middle.
const _way = [LatLng(-0.22, -78.5), LatLng(-0.21, -78.5), LatLng(-0.2, -78.5)];

final _at = DateTime(2026, 11, 16, 7);

List<Map<String, dynamic>> _features(Map<String, Object> collection) => [
  for (final f in collection['features']! as List)
    (f as Map).cast<String, dynamic>(),
];

Stop _stop(
  String id,
  String name,
  double lat, [
  List<TransitMode> modes = const [TransitMode.trolebus],
]) => Stop(id: id, name: name, position: LatLng(lat, -78.5), modes: modes);

TransitLine _line(String id, TransitMode mode, {String? badge}) => TransitLine(
  id: id,
  code: id,
  name: id,
  mode: mode,
  badge: badge,
  shape: _way,
  stopIds: const [],
);

void main() {
  group('Signs along a line', () {
    test('evenly spread, and one shows from any distance', () {
      final spots = signSpots(_way, every: 300, base: 16);
      for (var i = 1; i < spots.length; i++) {
        expect(
          GeoUtils.haversine(spots[i - 1].$1, spots[i].$1),
          closeTo(300, 1),
        );
      }
      final always = spots.where((s) => s.$2 == 0).single;
      expect(always.$1.latitude, closeTo(-0.21, 1e-6));
      // From the nearest zoom, each step back hides every other one.
      int seen(int zoom) => spots.where((s) => s.$2 <= zoom).length;
      expect(seen(16), spots.length);
      expect(seen(15), closeTo(spots.length / 2, 1));
      expect(seen(14), closeTo(spots.length / 4, 1));
    });

    test('from afar it goes between two stations, not on one', () {
      final stops = [
        for (final lat in [-0.22, -0.21, -0.2]) LatLng(lat, -78.5),
      ];
      final spots = signSpots(_way, anchor: 0.6, stops: stops);
      final always = spots.firstWhere((s) => s.$2 == 0).$1;
      expect(always.latitude, closeTo(-0.205, 1e-4));
      // Up close there is room: they stay evenly spread.
      final near = [
        for (final s in spots)
          if (s.$2 >= 14) s.$1,
      ];
      final plain = [
        for (final s in signSpots(_way, anchor: 0.6))
          if (s.$2 >= 14) s.$1,
      ];
      expect(near, plain);
    });

    test('nothing on a line that goes nowhere', () {
      expect(signSpots(const []), isEmpty);
      expect(signSpots([_way.first]), isEmpty);
      expect(signSpots([_way.first, _way.first]), isEmpty);
    });

    test('lines on the same avenue keep theirs apart', () {
      final anchors = signAnchors([
        for (final id in ['C1', 'C2', 'C4']) _line(id, TransitMode.trolebus),
        _line('L1', TransitMode.metro),
      ]);
      expect(anchors, {'C1': 0.25, 'C2': 0.5, 'C4': 0.75, 'L1': 0.5});
      final homes = {
        for (final a in anchors.values)
          signSpots(_way, anchor: a).firstWhere((s) => s.$2 == 0).$1,
      };
      expect(homes, hasLength(3));
    });

    test('a feeder says only where it goes', () {
      final feeder = _line(
        'a',
        TransitMode.alimentador,
        badge: 'Alimentador Calderón',
      );
      expect(signLabel(feeder), 'Calderón');
      final bus = _line('b', TransitMode.busUrbano, badge: 'Calderón');
      expect(signImage(bus), isNot(signImage(feeder)));
    });
  });

  group('Stops on the map', () {
    test('each says what it is, and two platforms are one place', () {
      final f = _features(
        stopFeatures([
          _stop('m', 'El Ejido', -0.21, [
            TransitMode.busUrbano,
            TransitMode.metro,
          ]),
          _stop('t1', 'El Ejido', -0.2101),
          _stop('t2', 'El Ejido', -0.2103),
          // Same name, another part of the city.
          _stop('t3', 'El Ejido', -0.25),
          _stop('b', 'Parada en Av. Amazonas', -0.2, [TransitMode.busUrbano]),
        ]),
      );
      Object? of(int i, String key) => (f[i]['properties'] as Map)[key];
      expect([for (final s in f) s['id']], ['m', 't1', 't2', 't3', 'b']);
      expect([for (var i = 0; i < 5; i++) of(i, 'rank')], [0, 1, 1, 1, 2]);
      expect(of(0, 'm'), TransitMode.metro.styleKey);
      expect(
        [for (var i = 0; i < 5; i++) of(i, 'twin')],
        [false, false, true, false, false],
      );
      expect(of(4, 'name'), isNull);
    });
  });

  group('A route', () {
    test('its stops keep their place in the list, for the taps', () {
      final f = _features(
        routeStopFeatures(const [
          RouteStop(LatLng(-0.2, -78.5), Colors.red, name: 'A', main: true),
          RouteStop(LatLng(-0.21, -78.5), Colors.red),
        ]),
      );
      expect([for (final s in f) s['id']], ['0', '1']);
      expect((f[0]['properties'] as Map)['name'], 'A');
      expect(f[1]['properties'] as Map, isNot(contains('name')));
    });

    test('a stretch that is not looked at fades with its signs', () {
      final f = _features(
        routeSignFeatures([
          (_line('C1', TransitMode.trolebus), _way, false),
          (_line('L1', TransitMode.metro), _way, true),
        ]),
      );
      final by = {
        for (final s in f) s['id']: (s['properties'] as Map)['a'] as double,
      };
      expect(by['C1'], 1);
      expect(by['L1'], lessThan(1));
    });

    test('names where one gets on and off, once for each station', () {
      final a = _stop('a', 'La Marín', -0.22);
      final b = _stop('b', 'El Ejido', -0.21);
      final c = _stop('c', 'La Y', -0.2);
      Leg ride(Stop from, Stop to, [List<Stop> passed = const []]) => Leg(
        type: LegType.ride,
        from: from,
        to: to,
        line: _line('l', TransitMode.trolebus),
        intermediate: passed,
        path: [from.position, to.position],
        duration: const Duration(minutes: 5),
        startTime: _at,
      );
      final trip = Itinerary(
        legs: [
          Leg(
            type: LegType.walk,
            from: const Stop(
              id: 'origin',
              name: 'Origen',
              position: LatLng(-0.23, -78.5),
              modes: [],
            ),
            to: a,
            path: [const LatLng(-0.23, -78.5), a.position],
            duration: const Duration(minutes: 2),
            startTime: _at,
          ),
          ride(a, c, [b]),
          ride(c, a),
        ],
        duration: const Duration(minutes: 12),
        cost: 0.35,
        transfers: 1,
        walkMeters: 100,
        departAt: _at,
      );
      final all = itineraryStops(trip, (_) => Colors.red);
      expect(
        [for (final s in all) (s.name, s.main)],
        [
          ('La Marín', true),
          ('El Ejido', false),
          ('La Y', true),
          (null, true),
          ('La Marín', true),
        ],
      );
      final left = itineraryStops(trip, (_) => Colors.red, from: 2);
      expect([for (final s in left) s.name], ['La Y', 'La Marín']);
    });
  });
}
