import 'package:latlong2/latlong.dart';

import '../../../core/geo/geo.dart';
import '../../../data/models/models.dart';

/// Tunable constants for graph building and routing.
class RoutingConfig {
  /// Creates a config (defaults follow `docs/ARCHITECTURE.md`).
  const RoutingConfig({
    this.maxAccessMeters = 1000,
    this.fallbackAccessMeters = 2500,
    this.maxTransferMeters = 500,
    this.walkSpeedKmh = 5,
    this.walkDetourFactor = 1.3,
    this.maxTransfers = 3,
    this.maxResults = 6,
    this.walkOnlyMaxMeters = 2000,
    this.transferPenaltySeconds = 60,
    this.alternativeSlack = 1.5,
  });

  /// Max straight-line distance origin/destination → stop (meters).
  final double maxAccessMeters;

  /// When no stop is within [maxAccessMeters], the 3 nearest stops up to
  /// this distance are used instead (valleys / sparse areas).
  final double fallbackAccessMeters;

  /// Max straight-line distance of a walking transfer between stops.
  final double maxTransferMeters;

  /// Walking speed.
  final double walkSpeedKmh;

  /// Multiplier from straight-line to street walking distance.
  final double walkDetourFactor;

  /// Max transfers (rides − 1).
  final int maxTransfers;

  /// Max itineraries returned.
  final int maxResults;

  /// A walk-only option is offered when origin–destination is shorter.
  final double walkOnlyMaxMeters;

  /// Extra seconds added to every walking transfer (orientation, stairs).
  final int transferPenaltySeconds;

  /// Non-Pareto alternatives are added if their duration is within this
  /// factor (+10 min) of the fastest option, to show variety (e.g. Metro vs
  /// Trole). Set to 0 to return the strict Pareto set only.
  final double alternativeSlack;

  /// Walking speed in m/s.
  double get walkSpeedMs => walkSpeedKmh / 3.6;

  /// Street walking meters for a straight-line distance.
  double walkMeters(double straight) => straight * walkDetourFactor;

  /// Walking seconds for a straight-line distance.
  int walkSeconds(double straight) =>
      (walkMeters(straight) / walkSpeedMs).round();
}

/// One direction of a line, with precomputed distances/times per stop.
class RoutePattern {
  /// Creates a pattern.
  RoutePattern({
    required this.index,
    required this.line,
    required this.reversed,
    required this.stops,
    required this.shape,
    required this.shapeCum,
    required this.stopCum,
  }) : cumSeconds = [for (final m in stopCum) m / (line.avgSpeedKmh / 3.6)];

  /// Index in [NetworkGraph.patterns].
  final int index;

  /// The line.
  final TransitLine line;

  /// True for the B→A direction.
  final bool reversed;

  /// Stop indices (into [NetworkGraph.stops]) in travel order.
  final List<int> stops;

  /// Geometry in travel order.
  final List<LatLng> shape;

  /// Cumulative meters at each [shape] vertex.
  final List<double> shapeCum;

  /// Meters along [shape] at each stop position.
  final List<double> stopCum;

  /// Seconds from the first stop at each stop position.
  final List<double> cumSeconds;

  /// Ride seconds between positions [from] < [to].
  double rideSeconds(int from, int to) => cumSeconds[to] - cumSeconds[from];

  /// Ride meters between positions.
  double rideMeters(int from, int to) => stopCum[to] - stopCum[from];

  /// Sub-polyline of the shape between stop positions [from] and [to].
  List<LatLng> pathBetween(int from, int to) {
    final a = stopCum[from], b = stopCum[to];
    final out = <LatLng>[_pointAt(a)];
    for (var i = 0; i < shape.length; i++) {
      if (shapeCum[i] > a && shapeCum[i] < b) out.add(shape[i]);
    }
    out.add(_pointAt(b));
    return out;
  }

  LatLng _pointAt(double d) {
    if (shape.length == 1 || d <= 0) return shape.first;
    if (d >= shapeCum.last) return shape.last;
    var lo = 1, hi = shapeCum.length - 1;
    while (lo < hi) {
      final mid = (lo + hi) >> 1;
      if (shapeCum[mid] < d) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    final seg = shapeCum[lo] - shapeCum[lo - 1];
    final t = seg <= 0 ? 0.0 : (d - shapeCum[lo - 1]) / seg;
    return GeoUtils.lerp(shape[lo - 1], shape[lo], t);
  }
}

/// A walking edge between two stops.
typedef WalkEdge = ({int to, int seconds, double meters});

/// Precomputed routing graph, built once per [TransitNetwork].
///
/// Nodes are stops; ride edges are implicit in [patterns]; walk edges are in
/// [transfers]. Also holds a [SpatialIndex] for access/egress lookups.
class NetworkGraph {
  NetworkGraph._({
    required this.network,
    required this.config,
    required this.stops,
    required this.stopIndex,
    required this.patterns,
    required this.patternsAtStop,
    required this.transfers,
    required this.index,
  });

