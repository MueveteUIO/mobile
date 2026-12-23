import 'dart:math' as math;

import 'package:latlong2/latlong.dart';

import '../../../core/geo/geo.dart';
import '../../../data/models/models.dart';
import 'fare_policy.dart';
import 'itinerary.dart';
import 'network_graph.dart';
import 'service_times.dart';
import 'walking.dart';

/// Multicriteria public-transport trip planner (see `docs/CALCULO.md`).
abstract class RoutePlanner {
  /// Plans trips from [origin] to [destination] leaving at [departAt]
  /// (default: now). Returns a deduplicated set of Pareto-optimal options
  /// (transfers, cost, duration) sorted by [criterion]; empty if none.
  /// Lines in [avoid] are not used: the rider knows they are not running.
  Future<List<Itinerary>> plan({
    required LatLng origin,
    required LatLng destination,
    DateTime? departAt,
    RouteCriterion criterion = RouteCriterion.fastest,
    bool reducedFare = false,
    Set<String> avoid = const {},
  });
}

/// Sorts [items] in place by [criterion] (ties: duration, transfers, cost).
void sortItineraries(List<Itinerary> items, RouteCriterion criterion) {
  int byDuration(Itinerary a, Itinerary b) => a.duration.compareTo(b.duration);
  int byCost(Itinerary a, Itinerary b) =>
      (a.cost * 100).round().compareTo((b.cost * 100).round());
  int byTransfers(Itinerary a, Itinerary b) =>
      a.transfers.compareTo(b.transfers);
  final order = switch (criterion) {
    RouteCriterion.fastest => [byDuration, byTransfers, byCost],
    RouteCriterion.cheapest => [byCost, byDuration, byTransfers],
    RouteCriterion.fewestTransfers => [byTransfers, byDuration, byCost],
  };
  items.sort((a, b) {
    for (final cmp in order) {
      final c = cmp(a, b);
      if (c != 0) return c;
    }
    return a.walkMeters.compareTo(b.walkMeters);
  });
}

enum _Kind { access, ride, walk }

/// A label (partial journey) at a stop.
class _Label {
  _Label({
    required this.kind,
    required this.stop,
    required this.time,
    required this.cost,
    required this.group,
    required this.paid,
    required this.rides,
    required this.parent,
    this.lineId,
    this.pattern = -1,
    this.boardPos = -1,
    this.alightPos = -1,
    this.wait = 0,
    this.legCost = 0,
    this.walkMeters = 0,
  });

  final _Kind kind;
  final int stop;
  final int time; // seconds since departure
  final double cost;
  final int group; // integration group (−1 none)
  final double paid; // paid inside current group
  final int rides;
  final _Label? parent;
  final String? lineId;
  final int pattern;
  final int boardPos;
  final int alightPos;
  final int wait;
  final double legCost;
  final double walkMeters;

  bool dominates(_Label o) =>
      time <= o.time &&
      cost <= o.cost + 1e-9 &&
      (o.group < 0 || (group == o.group && paid >= o.paid - 1e-9));
}

/// A passenger on board a pattern (route bag entry).
class _Ride {
  _Ride(
    this.from,
    this.boardPos,
    this.wait,
    this.key,
    this.cost,
    this.group,
    this.paid,
    this.legCost,
  );

  final _Label from;
  final int boardPos;
  final int wait;
  final double key; // time at pattern position 0 (position-invariant)
  final double cost;
  final int group;
  final double paid;
  final double legCost;

  bool dominates(_Ride o) =>
      key <= o.key + 1e-6 &&
      cost <= o.cost + 1e-9 &&
      (o.group < 0 || (group == o.group && paid >= o.paid - 1e-9));

  /// [dominates] on a line that charges by the stretch: this ride has to be
  /// as cheap wherever the rider gets off, not only as cheap so far.
  bool dominatesAhead(
    _Ride o,
    List<int> zones,
    double Function(int from, int to) price,
  ) {
    if (key > o.key + 1e-6) return false;
    final mine = zones[boardPos], other = zones[o.boardPos];
    for (var i = math.max(boardPos, o.boardPos) + 1; i < zones.length; i++) {
      final z = zones[i];
      if (cost + price(mine, z) > o.cost + price(other, z) + 1e-9) return false;
    }
    return true;
  }
}

