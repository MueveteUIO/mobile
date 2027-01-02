import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:muevete_uio/data/models/models.dart';
import 'package:muevete_uio/features/routing/domain/itinerary.dart';
import 'package:muevete_uio/features/routing/domain/network_graph.dart';
import 'package:muevete_uio/features/routing/domain/route_planner.dart';

import 'fixtures/fixtures.dart';

/// Regression (QA audit): a ride whose alighting stop is outside the egress
/// radius, followed by a short walking transfer to a stop inside it, was
/// dropped because labels reached by walking were never extended to the
/// destination.
void main() {
  const schedule = {
    'weekday': {'start': '05:00', 'end': '23:00'},
    'saturday': {'start': '05:00', 'end': '23:00'},
    'sunday': {'start': '05:00', 'end': '23:00'},
  };
  Map<String, Object?> stop(String id, double lat, double lng) => {
    'id': id,
    'name': id,
    'lat': lat,
    'lng': lng,
    'modes': ['bus_urbano'],
  };
  Map<String, Object?> line(String id, List<String> stops) => {
    'id': id,
    'code': id,
    'name': id,
    'mode': 'bus_urbano',
    'stopIds': stops,
    'avgSpeedKmh': 20,
    'headwayMin': {'peak': 10, 'offPeak': 10},
    'schedule': schedule,
  };

  // A: s0 -> s1 (about 3.9 km north). s2 is 333 m beyond s1 and served only
  // by line B, which heads east. The destination is 834 m from s1 (outside
  // the 700 m egress radius) but 500 m from s2.
  final network = TransitNetwork.parse(
    jsonEncode({
      'fares': [
        {'mode': 'bus_urbano', 'full': 0.35, 'reduced': 0.17},
      ],
      'stops': [
        stop('s0', -0.2995, -78.5000),
        stop('s1', -0.2640, -78.5000),
        stop('s2', -0.2610, -78.5000),
        stop('s3', -0.2610, -78.4700),
      ],
      'lines': [
        line('A', ['s0', 's1']),
        line('B', ['s2', 's3']),
      ],
    }),
  );
  final planner = RaptorRoutePlanner(
    NetworkGraph.build(
      network,
      config: const RoutingConfig(maxAccessMeters: 700),
    ),
  );

  test('ride + walking transfer + egress walk reaches the destination', () {
    final result = planner.planSync(
      origin: const LatLng(-0.3000, -78.5000),
      destination: const LatLng(-0.2565, -78.5000),
      departAt: monday(10),
      criterion: RouteCriterion.fastest,
    );
    expect(result.every((it) => it.longestWalk.inMinutes <= 15), isTrue);
    final rides = result.where(
      (it) => it.legs.any((l) => l.type == LegType.ride),
    );
    expect(rides, isNotEmpty);
    final it = rides.first;
    expect(it.legs.where((l) => l.type == LegType.ride).single.line!.id, 'A');
    expect(it.legs.last.type, LegType.walk);
    // The walking transfer s1 -> s2 is merged into one walk to the destination.
    expect(it.legs.map((l) => l.type), [
      LegType.walk,
      LegType.ride,
      LegType.walk,
    ]);
    expect(it.legs.last.from.id, 's1');
    expect(it.legs.last.path.length, 3);
    // Legs stay contiguous.
    for (var i = 1; i < it.legs.length; i++) {
      expect(it.legs[i].from.position, it.legs[i - 1].to.position);
    }
  });
}
