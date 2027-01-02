import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:muevete_uio/data/models/models.dart';
import 'package:muevete_uio/features/routing/domain/rider_choice.dart';
import 'package:muevete_uio/features/routing/domain/routing.dart';

import 'fixtures/fixtures.dart';

/// Nobody is sent on a long walk to catch a bus.
void main() {
  Map<String, Object?> hours(String start, String end) => {
    for (final day in ['weekday', 'saturday', 'sunday'])
      day: {'start': start, 'end': end},
  };
  Map<String, Object?> stop(String id, double lat, double lng) => {
    'id': id,
    'name': id,
    'lat': lat,
    'lng': lng,
    'modes': ['bus_urbano'],
  };
  Map<String, Object?> line(
    String id,
    List<String> stops,
    Map<String, Object?> schedule,
  ) => {
    'id': id,
    'code': id,
    'name': id,
    'mode': 'bus_urbano',
    'stopIds': stops,
    'avgSpeedKmh': 20,
    'headwayMin': {'peak': 10, 'offPeak': 10},
    'schedule': schedule,
  };

  // "near" passes at the door and closes at 19:00; "late" goes on until 23:00,
  // a walk of some 20 minutes away.
  final graph = NetworkGraph.build(
    TransitNetwork.parse(
      jsonEncode({
        'fares': [
          {'mode': 'bus_urbano', 'full': 0.40, 'reduced': 0.20},
        ],
        'stops': [
          stop('door', -0.2000, -78.5000),
          stop('far', -0.2000, -78.4885),
          stop('end', -0.2500, -78.5000),
        ],
        'lines': [
          line('near', ['door', 'end'], hours('05:00', '19:00')),
          line('late', ['far', 'end'], hours('05:00', '23:00')),
        ],
      }),
    ),
  );
  final planner = RaptorRoutePlanner(graph);
  const home = LatLng(-0.2001, -78.5000), work = LatLng(-0.2501, -78.5000);
  List<Itinerary> plan(DateTime at, {bool further = false}) => planner.planSync(
    origin: home,
    destination: work,
    departAt: at,
    further: further,
  );

  test('by day it takes the bus at the door', () {
    expect(plan(monday(10)).single.lines.single.id, 'near');
  });

  test('once it closes, the long walk is only for who asks for it', () {
    expect(plan(monday(20)), isEmpty);
    final asked = plan(monday(20), further: true).single;
    expect(asked.lines.single.id, 'late');
    expect(asked.longestWalk.inMinutes, inInclusiveRange(16, 25));
  });

  test('far from any bus, the stop across the street counts too', () {
    // Out of town the nearest stop is for the buses that go further out.
    final g = NetworkGraph.build(
      TransitNetwork.parse(
        jsonEncode({
          'stops': [
            stop('out', -0.2000, -78.4858),
            stop('in', -0.2000, -78.4854),
            stop('end', -0.2500, -78.5000),
            stop('last', -0.1500, -78.4800),
          ],
          'lines': [
            {
              ...line('a', ['end', 'out', 'last'], hours('05:00', '23:00')),
              'returnStopIds': ['last', 'in', 'end'],
              'shape': [
                [-0.2500, -78.5000],
                [-0.2000, -78.4858],
                [-0.1500, -78.4800],
              ],
              'returnShape': [
                [-0.1500, -78.4800],
                [-0.2000, -78.4854],
                [-0.2500, -78.5000],
              ],
            },
          ],
        }),
      ),
    );
    final near = g.accessStops(home).stops;
    expect([for (final s in near.keys) g.stops[s].id], ['out', 'in']);
    final trip = RaptorRoutePlanner(g)
        .planSync(origin: home, destination: work, departAt: monday(10))
        .first;
    expect(trip.transfers, 0);
    expect(trip.legs.firstWhere((l) => l.line != null).from.id, 'in');
  });

  test('until when it was, by the bus nearby', () {
    final gap = ServiceGap.find(
      graph,
      origin: home,
      destination: work,
      from: monday(20),
      day: monday(0),
    );
    expect(gap.last!.hour, 18);
    expect(gap.next!.day, monday(0).day + 1);
  });

  test('each minute past ten on foot weighs more', () {
    Itinerary walking(int minutes) => Itinerary(
      legs: [
        Leg(
          type: LegType.walk,
          from: Stop(id: 'a', name: 'a', position: home),
          to: Stop(id: 'b', name: 'b', position: work),
          path: const [home, work],
          duration: Duration(minutes: minutes),
          startTime: monday(8),
        ),
      ],
      duration: Duration(minutes: minutes),
      cost: 0,
      transfers: 0,
      walkMeters: minutes * 83,
      departAt: monday(8),
    );
    double cost(int minutes) => RiderChoice().cost(walking(minutes));
    expect(cost(10) - cost(5), closeTo(10, .01));
    expect(cost(20) - cost(15), closeTo(20, .01));
  });

  test('in the real city no walk to a bus is longer than 15 minutes', () {
    final city = NetworkGraph.build(
      TransitNetwork.parse(
        File('assets/data/transit_uio.json').readAsStringSync(),
      ),
      streets: StreetGraph.parse(
        File('assets/data/walk_uio.bin').readAsBytesSync(),
      ),
    );
    final planner = RaptorRoutePlanner(city);
    const places = [
      LatLng(-0.0890, -78.4250), // Calderón
      LatLng(-0.1260, -78.4420), // Llano Chico
      LatLng(-0.2110, -78.4020), // Tumbaco
      LatLng(-0.2920, -78.4790), // Conocoto
      LatLng(-0.2830, -78.5620), // Chillogallo
      LatLng(-0.2120, -78.4900), // La Floresta
    ];
    for (final from in places) {
      for (final to in places) {
        if (identical(from, to)) continue;
        for (final hour in [7, 20]) {
          for (final it in planner.planSync(
            origin: from,
            destination: to,
            departAt: monday(hour),
          )) {
            expect(it.longestWalk.inSeconds, lessThanOrEqualTo(15 * 60 + 1));
          }
        }
      }
    }
  });
}