/// Inserts [l] into [bag] if not dominated by [bag] nor [best]; removes the
/// labels it dominates from [bag]. Returns whether it was inserted.
bool _insert(List<_Label> bag, List<_Label>? best, _Label l) {
  if (best != null) {
    for (final b in best) {
      if (b.dominates(l)) return false;
    }
  }
  for (final b in bag) {
    if (b.dominates(l)) return false;
  }
  bag.removeWhere(l.dominates);
  bag.add(l);
  return true;
}

/// Round-based multicriteria (McRAPTOR-like) planner over a frequency-based
/// network: waits and running times come from [times], lines are only boarded
/// inside their schedule, fares follow a [FarePolicy].
class RaptorRoutePlanner implements RoutePlanner {
  /// Creates a planner over a prebuilt [graph].
  RaptorRoutePlanner(
    this.graph, {
    FarePolicy? farePolicy,
    RoutingConfig? config,
    this.times = const TimetableTimes(),
  }) : farePolicy = farePolicy ?? FarePolicy.fromFares(graph.network.fares),
       config = config ?? graph.config;

  /// Convenience: builds the graph from [network].
  factory RaptorRoutePlanner.fromNetwork(
    TransitNetwork network, {
    FarePolicy? farePolicy,
    RoutingConfig config = const RoutingConfig(),
  }) => RaptorRoutePlanner(
    NetworkGraph.build(network, config: config),
    farePolicy: farePolicy,
    config: config,
  );

  /// Routing graph.
  final NetworkGraph graph;

  /// Expected waits and running times.
  final ServiceTimes times;

  /// Fare rules.
  final FarePolicy farePolicy;

  /// Routing parameters.
  final RoutingConfig config;

  /// How [pattern] charges by the stretch on the day of [at]; null when it
  /// charges the fare of its mode.
  ({List<int> zones, double Function(int from, int to) price})? _sectionsOf(
    RoutePattern pattern,
    DateTime at, {
    required bool reducedFare,
  }) {
    final sections = pattern.line.sections, zones = pattern.zones;
    if (sections == null || zones == null || !sections.appliesOn(at)) {
      return null;
    }
    return (
      zones: zones,
      price: (a, b) => sections.price(a, b, reducedFare: reducedFare),
    );
  }

  /// What the ride costs on its own, without integration.
  double _fareOfRide(
    RoutePattern pattern,
    int board,
    int alight,
    DateTime at, {
    required bool reducedFare,
  }) {
    final s = _sectionsOf(pattern, at, reducedFare: reducedFare);
    return s != null
        ? s.price(s.zones[board], s.zones[alight])
        : (graph.network.fareFor(pattern.line.mode, at: at) ??
                  farePolicy.defaultFare)
              .price(reducedFare: reducedFare);
  }

  /// Lines of the same mode as [ridden] that also take the rider from near
  /// the position [boardPos] (within 400 m, the next corner's stop) to the
  /// one at [alightPos], for no more money.
  List<TransitLine> _alternatives(
    RoutePattern ridden,
    int boardPos,
    int alightPos,
    DateTime at, {
    required bool reducedFare,
    double within = 400,
    Set<String> avoid = const {},
  }) {
    final stops = graph.network.stops;
    final from = stops[ridden.stops[boardPos]].position;
    final alight = ridden.stops[alightPos];
    double fareOf(RoutePattern p, int board, int alight) =>
        _fareOfRide(p, board, alight, at, reducedFare: reducedFare);
    final budget = fareOf(ridden, boardPos, alightPos) + 1e-9;
    final seen = <String>{ridden.line.id, ...avoid};
    final out = <TransitLine>[];
    for (final (pi, pos) in graph.patternsAtStop[alight]) {
      final p = graph.patterns[pi];
      if (p.line.mode != ridden.line.mode || seen.contains(p.line.id)) continue;
      for (var i = 0; i < pos; i++) {
        if (GeoUtils.haversine(stops[p.stops[i]].position, from) <= within &&
            fareOf(p, i, pos) <= budget) {
          seen.add(p.line.id);
          out.add(p.line);
          break;
        }
      }
    }
    return out;
  }

