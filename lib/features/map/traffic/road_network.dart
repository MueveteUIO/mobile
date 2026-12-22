import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';

/// Road class, as exported by database/tools/build_roads.py.
enum RoadClass { trunk, primary, secondary, link }

/// One OSM way of Quito's main road network.
class RoadSegment {
  RoadSegment({
    required this.id,
    required this.name,
    required this.roadClass,
    required this.oneway,
    required this.weight,
    required this.points,
  }) : mid = points[points.length ~/ 2];

  final int id;
  final String? name;
  final RoadClass roadClass;
  final bool oneway;

  /// Congestion weight 0-1.3 (class x known hot corridor).
  final double weight;
  final List<LatLng> points;
  final LatLng mid;
}

/// Main roads (trunk, primary, secondary) of the Quito metro area.
class RoadNetwork {
  const RoadNetwork({
    required this.version,
    required this.attribution,
    required this.segments,
  });

  /// OSM snapshot date (yyyy-mm-dd).
  final String version;
  final String attribution;
  final List<RoadSegment> segments;

  static RoadNetwork parse(String raw) {
    final j = jsonDecode(raw) as Map<String, Object?>;
    final names = (j['names'] as List).cast<String>();
    final roads = j['roads'] as List;
    final out = <RoadSegment>[];
    for (var i = 0; i < roads.length; i++) {
      final r = roads[i] as Map<String, Object?>;
      final flat = (r['p'] as List).cast<num>();
      if (flat.length < 4) continue;
      final pts = <LatLng>[
        for (var k = 0; k + 1 < flat.length; k += 2)
          LatLng(flat[k].toDouble(), flat[k + 1].toDouble()),
      ];
      final n = (r['n'] as num).toInt();
      final k = (r['k'] as num).toInt().clamp(0, RoadClass.values.length - 1);
      out.add(
        RoadSegment(
          id: i,
          name: n >= 0 && n < names.length ? names[n] : null,
          roadClass: RoadClass.values[k],
          oneway: r['o'] == 1,
          weight: (r['w'] as num).toDouble(),
          points: pts,
        ),
      );
    }
    return RoadNetwork(
      version: j['version'] as String? ?? '',
      attribution: j['attribution'] as String? ?? 'OpenStreetMap',
      segments: out,
    );
  }
}

/// Source of the road network (override in tests).
final roadNetworkSourceProvider = Provider<Future<String> Function()>(
  (ref) =>
      () => rootBundle.loadString('assets/data/roads_uio.json'),
);

/// The road network, parsed off the UI thread.
final roadNetworkProvider = FutureProvider<RoadNetwork>((ref) async {
  final raw = await ref.watch(roadNetworkSourceProvider)();
  return compute(RoadNetwork.parse, raw);
});
