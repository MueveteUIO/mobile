import 'dart:math' as math;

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

/// The [key] of each sign along a line of [mode].
List<int> _signs(TransitMode mode, String key) => [
  for (final f in _features(signFeatures([_line('x', mode)], homes: {})))
    (f['properties'] as Map)[key] as int,
];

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

    test('a neighbourhood line waits for its neighbourhood', () {
      expect(_signs(TransitMode.alimentador, 'from').reduce(math.min), 13);
      expect(_signs(TransitMode.interparroquial, 'from').reduce(math.min), 0);
      expect(alwaysSigned(_line('b', TransitMode.busUrbano)), isFalse);
      expect(alwaysSigned(_line('v', TransitMode.interparroquial)), isTrue);
    });

    test('every line says its name before any repeats it', () {
      final lines = [
        for (final mode in TransitMode.values) _line(mode.name, mode),
      ];
      final homes = {for (final l in lines) l.id: 0.5};
      final first = <int>[], again = <int>[];
      for (final f in _features(signFeatures(lines, homes: homes))) {
        final {'from': int from, 'order': int order} = f['properties'] as Map;
        // The feeders wait, so theirs is the one with the lowest turn.
        (order < lines.length ? first : again).add(order);
        if (order < lines.length) expect(from, anyOf(0, 13));
      }
      expect(first.toSet(), hasLength(lines.length));
      expect(again, isNotEmpty);
    });

    test('nothing on a line that goes nowhere', () {
      expect(signSpots(const []), isEmpty);
      expect(signSpots([_way.first]), isEmpty);
      expect(signSpots([_way.first, _way.first]), isEmpty);
    });

    test('a feeder says only where it goes', () {
      final feeder = _line(
        'a',
        TransitMode.alimentador,
        badge: 'Alimentador Calderón',
      );
      expect(feeder.signLabel, 'Calderón');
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

    test('a corner nobody mapped as a stop does not pass for one', () {
      final f = _features(
        stopFeatures([
          _stop('a', 'Amazonas y Colón', -0.2, [TransitMode.busUrbano]),
          const Stop(
            id: 'b',
            name: 'Amazonas y Patria',
            position: LatLng(-0.21, -78.5),
            modes: [TransitMode.busUrbano],
            approx: true,
          ),
        ]),
      );
      expect(
        [for (final s in f) (s['properties'] as Map)['corner']],
        [null, true],
      );
    });
  });

  group('A route', () {
    test('its stops keep their place in the list, for the taps', () {
      final f = _features(
        routeStopFeatures(const [
          RouteStop(
            LatLng(-0.2, -78.5),
            Colors.red,
            name: 'A',
            act: 'Sube en',
            main: true,
          ),
          RouteStop(LatLng(-0.21, -78.5), Colors.red),
        ]),
      );
      expect([for (final s in f) s['id']], ['0', '1']);
      final [first, second] = [for (final s in f) s['properties'] as Map];
      expect((first['act'], first['name']), ('Sube en', 'A'));
      expect(second.keys, isNot(anyOf(contains('act'), contains('name'))));
    });

    test('a stretch that is not looked at fades with its signs', () {
      final f = _features(
        routeSignFeatures([
          RouteRide(_line('C1', TransitMode.trolebus), _way),
          RouteRide(_line('L1', TransitMode.metro), _way, dimmed: true),
        ]),
      );
      final by = {
        for (final s in f) s['id']: (s['properties'] as Map)['a'] as double,
      };
      expect(by['C1'], 1);
      expect(by['L1'], lessThan(1));
    });

    test('says where one gets on, changes and gets off, once a station', () {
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
        [for (final s in all) (s.act, s.name, s.main)],
        [
          ('Sube en', 'La Marín', true),
          (null, 'El Ejido', false),
          ('Cambia en', 'La Y', true),
          (null, null, true),
          ('Baja en', 'La Marín', true),
        ],
      );
      final left = itineraryStops(trip, (_) => Colors.red, from: 2);
      expect(
        [for (final s in left) (s.act, s.name)],
        [('Sube en', 'La Y'), ('Baja en', 'La Marín')],
      );
    });
  });
}