  @override
  Future<List<Itinerary>> plan({
    required LatLng origin,
    required LatLng destination,
    DateTime? departAt,
    RouteCriterion criterion = RouteCriterion.fastest,
    bool reducedFare = false,
    Set<String> avoid = const {},
  }) async => planSync(
    origin: origin,
    destination: destination,
    departAt: departAt,
    criterion: criterion,
    reducedFare: reducedFare,
    avoid: avoid,
  );

  /// The stops around [p] and the walk to each, given how to find walks up to
  /// some metres ([WalkRouter.from] or [WalkRouter.into] of [p]).
  ({Walks walks, Map<int, Walk> stops}) _accessStops(
    LatLng p,
    Walks Function(LatLng p, {required double reach}) find,
  ) {
    ({Walks walks, Map<int, Walk> stops}) reach(
      List<SpatialHit<int>> hits,
      double straight,
    ) {
      final walks = find(p, reach: straight * config.walkReachFactor);
      return (
        walks: walks,
        stops: {
          for (final h in hits)
            h.item: ?walks.walk(graph.stops[h.item].position),
        },
      );
    }

    final near = reach(
      graph.index.within(p, config.maxAccessMeters),
      config.maxAccessMeters,
    );
    if (near.stops.isNotEmpty) return near;
    // More than are kept: the nearest ones may be across a ravine.
    final far = reach(
      graph.index.nearest(
        p,
        k: 4 * config.fallbackAccessStops,
        maxRadiusMeters: config.fallbackAccessMeters,
      ),
      config.fallbackAccessMeters,
    );
    final quickest = far.stops.entries.toList()
      ..sort((a, b) => a.value.seconds.compareTo(b.value.seconds));
    return (
      walks: far.walks,
      stops: Map.fromEntries(quickest.take(config.fallbackAccessStops)),
    );
  }

