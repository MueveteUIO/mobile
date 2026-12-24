import 'package:latlong2/latlong.dart';

import '../../../core/geo/geo.dart';
import '../../../data/models/models.dart';
import 'network_graph.dart';

/// Someone already on a bus: a new plan for them begins at one of the stops
/// where it is about to leave them, not in the middle of the street.
class Aboard {
  Aboard(this.pattern, {required this.along, required this.stops});

  /// On one of [buses], and only the rider can tell which: they get off where
  /// all of them stop. The first one is the most likely. Null at the end of
  /// its route.
  static Aboard? any(
    List<({RoutePattern pattern, double along})> buses,
    List<Stop> stops, {
    double sameCorner = 60,
  }) {
    if (buses.isEmpty) return null;
    final (:pattern, :along) = buses.first;
    Iterable<int> ahead(({RoutePattern pattern, double along}) bus) sync* {
      for (var i = 0; i < bus.pattern.stops.length; i++) {
        if (bus.pattern.stopCum[i] > bus.along + _notice) yield i;
      }
    }

    LatLng at(RoutePattern p, int pos) => stops[p.stops[pos]].position;
    final mine = ahead(buses.first).toList();
    if (mine.isEmpty) return null;
    final others = [
      for (final bus in buses.skip(1))
        [for (final i in ahead(bus)) at(bus.pattern, i)],
    ];
    final shared = mine.takeWhile((i) {
      final here = at(pattern, i);
      return others.every(
        (theirs) =>
            theirs.any((s) => GeoUtils.haversine(s, here) <= sameCorner),
      );
    }).toList();
    return Aboard(
      pattern,
      along: along,
      stops: shared.isEmpty ? [mine.first] : shared,
    );
  }

  final RoutePattern pattern;

  /// Metres of [pattern] behind.
  final double along;

  /// Positions in [pattern] of the stops where to get off.
  final List<int> stops;

  /// A stop nearer than this goes by before the rider reads its name and
  /// reaches the door.
  static const _notice = 120.0;
}