  /// Builds the graph. O(stops · neighbours + Σ shape points).
  factory NetworkGraph.build(
    TransitNetwork network, {
    RoutingConfig config = const RoutingConfig(),
  }) {
    final stops = network.stops;
    final stopIndex = {for (var i = 0; i < stops.length; i++) stops[i].id: i};
    final patterns = <RoutePattern>[];
    final patternsAtStop = List.generate(stops.length, (_) => <(int, int)>[]);

    void addPattern(
      TransitLine line,
      List<int> idx,
      List<LatLng> shape,
      bool rev,
    ) {
      if (idx.length < 2) return;
      final pattern = _buildPattern(
        index: patterns.length,
        line: line,
        stopIdx: idx,
        stopPos: [for (final i in idx) stops[i].position],
        shape: shape,
        reversed: rev,
      );
      patterns.add(pattern);
      for (var p = 0; p < idx.length; p++) {
        patternsAtStop[idx[p]].add((pattern.index, p));
      }
    }

    for (final line in network.lines) {
      for (final back in [false, if (!line.oneWay) true]) {
        final idx = [
          for (final id in line.stopIdsOf(back: back)) ?stopIndex[id],
        ];
        final shape = line.shapeOf(back: back);
        addPattern(
          line,
          idx,
          shape.length >= 2 ? shape : [for (final i in idx) stops[i].position],
          back,
        );
      }
    }

    final spatial = SpatialIndex<int>(
      List.generate(stops.length, (i) => i),
      (i) => stops[i].position,
      cellSizeMeters: 500,
    );
    final transfers = List.generate(stops.length, (i) {
      return <WalkEdge>[
        for (final hit in spatial.within(
          stops[i].position,
          config.maxTransferMeters,
        ))
          if (hit.item != i)
            (
              to: hit.item,
              seconds:
                  config.walkSeconds(hit.distance) +
                  config.transferPenaltySeconds,
              meters: config.walkMeters(hit.distance),
            ),
      ];
    });

    return NetworkGraph._(
      network: network,
      config: config,
      stops: stops,
      stopIndex: stopIndex,
      patterns: patterns,
      patternsAtStop: patternsAtStop,
      transfers: transfers,
      index: spatial,
    );
  }

  /// Projects stops on the shape (monotonic). If the shape is unreliable
  /// (some stop > 300 m away) the stop coordinates are used as geometry.
  static RoutePattern _buildPattern({
    required int index,
    required TransitLine line,
    required List<int> stopIdx,
    required List<LatLng> stopPos,
    required List<LatLng> shape,
    required bool reversed,
  }) {
    var geom = shape;
    var cum = GeoUtils.cumulativeDistances(geom);
    List<double>? stopCum = _project(stopPos, geom, cum);
    if (stopCum == null) {
      geom = stopPos;
      cum = GeoUtils.cumulativeDistances(geom);
      stopCum = List.of(cum);
    }
    return RoutePattern(
      index: index,
      line: line,
      reversed: reversed,
      stops: stopIdx,
      shape: geom,
      shapeCum: cum,
      stopCum: stopCum,
    );
  }

  static List<double>? _project(
    List<LatLng> stops,
    List<LatLng> shape,
    List<double> cum,
  ) {
    const maxOffset = 300.0;
    final out = <double>[];
    var seg = 0;
    var last = 0.0;
    for (final s in stops) {
      var best = double.infinity;
      var bestPos = last;
      var bestSeg = seg;
      for (var i = seg; i < shape.length - 1; i++) {
        final pr = GeoUtils.projectOnSegment(s, shape[i], shape[i + 1]);
        final pos = cum[i] + (cum[i + 1] - cum[i]) * pr.t;
        if (pos + 1e-6 < last) continue;
        if (pr.distance < best) {
          best = pr.distance;
          bestPos = pos;
          bestSeg = i;
        } else if (best < 150 && pr.distance > best + 800) {
          break; // moved away from a good match; avoid jumping ahead on loops
        }
      }
      if (best > maxOffset) return null;
      out.add(bestPos);
      last = bestPos;
      seg = bestSeg;
    }
    return out;
  }

  /// Source network.
  final TransitNetwork network;

  /// Config used to build the graph (and default for routing).
  final RoutingConfig config;

  /// Stops by index.
  final List<Stop> stops;

  /// Stop id → index.
  final Map<String, int> stopIndex;

  /// Directed route patterns.
  final List<RoutePattern> patterns;

  /// For each stop: (pattern index, position in pattern).
  final List<List<(int, int)>> patternsAtStop;

  /// For each stop: walking transfers to nearby stops.
  final List<List<WalkEdge>> transfers;

  /// Spatial index of stop indices.
  final SpatialIndex<int> index;

  /// Stops within [radiusMeters] of [p] (nearest first).
  List<SpatialHit<Stop>> stopsNear(LatLng p, double radiusMeters) => [
    for (final h in index.within(p, radiusMeters))
      SpatialHit(stops[h.item], h.distance),
  ];
}