  /// Synchronous version of [plan] (used by tests and benchmarks).
  List<Itinerary> planSync({
    required LatLng origin,
    required LatLng destination,
    DateTime? departAt,
    RouteCriterion criterion = RouteCriterion.fastest,
    bool reducedFare = false,
    Set<String> avoid = const {},
  }) {
    final depart = departAt ?? DateTime.now();
    final n = graph.stops.length;
    final rounds = config.maxTransfers + 1;
    final journeys = <_Label>[];
    final access = _accessStops(origin, graph.walks.from);
    final egress = _accessStops(destination, graph.walks.into);
    final best = List<List<_Label>?>.filled(n, null);
    var bag = <int, List<_Label>>{};
    var marked = <int>{};
    var bestArrival = double.infinity;
    final direct = GeoUtils.haversine(origin, destination);

    // Upper bound on useful arrival times (prunes hopeless labels).
    bool tooLate(num t) => t > math.min(4 * 3600, bestArrival * 2 + 900);

    // Round 0: walk to access stops.
    for (final MapEntry(key: stop, value: walk) in access.stops.entries) {
      final l = _Label(
        kind: _Kind.access,
        stop: stop,
        time: walk.seconds.round(),
        cost: 0,
        group: -1,
        paid: 0,
        rides: 0,
        parent: null,
        walkMeters: walk.meters,
      );
      final b = bag[stop] ??= [];
      if (_insert(b, best[stop], l)) {
        (best[stop] ??= []).add(l);
        marked.add(stop);
      }
    }

    for (var k = 1; k <= rounds && marked.isNotEmpty; k++) {
      final prev = bag;
      final current = <int, List<_Label>>{};
      final improved = <int>{};

      bool add(_Label l) {
        if (tooLate(l.time)) return false;
        final b = current[l.stop] ??= [];
        if (!_insert(b, best[l.stop], l)) return false;
        final bb = best[l.stop] ??= [];
        bb.removeWhere(l.dominates);
        bb.add(l);
        return true;
      }

      // Patterns to scan, from the earliest marked position.
      final queue = <int, int>{};
      for (final s in marked) {
        for (final (p, pos) in graph.patternsAtStop[s]) {
          if (avoid.contains(graph.patterns[p].line.id)) continue;
          final cur = queue[p];
          if (cur == null || pos < cur) queue[p] = pos;
        }
      }

      for (final MapEntry(key: pi, value: start) in queue.entries) {
        final pattern = graph.patterns[pi];
        final line = pattern.line;
        final fare = graph.network.fareFor(line.mode, at: depart);
        final sections = _sectionsOf(pattern, depart, reducedFare: reducedFare);
        final pace = times.rideFactor(line, depart);
        final routeBag = <_Ride>[];
        for (var pos = start; pos < pattern.stops.length; pos++) {
          final s = pattern.stops[pos];
          // 1) Alight.
          if (routeBag.isNotEmpty) {
            for (final r in routeBag) {
              if (r.boardPos >= pos) continue;
              final arrival = (r.key + pattern.cumSeconds[pos] * pace).round();
              // Where the bus charges by the stretch, only now is it known.
              final stretch = sections?.price(
                sections.zones[r.boardPos],
                sections.zones[pos],
              );
              final l = _Label(
                kind: _Kind.ride,
                stop: s,
                time: arrival,
                cost: r.cost + (stretch ?? 0),
                group: r.group,
                paid: r.paid,
                rides: k,
                parent: r.from,
                lineId: line.id,
                pattern: pi,
                boardPos: r.boardPos,
                alightPos: pos,
                wait: r.wait,
                legCost: stretch ?? r.legCost,
              );
              if (add(l)) improved.add(s);
            }
          }
          // 2) Board.
          if (pos == pattern.stops.length - 1) continue;
          final labels = prev[s];
          if (labels == null) continue;
          for (final l in labels) {
            if (l.lineId == line.id) continue;
            final at = depart.add(Duration(seconds: l.time));
            if (!line.isOperating(at)) continue;
            final wait = times.waitSeconds(line, at).round();
            final f = sections != null
                ? (cost: 0.0, group: -1, paidInGroup: 0.0)
                : farePolicy.board(
                    mode: line.mode,
                    fare: fare,
                    reducedFare: reducedFare,
                    currentGroup: l.group,
                    paidInGroup: l.paid,
                  );
            final ride = _Ride(
              l,
              pos,
              wait,
              l.time + wait - pattern.cumSeconds[pos] * pace,
              l.cost + f.cost,
              f.group,
              f.paidInGroup,
              f.cost,
            );
            bool beats(_Ride a, _Ride b) => sections == null
                ? a.dominates(b)
                : a.dominatesAhead(b, sections.zones, sections.price);
            if (routeBag.any((r) => beats(r, ride))) continue;
            routeBag
              ..removeWhere((r) => beats(ride, r))
              ..add(ride);
          }
        }
      }

      // Walking transfers from stops reached by a ride in this round.
      final walked = <int>{};
      for (final s in improved) {
        final rideLabels = [
          for (final l in current[s] ?? const <_Label>[])
            if (l.kind == _Kind.ride) l,
        ];
        if (rideLabels.isEmpty) continue;
        for (final e in graph.transfers[s]) {
          for (final l in rideLabels) {
            final keep = e.meters <= farePolicy.maxIntegrationWalkMeters;
            final w = _Label(
              kind: _Kind.walk,
              stop: e.to,
              time: l.time + e.seconds,
              cost: l.cost,
              group: keep ? l.group : -1,
              paid: keep ? l.paid : 0,
              rides: k,
              parent: l,
              lineId: l.lineId,
              walkMeters: e.meters,
            );
            if (add(w)) walked.add(e.to);
          }
        }
      }

      // Egress. Walk labels count too: a ride may end at a stop outside the
      // egress radius and reach the destination via a short walk to a stop
      // inside it (or a walk label may have dominated the ride label there).
      for (final s in {...improved, ...walked}) {
        final walk = egress.stops[s];
        if (walk == null) continue;
        for (final l in current[s] ?? const <_Label>[]) {
          if (l.kind == _Kind.access) continue;
          journeys.add(l);
          final total = l.time + walk.seconds.round();
          if (total < bestArrival) bestArrival = total.toDouble();
        }
      }

      bag = current;
      marked = {...improved, ...walked};
    }

    final itineraries = <Itinerary>[
      for (final j in journeys)
        _build(
          j,
          origin,
          destination,
          egress.stops[j.stop]!,
          depart,
          avoid,
          reducedFare: reducedFare,
        ),
      if (direct <= config.walkOnlyMaxMeters)
        ?_walkOnly(origin, destination, depart),
    ];
    return [
      for (final it in _select(itineraries, criterion))
        _alongStreets(it, access.walks, egress.walks),
    ];
  }

