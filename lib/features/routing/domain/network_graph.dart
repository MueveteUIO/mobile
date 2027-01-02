import 'dart:math' as math;

import 'package:latlong2/latlong.dart';

import '../../../core/geo/geo.dart';
import '../../../data/models/models.dart';
import 'street_graph.dart';
import 'walking.dart';

/// Tunable constants for graph building and routing.
class RoutingConfig {
  /// Creates a config (defaults follow `docs/ARCHITECTURE.md`).
  const RoutingConfig({
    this.maxAccessMeters = 1000,
    this.maxWalk = const Duration(minutes: 15),
    this.longWalk = const Duration(minutes: 25),
    this.fallbackAccessMeters = 2000,
    this.fallbackAccessStops = 3,
    this.maxTransferMeters = 500,
    this.sameCornerMeters = 60,
    this.walkSpeedKmh = 5,
    this.walkDetourFactor = 1.3,
    this.walkReachFactor = 1.6,
    this.maxTransfers = 3,
    this.maxResults = 6,
    this.walkOnlyMaxMeters = 2000,
    this.transferPenaltySeconds = 60,
    this.alternativeSlack = 1.5,
    this.tiringWalk = 900,
    this.easyWalk = 600,
  });

  /// Max straight-line distance origin/destination → stop (meters).
  final double maxAccessMeters;

  /// The longest walk to a bus, or from it. Nobody walks further for one.
  final Duration maxWalk;

  /// The same where there is no stop nearer, or when the rider asks to walk
  /// more. Beyond it, the place has no bus.
  final Duration longWalk;

  /// When no stop can be walked to within [maxAccessMeters] and [maxWalk], the
  /// [fallbackAccessStops] quickest ones up to this distance and [longWalk]
  /// are used instead (valleys / sparse areas).
  final double fallbackAccessMeters;

  /// How many of those far stops are used.
  final int fallbackAccessStops;

  /// Max straight-line distance of a walking transfer between stops.
  final double maxTransferMeters;

  /// Stops this near are one for the rider, who sees the buses of all of them
  /// come.
  final double sameCornerMeters;

  /// Walking speed.
  final double walkSpeedKmh;

  /// Multiplier from straight-line to street walking distance, where the
  /// streets are not known.
  final double walkDetourFactor;

  /// How much longer than the straight-line limit a walk along the streets
  /// may be. Beyond it the stop counts as out of reach: it is on the other
  /// side of a ravine or a highway.
  final double walkReachFactor;

  /// Max transfers (rides − 1).
  final int maxTransfers;

  /// Max itineraries returned.
  final int maxResults;

  /// A walk-only option is offered when origin–destination is shorter.
  final double walkOnlyMaxMeters;

  /// Up to here it is offered too, if no bus gets there sooner.
  double get quickWalkMaxMeters => walkOnlyMaxMeters * 1.5;

  /// Extra seconds added to every walking transfer (orientation, stairs).
  final int transferPenaltySeconds;

  /// Non-Pareto alternatives are added if their duration is within this
  /// factor (+10 min) of the fastest option, to show variety (e.g. Metro vs
  /// Trole). Set to 0 to return the strict Pareto set only.
  final double alternativeSlack;

  /// From this [Walk.effort] on, a hill to or from a stop is worth a look for
  /// another way, one that walks no more than [easyWalk] at either end.
  final double tiringWalk, easyWalk;

  /// The same, but walking up to [longWalk]: for the rider who asks for it,
  /// when none of the near stops has service.
  RoutingConfig get walkingFurther => RoutingConfig(
    maxAccessMeters: math.max(maxAccessMeters, fallbackAccessMeters),
    maxWalk: longWalk,
    longWalk: longWalk,
    fallbackAccessMeters: fallbackAccessMeters,
    fallbackAccessStops: fallbackAccessStops,
    maxTransferMeters: maxTransferMeters,
    sameCornerMeters: sameCornerMeters,
    walkSpeedKmh: walkSpeedKmh,
    walkDetourFactor: walkDetourFactor,
    walkReachFactor: walkReachFactor,
    maxTransfers: maxTransfers,
    maxResults: maxResults,
    walkOnlyMaxMeters: walkOnlyMaxMeters,
    transferPenaltySeconds: transferPenaltySeconds,
    alternativeSlack: alternativeSlack,
    tiringWalk: tiringWalk,
    easyWalk: easyWalk,
  );

  /// How riders walk.
  WalkPace get walkPace => WalkPace(flatKmh: walkSpeedKmh);

  /// Walks where the streets are not known.
  StraightWalks get straightWalks =>
      StraightWalks(pace: walkPace, detour: walkDetourFactor);