  List<Itinerary> _select(List<Itinerary> all, RouteCriterion criterion) {
    if (all.isEmpty) return all;
    // Deduplicate by line sequence, keeping the best by criterion.
    final sorted = List.of(all);
    sortItineraries(sorted, criterion);
    final unique = <String, Itinerary>{};
    for (final it in sorted) {
      unique.putIfAbsent(it.signature, () => it);
    }
    final candidates = unique.values.toList();
    final pareto = [
      for (final a in candidates)
        if (!candidates.any((b) => !identical(a, b) && b.dominates(a))) a,
    ];
    final result = [...pareto];
    // An option that loses on time, money and transfers is only worth showing
    // as a plan B: it must not depend on a line of what beats it.
    if (config.alternativeSlack > 0 && result.length < config.maxResults) {
      final fastest = candidates
          .map((e) => e.duration.inSeconds)
          .reduce(math.min);
      final limit = fastest * config.alternativeSlack + 600;
      for (final it in candidates) {
        if (result.length >= config.maxResults) break;
        if (result.contains(it) || it.duration.inSeconds > limit) continue;
        if (result.any((r) => r.dominates(it) && r.sharesLineWith(it))) {
          continue;
        }
        result.add(it);
      }
    }
    sortItineraries(result, criterion);
    return result.take(config.maxResults).toList();
  }

  Stop _point(String id, String name, LatLng p) =>
      Stop(id: id, name: name, position: p);

  /// Null when the streets do not lead there within reach.
  Itinerary? _walkOnly(LatLng origin, LatLng destination, DateTime depart) {
    final walks = graph.walks.from(
      origin,
      reach: config.walkOnlyMaxMeters * config.walkReachFactor,
    );
    final walk = walks.walk(destination);
    if (walk == null) return null;
    final leg = Leg(
      type: LegType.walk,
      from: _point('origin', 'Origen', origin),
      to: _point('destination', 'Destino', destination),
      path: walks.path(destination),
      duration: Duration(seconds: walk.seconds.round()),
      startTime: depart,
      distanceMeters: walk.meters,
      climbMeters: walk.climb,
    );
    return Itinerary(
      legs: [leg],
      duration: leg.duration,
      cost: 0,
      transfers: 0,
      walkMeters: leg.distanceMeters,
      departAt: depart,
    );
  }

  /// [it] with the streets of its walks. Left for the end because only the
  /// chosen options need them.
  Itinerary _alongStreets(Itinerary it, Walks access, Walks egress) {
    if (it.isWalkOnly) return it;

    // A walk goes through the stops of its path, one at a time.
    Leg traced(Leg leg) {
      final path = <LatLng>[];
      var climb = 0.0;
      for (var i = 0; i + 1 < leg.path.length; i++) {
        final a = leg.path[i], b = leg.path[i + 1];
        final starts = leg.from.id == 'origin' && i == 0;
        final ends = leg.to.id == 'destination' && i + 2 == leg.path.length;
        final walks = starts
            ? access
            : ends
            ? egress
            : graph.walks.from(
                a,
                reach: config.maxTransferMeters * config.walkReachFactor,
              );
        final other = ends && !starts ? a : b;
        path.addAll(walks.path(other).skip(path.isEmpty ? 0 : 1));
        climb += walks.walk(other)?.climb ?? 0;
      }
      return leg.copyWith(path: path, climbMeters: climb);
    }

    return Itinerary(
      legs: [
        for (final leg in it.legs) leg.type == LegType.walk ? traced(leg) : leg,
      ],
      duration: it.duration,
      cost: it.cost,
      transfers: it.transfers,
      walkMeters: it.walkMeters,
      departAt: it.departAt,
    );
  }

  Itinerary _build(
    _Label last,
    LatLng origin,
    LatLng destination,
    Walk egress,
    DateTime depart,
    Set<String> avoid, {
    required bool reducedFare,
  }) {
    final chain = <_Label>[];
    for (_Label? l = last; l != null; l = l.parent) {
      chain.add(l);
    }
    final labels = chain.reversed.toList();
    final legs = <Leg>[];
    final originStop = _point('origin', 'Origen', origin);
    final stops = graph.stops;
    var walk = 0.0;
    var saved = 0; // seconds of wait won by taking whichever bus comes first
    for (final l in labels) {
      final prevTime = l.parent?.time ?? 0;
      final start = depart.add(Duration(seconds: prevTime - saved));
      switch (l.kind) {
        case _Kind.access:
          walk += l.walkMeters;
          legs.add(
            Leg(
              type: LegType.walk,
              from: originStop,
              to: stops[l.stop],
              path: [origin, stops[l.stop].position],
              duration: Duration(seconds: l.time),
              startTime: depart,
              distanceMeters: l.walkMeters,
            ),
          );
        case _Kind.walk:
          walk += l.walkMeters;
          final from = stops[l.parent!.stop];
          legs.add(
            Leg(
              type: LegType.walk,
              from: from,
              to: stops[l.stop],
              path: [from.position, stops[l.stop].position],
              duration: Duration(seconds: l.time - prevTime),
              startTime: start,
              distanceMeters: l.walkMeters,
            ),
          );
        case _Kind.ride:
          final p = graph.patterns[l.pattern];
          final wait = combinedWait([
            for (final line in [
              p.line,
              ..._alternatives(
                p,
                l.boardPos,
                l.alightPos,
                depart,
                reducedFare: reducedFare,
                within: 60, // the same stop: the rider sees them all come
                avoid: avoid,
              ),
            ])
              times.waitSeconds(line, start),
          ]).round();
          final gain = math.max(0, l.wait - wait);
          saved += gain;
          legs.add(
            Leg(
              type: LegType.ride,
              line: p.line,
              from: stops[p.stops[l.boardPos]],
              to: stops[p.stops[l.alightPos]],
              intermediate: [
                for (var i = l.boardPos + 1; i < l.alightPos; i++)
                  stops[p.stops[i]],
              ],
              path: p.pathBetween(l.boardPos, l.alightPos),
              duration: Duration(seconds: l.time - prevTime - gain),
              wait: Duration(seconds: l.wait - gain),
              startTime: start,
              distanceMeters: p.rideMeters(l.boardPos, l.alightPos),
              cost: l.legCost,
              towards:
                  p.line.headingOf(back: p.reversed) ??
                  stops[p.stops.last].name,
              alternatives: _alternatives(
                p,
                l.boardPos,
                l.alightPos,
                depart,
                reducedFare: reducedFare,
                avoid: avoid,
              ),
            ),
          );
      }
    }
    final egressSecs = egress.seconds.round();
    final egressMeters = egress.meters;
    walk += egressMeters;
    final lastStop = stops[last.stop];
    // A journey ending with a walking transfer is merged with the egress walk
    // so the itinerary shows a single walk to the destination.
    final prevWalk = legs.length > 1 && legs.last.type == LegType.walk
        ? legs.removeLast()
        : null;
    legs.add(
      Leg(
        type: LegType.walk,
        from: prevWalk?.from ?? lastStop,
        to: _point('destination', 'Destino', destination),
        path: [
          ...?prevWalk?.path,
          if (prevWalk == null) lastStop.position,
          destination,
        ],
        duration:
            Duration(seconds: egressSecs) +
            (prevWalk?.duration ?? Duration.zero),
        startTime:
            prevWalk?.startTime ??
            depart.add(Duration(seconds: last.time - saved)),
        distanceMeters: egressMeters + (prevWalk?.distanceMeters ?? 0),
      ),
    );
    return Itinerary(
      legs: legs,
      duration: Duration(seconds: last.time - saved + egressSecs),
      cost: double.parse(last.cost.toStringAsFixed(2)),
      transfers: math.max(0, last.rides - 1),
      walkMeters: walk,
      departAt: depart,
    );
  }
}