  /// Walks along [streets], or in a straight line without them.
  WalkRouter walksOn(StreetGraph? streets) => streets == null
      ? straightWalks
      : StreetWalks(streets, pace: walkPace, straight: straightWalks);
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
    this.zones,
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

  /// Fare zone at each stop position, on a line with [TransitLine.sections].
  final List<int>? zones;

  /// Seconds from the first stop at each stop position.
  final List<double> cumSeconds;

  /// Ride seconds between positions [from] < [to].
  double rideSeconds(int from, int to) => cumSeconds[to] - cumSeconds[from];

  /// Ride seconds to position [to] from [along] metres into the shape.
  double secondsTo(int to, {required double along}) =>
      (stopCum[to] - along) / (line.avgSpeedKmh / 3.6);

  /// Ride meters between positions.
  double rideMeters(int from, int to) => stopCum[to] - stopCum[from];

  /// Sub-polyline of the shape between stop positions [from] and [to].
  List<LatLng> pathBetween(int from, int to) => pathFrom(stopCum[from], to);

  /// The rest of the way to the stop position [to], [along] metres into the
  /// shape.
  List<LatLng> pathFrom(double along, int to) {
    final a = along, b = stopCum[to];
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

/// The walking transfers between stops at [positions], along [walks]. Apart
/// from [NetworkGraph.build] so that it can run off the UI thread.
List<List<WalkEdge>> walkingTransfers(
  List<LatLng> positions,
  WalkRouter walks,
  RoutingConfig config,
) {
  final near = SpatialIndex<int>(
    List.generate(positions.length, (i) => i),
    (i) => positions[i],
    cellSizeMeters: 500,
  );
  return List.generate(positions.length, (i) {
    final from = walks.from(
      positions[i],
      reach: config.maxTransferMeters * config.walkReachFactor,
    );
    return <WalkEdge>[
      for (final hit in near.within(positions[i], config.maxTransferMeters))
        if (hit.item != i)
          if (from.walk(positions[hit.item]) case final walk?)
            (
              to: hit.item,
              seconds: walk.seconds.round() + config.transferPenaltySeconds,
              meters: walk.meters,
            ),
    ];
  });
}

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
    required this.walks,
    required this.index,
  });

  /// Builds the graph. O(stops × neighbours + Σ shape points).
  ///
  /// With [streets], walks follow them; [transfers] are then the ones of
  /// [walkingTransfers], worked out here when not given.
  factory NetworkGraph.build(
    TransitNetwork network, {
    RoutingConfig config = const RoutingConfig(),
    StreetGraph? streets,
    List<List<WalkEdge>>? transfers,
    Set<(String?, String)> refused = const {},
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
      List<int>? zones,
    ) {
      if (idx.length < 2) return;
      final pattern = _buildPattern(
        index: patterns.length,
        line: line,
        stopIdx: idx,
        stopPos: [for (final i in idx) stops[i].position],
        shape: shape,
        reversed: rev,
        zones: zones,
      );
      patterns.add(pattern);
      for (var p = 0; p < idx.length; p++) {
        patternsAtStop[idx[p]].add((pattern.index, p));
      }
    }

    for (final line in network.lines) {
      if (line.runsBeforeDawnOnly) continue;
      for (final back in [false, if (!line.oneWay) true]) {
        final zones = line.sections?.zonesOf(back: back);
        final idx = <int>[], charged = <int>[];
        for (final (i, id) in line.stopIdsOf(back: back).indexed) {
          final stop = stopIndex[id];
          if (stop == null ||
              refused.contains((line.id, id)) ||
              refused.contains((null, id))) {
            continue;
          }
          idx.add(stop);
          if (zones != null && i < zones.length) charged.add(zones[i]);
        }
        final shape = line.shapeOf(back: back);
        addPattern(
          line,
          idx,
          shape.length >= 2 ? shape : [for (final i in idx) stops[i].position],
          back,
          charged,
        );
      }
    }

    final spatial = SpatialIndex<int>(
      List.generate(stops.length, (i) => i),
      (i) => stops[i].position,
      cellSizeMeters: 500,
    );
    final walks = config.walksOn(streets);

    return NetworkGraph._(
      network: network,
      config: config,
      stops: stops,
      stopIndex: stopIndex,
      patterns: patterns,
      patternsAtStop: patternsAtStop,
      transfers: _worthWalking(
        transfers ??
            walkingTransfers(
              [for (final s in stops) s.position],
              walks,
              config,
            ),
        stops,
        patterns,
        patternsAtStop,
        config,
      ),
      walks: walks,
      index: spatial,
    );
  }

  /// Of [all] the walks between stops, those to the nearest place to board some
  /// line: nobody walks past a stop to wait for the same bus at the next one.
  /// Also the ones to the same corner, where one sees all the buses come.
  static List<List<WalkEdge>> _worthWalking(
    List<List<WalkEdge>> all,
    List<Stop> stops,
    List<RoutePattern> patterns,
    List<List<(int, int)>> patternsAtStop,
    RoutingConfig config,
  ) {
    Iterable<int> boards(int stop) => [
      for (final (p, pos) in patternsAtStop[stop])
        if (pos < patterns[p].stops.length - 1) p,
    ];
    return [
      for (var s = 0; s < all.length; s++)
        () {
          final nearest = {for (final p in boards(s)) p: 0};
          for (final e in all[s]) {
            for (final p in boards(e.to)) {
              if (e.seconds < (nearest[p] ?? e.seconds + 1)) {
                nearest[p] = e.seconds;
              }
            }
          }
          return [
            for (final e in all[s])
              if (boards(e.to).any((p) => nearest[p] == e.seconds) ||
                  GeoUtils.haversine(stops[s].position, stops[e.to].position) <=
                      config.sameCornerMeters)
                e,
          ];
        }(),
    ];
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
    required List<int>? zones,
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
      zones: zones?.length == stopIdx.length ? zones : null,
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

  /// For each stop: the walks to other stops that are worth it.
  final List<List<WalkEdge>> transfers;

  /// Finds the walks to, from and between stops.
  final WalkRouter walks;

  /// Spatial index of stop indices.
  final SpatialIndex<int> index;

  /// The stops to walk to from [p] ([arriving]: to walk from, to [p]) and
  /// the walk to each.
  ({Walks walks, Map<int, Walk> stops}) accessStops(
    LatLng p, {
    bool arriving = false,
    RoutingConfig? config,
  }) {
    final limits = config ?? this.config;
    ({Walks walks, Map<int, Walk> stops}) reach(
      List<SpatialHit<int>> hits,
      double straight,
      Duration longest,
    ) {
      final reach = math.min(
        straight * limits.walkReachFactor,
        // Downhill one walks a little faster than on the flat.
        limits.walkPace.flatMs * longest.inSeconds * 1.2,
      );
      final found = arriving
          ? walks.into(p, reach: reach)
          : walks.from(p, reach: reach);
      return (
        walks: found,
        stops: {
          for (final h in hits)
            if (found.walk(stops[h.item].position) case final walk?
                when walk.seconds <= longest.inSeconds)
              h.item: walk,
        },
      );
    }

    final near = reach(
      index.within(p, limits.maxAccessMeters),
      limits.maxAccessMeters,
      limits.maxWalk,
    );
    if (near.stops.isNotEmpty) return near;
    // More than are kept: the nearest ones may be across a ravine.
    final far = reach(
      index.nearest(
        p,
        k: 4 * limits.fallbackAccessStops,
        maxRadiusMeters: limits.fallbackAccessMeters,
      ),
      limits.fallbackAccessMeters,
      limits.longWalk + _across,
    );
    final quickest = far.stops.entries.toList()
      ..sort((a, b) => a.value.seconds.compareTo(b.value.seconds));
    final first = quickest.firstOrNull?.value.seconds ?? double.infinity;
    if (first > limits.longWalk.inSeconds) {
      return (walks: far.walks, stops: const {});
    }
    // And the stop across the street from the nearest, or the only way out
    // would be a bus the wrong way.
    return (
      walks: far.walks,
      stops: {
        for (final (i, MapEntry(key: stop, value: walk)) in quickest.indexed)
          if (walk.seconds <= first + _across.inSeconds ||
              i < limits.fallbackAccessStops &&
                  walk.seconds <= limits.longWalk.inSeconds)
            stop: walk,
      },
    );
  }

  /// From a stop to the one of the other direction.
  static const _across = Duration(minutes: 2);

  /// The walk from stop [from] to stop [to], also when it is none of the
  /// [transfers]: those to the corner of one that is.
  WalkEdge walkBetween(int from, int to) {
    for (final e in transfers[from]) {
      if (e.to == to) return e;
    }
    final a = stops[from].position, b = stops[to].position;
    final straight = GeoUtils.haversine(a, b);
    final walk = walks
        .from(a, reach: straight * config.walkReachFactor)
        .walk(b);
    final meters = walk?.meters ?? straight * config.walkReachFactor;
    return (
      to: to,
      seconds:
          (walk?.seconds ?? meters / config.walkPace.flatMs).round() +
          config.transferPenaltySeconds,
      meters: meters,
    );
  }

  /// Stops within [radiusMeters] of [p] (nearest first).
  List<SpatialHit<Stop>> stopsNear(LatLng p, double radiusMeters) => [
    for (final h in index.within(p, radiusMeters))
      SpatialHit(stops[h.item], h.distance),
  ];
}
