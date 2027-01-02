import 'dart:math' as math;

import 'package:latlong2/latlong.dart';

import '../../../core/geo/geo.dart';
import '../../../data/models/models.dart';
import 'aboard.dart';
import 'fare_policy.dart';
import 'itinerary.dart';
import 'network_graph.dart';
import 'service_times.dart';
import 'soonest_rides.dart';
import 'walk_steps.dart';
import 'walking.dart';

/// Multicriteria public-transport trip planner (see `docs/CALCULO.md`).
abstract class RoutePlanner {
  /// Plans trips from [origin] to [destination] leaving at [departAt].
  /// Returns a deduplicated set of Pareto-optimal options
  /// (transfers, cost, duration) sorted by [criterion]; empty if none.
  /// Lines in [avoid] are not used: the rider knows they are not running.
  /// With [aboard], [origin] is a place on the way of that bus, and every
  /// option begins on it. With [further] the rider accepts to walk up to
  /// [RoutingConfig.longWalk] to a bus, and not only [RoutingConfig.maxWalk].
  Future<List<Itinerary>> plan({
    required LatLng origin,
    required LatLng destination,
    required DateTime departAt,
    RouteCriterion criterion = RouteCriterion.fastest,
    bool reducedFare = false,
    Set<String> avoid = const {},
    Aboard? aboard,
    bool further = false,
  });
}

/// Sorts [items] in place by [criterion] (ties: duration, transfers, cost).
/// Two trips of the same minutes, as they are shown, last the same: nobody
/// changes buses or pays more for twenty seconds. With [exact] the seconds
/// count, and nothing goes before what beats it.
void sortItineraries(
  List<Itinerary> items,
  RouteCriterion criterion, {
  bool exact = false,
}) {
  int minutes(Itinerary i) =>
      exact ? i.duration.inSeconds : (i.duration.inSeconds / 60).round();
  int byDuration(Itinerary a, Itinerary b) => minutes(a).compareTo(minutes(b));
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
    final walk = a.walkMeters.compareTo(b.walkMeters);
    return walk != 0 ? walk : a.duration.compareTo(b.duration);
  });
}

enum _Kind { access, aboard, ride, walk }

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
    this.climb = 0,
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
  final double climb; // metres up on foot

  bool dominates(_Label o) => beats(o.time, o.cost, o.group, o.paid);

  /// [dominates], before making a label of the other.
  bool beats(int time, double cost, int group, double paid) =>
      this.time <= time &&
      this.cost <= cost + 1e-9 &&
      (group < 0 || (this.group == group && this.paid >= paid - 1e-9));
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
    final first = math.max(boardPos, o.boardPos) + 1;
    for (var i = first; i < zones.length; i++) {
      final z = zones[i];
      if (i > first && z == zones[i - 1]) continue;
      if (cost + price(mine, z) > o.cost + price(other, z) + 1e-9) return false;
    }
    return true;
  }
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

  /// Metres per second in a straight line that no trip reaches: 50 km/h.
  static const _crow = 50 / 3.6;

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

  /// The lines to take, whichever comes first, instead of waiting at [at] for
  /// [ridden] alone, and the wait to count on before its ride.
  ///
  /// They are of the same mode, run at that time, cost no more and go from
  /// near the position [boardPos] ([within] metres, the next corner's stop)
  /// to the one at [alightPos] without a detour that eats the wait saved.
  ({List<TransitLine> others, double wait}) _whicheverFirst(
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
    ({TransitLine line, double wait, double ride}) offer(
      RoutePattern p,
      int board,
      int alight,
    ) => (
      line: p.line,
      wait: times.waitSeconds(p.line, at),
      ride: p.rideSeconds(board, alight) * times.rideFactor(p.line, at),
    );
    final offers = {ridden.line.id: offer(ridden, boardPos, alightPos)};
    for (final (pi, pos) in graph.patternsAtStop[alight]) {
      final p = graph.patterns[pi];
      final id = p.line.id;
      if (p.line.mode != ridden.line.mode ||
          offers.containsKey(id) ||
          avoid.contains(id) ||
          // A bus that may not run does not shorten the wait for one that does.
          p.line.isWeak && !ridden.line.isWeak ||
          !p.line.isOperating(at)) {
        continue;
      }
      for (var i = pos - 1; i >= 0; i--) {
        if (GeoUtils.haversine(stops[p.stops[i]].position, from) <= within &&
            fareOf(p, i, pos) <= budget) {
          offers[id] = offer(p, i, pos);
          break;
        }
      }
    }
    final best = whicheverFirst(offers.values);
    final own = offers[ridden.line.id]!;
    return (
      others: [
        for (final line in best.taken)
          if (line.id != ridden.line.id) line,
      ],
      // What the slower ones lose on the way is part of the wait, or the trip
      // would promise the soonest bus with the quickest ride.
      wait: math.min(
        own.wait,
        math.max(best.wait, best.wait + best.ride - own.ride),
      ),
    );
  }

  /// The ride itself or, if few sources confirm its line, the quickest one of
  /// a line that is confirmed, between the same stops and for the same price:
  /// the doubtful one is no name to look for first.
  ({RoutePattern p, int board, int alight}) _surest(
    RoutePattern ridden,
    int boardPos,
    int alightPos,
    DateTime at, {
    required bool reducedFare,
    required Set<String> avoid,
  }) {
    final own = (p: ridden, board: boardPos, alight: alightPos);
    if (!ridden.line.isWeak) return own;
    double fareOf(RoutePattern p, int board, int alight) =>
        _fareOfRide(p, board, alight, at, reducedFare: reducedFare);
    double seconds(RoutePattern p, int board, int alight) =>
        times.waitSeconds(p.line, at) +
        p.rideSeconds(board, alight) * times.rideFactor(p.line, at);
    final fare = fareOf(ridden, boardPos, alightPos);
    // No slower than waiting twice for the one it stands in for.
    var limit =
        seconds(ridden, boardPos, alightPos) +
        times.waitSeconds(ridden.line, at);
    var best = own;
    for (final (pi, pos) in graph.patternsAtStop[ridden.stops[alightPos]]) {
      final p = graph.patterns[pi];
      if (p.line.isWeak ||
          p.line.mode != ridden.line.mode ||
          avoid.contains(p.line.id) ||
          !p.line.isOperating(at)) {
        continue;
      }
      final i = p.stops.lastIndexOf(ridden.stops[boardPos], pos);
      if (i < 0 || i >= pos || (fareOf(p, i, pos) - fare).abs() > 1e-9) {
        continue;
      }
      final time = seconds(p, i, pos);
      if (time <= limit) {
        limit = time;
        best = (p: p, board: i, alight: pos);
      }
    }
    return best;
  }

  @override
  Future<List<Itinerary>> plan({
    required LatLng origin,
    required LatLng destination,
    required DateTime departAt,
    RouteCriterion criterion = RouteCriterion.fastest,
    bool reducedFare = false,
    Set<String> avoid = const {},
    Aboard? aboard,
    bool further = false,
  }) async => planSync(
    origin: origin,
    destination: destination,
    departAt: departAt,
    criterion: criterion,
    reducedFare: reducedFare,
    avoid: avoid,
    aboard: aboard,
    further: further,
  );

  /// Synchronous version of [plan] (used by tests and benchmarks).
  List<Itinerary> planSync({
    required LatLng origin,
    required LatLng destination,
    required DateTime departAt,
    RouteCriterion criterion = RouteCriterion.fastest,
    bool reducedFare = false,
    Set<String> avoid = const {},
    Aboard? aboard,
    bool further = false,
  }) => _search(
    origin: origin,
    destination: destination,
    departAt: departAt,
    criterion: criterion,
    reducedFare: reducedFare,
    avoid: avoid,
    aboard: aboard,
    config: further ? config.walkingFurther : config,
  );

  List<Itinerary> _search({
    required LatLng origin,
    required LatLng destination,
    required DateTime departAt,
    required RouteCriterion criterion,
    required bool reducedFare,
    required Set<String> avoid,
    required Aboard? aboard,
    required RoutingConfig config,
  }) {
    final access = graph.accessStops(origin, config: config);
    final egress = graph.accessStops(
      destination,
      arriving: true,
      config: config,
    );
    List<Itinerary> between(Map<int, Walk> access, Map<int, Walk> egress) =>
        _journeys(
          origin: origin,
          destination: destination,
          departAt: departAt,
          reducedFare: reducedFare,
          avoid: avoid,
          aboard: aboard,
          config: config,
          access: access,
          egress: egress,
        );
    final itineraries = between(access.stops, egress.stops);
    // The soonest stop may be up a hill, and a feeder go past the door. A long
    // flat walk is not worth a second search: it doubled the time and found
    // nothing new in 276 trips.
    Map<int, Walk> easy(Map<int, Walk> stops) => {
      for (final MapEntry(key: stop, value: walk) in stops.entries)
        if (walk.effort <= config.easyWalk) stop: walk,
    };
    bool tires(Leg leg) =>
        leg.type == LegType.walk &&
        leg.climbMeters >= Itinerary.hill &&
        leg.walkEffort >= config.tiringWalk;
    final shown = _select(itineraries, criterion);
    if (shown.any((it) => tires(it.legs.first))) {
      final near = easy(access.stops);
      if (near.isNotEmpty) itineraries.addAll(between(near, egress.stops));
    }
    if (shown.any((it) => tires(it.legs.last))) {
      final near = easy(egress.stops);
      if (near.isNotEmpty) itineraries.addAll(between(access.stops, near));
    }
    final direct = GeoUtils.haversine(origin, destination);
    if (aboard == null && direct <= config.quickWalkMaxMeters) {
      final walk = _walkOnly(origin, destination, departAt);
      if (walk != null &&
          (walk.duration <= config.maxWalk ||
              walk.duration <= config.longWalk &&
                  direct <= config.walkOnlyMaxMeters ||
              itineraries.isNotEmpty &&
                  itineraries.every((it) => walk.duration <= it.duration))) {
        itineraries.add(walk);
      }
    }
    return [
      for (final it in _select(itineraries, criterion))
        _alongStreets(it, access.walks, egress.walks),
    ];
  }

  /// Every way worth comparing from the stops of [access] to those of
  /// [egress], with the walk to or from each.
  List<Itinerary> _journeys({
    required LatLng origin,
    required LatLng destination,
    required DateTime departAt,
    required bool reducedFare,
    required Set<String> avoid,
    required Aboard? aboard,
    required RoutingConfig config,
    required Map<int, Walk> access,
    required Map<int, Walk> egress,
  }) {
    final n = graph.stops.length;
    final rounds = config.maxTransfers + 1;
    // From the last bus to the door it is one walk, even through other stops.
    final longest = egress.values.fold(
      config.maxWalk.inSeconds.toDouble(),
      (most, walk) => math.max(most, walk.seconds),
    );
    bool isNear(_Label l, Walk walk) =>
        l.kind != _Kind.walk ||
        l.time - l.parent!.time + walk.seconds <= longest;
    final journeys = <_Label>[];
    final best = List<List<_Label>?>.filled(n, null);
    var bag = <int, List<_Label>>{};
    var marked = <int>{};
    var bestArrival = double.infinity;

    // Upper bound on useful arrival times (prunes hopeless labels), counting
    // what is left to the destination as the crow flies, faster than any bus.
    final ahead = [
      for (final s in graph.stops)
        math.max(
              0,
              GeoUtils.haversine(s.position, destination) -
                  config.fallbackAccessMeters,
            ) /
            _crow,
    ];
    bool tooLate(num t, int stop) =>
        t + ahead[stop] > math.min(4 * 3600, bestArrival * 2 + 900);

    final fares = {
      for (final mode in TransitMode.values)
        mode: graph.network.fareFor(mode, at: departAt),
    };

    /// Seconds to wait for [line] so many after leaving; -1 when it is closed.
    int waitAt(TransitLine line, int seconds) {
      final at = departAt.add(Duration(seconds: seconds));
      return line.isOperating(at) ? times.waitSeconds(line, at).round() : -1;
    }

    // Round 0: the stops on foot, or those where the bus leaves the rider.
    final start = aboard == null
        ? _walkIn(access)
        : _getOff(aboard, departAt, reducedFare: reducedFare);
    for (final MapEntry(key: stop, value: l) in start.entries) {
      // One label to a stop: each has its own walk, or its soonest way off.
      bag[stop] = [l];
      best[stop] = [l];
      marked.add(stop);
      // From the bus itself to the door.
      if (aboard == null) continue;
      if (egress[stop] case final walk?) {
        journeys.add(l);
        bestArrival = math.min(bestArrival, l.time + walk.seconds);
      }
    }

    for (var k = 1; k <= rounds && marked.isNotEmpty; k++) {
      final prev = bag;
      final current = <int, List<_Label>>{};
      final improved = <int>{};

      void add(_Label l) {
        (current[l.stop] ??= [])
          ..removeWhere(l.dominates)
          ..add(l);
        (best[l.stop] ??= [])
          ..removeWhere(l.dominates)
          ..add(l);
      }

      // [best] has all that is worth it at each stop, also of this round.
      bool hopeless(int stop, int time, double cost, int group, double paid) {
        if (tooLate(time, stop)) return true;
        final known = best[stop];
        if (known == null) return false;
        for (final l in known) {
          if (l.beats(time, cost, group, paid)) return true;
        }
        return false;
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
        final fare = fares[line.mode];
        final sections = _sectionsOf(
          pattern,
          departAt,
          reducedFare: reducedFare,
        );
        final pace = times.rideFactor(line, departAt);
        final waits = <int, int>{};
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
              final cost = r.cost + (stretch ?? 0);
              if (hopeless(s, arrival, cost, r.group, r.paid)) continue;
              final l = _Label(
                kind: _Kind.ride,
                stop: s,
                time: arrival,
                cost: cost,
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
              add(l);
              improved.add(s);
            }
          }
          // 2) Board.
          if (pos == pattern.stops.length - 1) continue;
          final labels = prev[s];
          if (labels == null) continue;
          for (final l in labels) {
            if (l.lineId == line.id) continue;
            final wait = waits[l.time ~/ 60] ??= waitAt(line, l.time);
            if (wait < 0) continue;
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
            final w = _walkOn(l, e);
            if (hopeless(w.stop, w.time, w.cost, w.group, w.paid)) continue;
            add(w);
            walked.add(e.to);
          }
        }
      }

      // Egress. Walk labels count too: a ride may end at a stop outside the
      // egress radius and reach the destination via a short walk to a stop
      // inside it (or a walk label may have dominated the ride label there).
      for (final s in {...improved, ...walked}) {
        final walk = egress[s];
        if (walk == null) continue;
        for (final l in current[s] ?? const <_Label>[]) {
          if (l.kind == _Kind.access || !isNear(l, walk)) continue;
          journeys.add(l);
          final total = l.time + walk.seconds.round();
          if (total < bestArrival) bestArrival = total.toDouble();
        }
      }

      bag = current;
      marked = {...improved, ...walked};
    }

    // Each label waits for one line. Taking whichever comes first of several
    // may make another way the soonest.
    if (bestArrival < double.infinity) {
      final soonest = SoonestRides(
        graph,
        access: aboard == null
            ? access
            : {
                for (final l in start.values)
                  l.stop: Walk(
                    seconds: l.time.toDouble(),
                    meters: l.walkMeters,
                    climb: l.climb,
                  ),
              },
        departAt: departAt,
        limit: bestArrival,
        times: times,
        maxTransfers: config.maxTransfers,
        avoid: avoid,
      );
      for (final way in soonest.waysInto(egress)) {
        final last = _retrace(way, start, departAt, reducedFare: reducedFare);
        if (last != null && isNear(last, egress[last.stop]!)) {
          journeys.add(last);
        }
      }
    }

    return [
      for (final j in journeys)
        _build(
          _stayingOn(j, start, departAt, reducedFare: reducedFare),
          origin,
          destination,
          egress[j.stop]!,
          departAt,
          avoid,
          reducedFare: reducedFare,
          aboard: aboard,
        ),
    ];
  }

  Map<int, _Label> _walkIn(Map<int, Walk> access) => {
    for (final MapEntry(key: stop, value: walk) in access.entries)
      stop: _Label(
        kind: _Kind.access,
        stop: stop,
        time: walk.seconds.round(),
        cost: 0,
        group: -1,
        paid: 0,
        rides: 0,
        parent: null,
        walkMeters: walk.meters,
        climb: walk.climb,
      ),
  };

  /// The stops where [bus] leaves the rider and those around them. Its fare is
  /// paid, and counts for the integration. No line id: the way back is by the
  /// same line.
  Map<int, _Label> _getOff(
    Aboard bus,
    DateTime depart, {
    required bool reducedFare,
  }) {
    final p = bus.pattern;
    final pace = times.rideFactor(p.line, depart);
    final fare = farePolicy.board(
      mode: p.line.mode,
      fare: graph.network.fareFor(p.line.mode, at: depart),
      reducedFare: reducedFare,
      currentGroup: -1,
      paidInGroup: 0,
    );
    final out = <int, _Label>{};
    void reach(_Label l) {
      if (l.time < (out[l.stop]?.time ?? double.infinity)) out[l.stop] = l;
    }

    for (final pos in bus.stops) {
      reach(
        _Label(
          kind: _Kind.aboard,
          stop: p.stops[pos],
          time: (p.secondsTo(pos, along: bus.along) * pace).round(),
          cost: 0,
          group: fare.group,
          paid: fare.paidInGroup,
          rides: 0,
          parent: null,
          pattern: p.index,
          alightPos: pos,
        ),
      );
    }
    for (final l in out.values.toList()) {
      for (final e in graph.transfers[l.stop]) {
        reach(_walkOn(l, e));
      }
    }
    return out;
  }

  /// [l] and then a walk to another stop. The integration does not outlast a
  /// long one.
  _Label _walkOn(_Label l, WalkEdge e) {
    final keep = e.meters <= farePolicy.maxIntegrationWalkMeters;
    return _Label(
      kind: _Kind.walk,
      stop: e.to,
      time: l.time + e.seconds,
      cost: l.cost,
      group: keep ? l.group : -1,
      paid: keep ? l.paid : 0,
      rides: l.rides,
      parent: l,
      lineId: l.lineId,
      walkMeters: e.meters,
    );
  }

  /// [journey] without the changes that only swap buses: staying on one that
  /// also goes where a later one of its kind leaves the rider costs less, and
  /// over the same streets a few minutes are more noise than gain.
  _Label _stayingOn(
    _Label journey,
    Map<int, _Label> start,
    DateTime depart, {
    required bool reducedFare,
  }) {
    final rides = <RideStep>[];
    var changes = 0;
    for (final l in _chain(journey)) {
      if (l.kind != _Kind.ride) continue;
      changes++;
      final mode = graph.patterns[l.pattern].line.mode;
      var step = (pattern: l.pattern, board: l.boardPos, alight: l.alightPos);
      for (final (i, r) in rides.indexed) {
        final p = graph.patterns[r.pattern];
        final at = p.line.mode == mode
            ? p.stops.indexOf(l.stop, r.board + 1)
            : -1;
        if (at == -1) continue;
        step = (pattern: r.pattern, board: r.board, alight: at);
        rides.length = i;
        break;
      }
      rides.add(step);
    }
    if (rides.length == changes) return journey;
    final stays = _retrace(
      (rides: rides, stop: journey.stop),
      start,
      depart,
      reducedFare: reducedFare,
    );
    return stays != null &&
            stays.cost < journey.cost - 0.005 &&
            stays.time - journey.time <= _swapGain
        ? stays
        : journey;
  }

  /// Seconds sooner that make it worth to pay another bus of the same kind.
  static const _swapGain = 600;

  /// [way] as the labels of the search from [start]; null when a line follows
  /// itself.
  _Label? _retrace(
    RideWay way,
    Map<int, _Label> start,
    DateTime depart, {
    required bool reducedFare,
  }) {
    final first = graph.patterns[way.rides.first.pattern];
    var last = start[first.stops[way.rides.first.board]]!;
    void walkTo(int stop) {
      if (last.stop == stop) return;
      last = _walkOn(last, graph.walkBetween(last.stop, stop));
    }

    for (final (:pattern, :board, :alight) in way.rides) {
      final p = graph.patterns[pattern];
      if (p.line.id == last.lineId) return null;
      walkTo(p.stops[board]);
      final at = depart.add(Duration(seconds: last.time));
      final wait = times.waitSeconds(p.line, at).round();
      final sections = _sectionsOf(p, depart, reducedFare: reducedFare);
      final fare = sections != null
          ? (
              cost: sections.price(
                sections.zones[board],
                sections.zones[alight],
              ),
              group: -1,
              paidInGroup: 0.0,
            )
          : farePolicy.board(
              mode: p.line.mode,
              fare: graph.network.fareFor(p.line.mode, at: depart),
              reducedFare: reducedFare,
              currentGroup: last.group,
              paidInGroup: last.paid,
            );
      final ride =
          p.rideSeconds(board, alight) * times.rideFactor(p.line, depart);
      last = _Label(
        kind: _Kind.ride,
        stop: p.stops[alight],
        time: last.time + wait + ride.round(),
        cost: last.cost + fare.cost,
        group: fare.group,
        paid: fare.paidInGroup,
        rides: last.rides + 1,
        parent: last,
        lineId: p.line.id,
        pattern: pattern,
        boardPos: board,
        alightPos: alight,
        wait: wait,
        legCost: fare.cost,
      );
    }
    walkTo(way.stop);
    return last;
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
    // One that only waits for another bus of the same corridor is not another
    // way to go: the first already says to take whichever comes.
    final candidates = <Itinerary>[];
    for (final it in unique.values) {
      if (!candidates.any((kept) => kept.covers(it))) candidates.add(it);
    }
    final hills = [
      for (final a in candidates)
        if (candidates.any((b) => b.sparesTheHill(a))) a,
    ];
    candidates.removeWhere(hills.contains);
    final result = <Itinerary>[];
    for (final it in [
      for (final a in candidates)
        if (!candidates.any(
          (b) => !identical(a, b) && b.dominates(a) && !a.sparesTheWalk(b),
        ))
          a,
    ]..sort(_simplestFirst)) {
      if (!result.any((r) => r.outdoes(it))) result.add(it);
    }
    // An option that loses on time, money and transfers is only worth showing
    // as a plan B: it must not depend on a line of what beats it.
    if (config.alternativeSlack > 0 && result.length < config.maxResults) {
      final fastest = candidates
          .map((e) => e.duration.inSeconds)
          .reduce(math.min);
      final limit = fastest * config.alternativeSlack + 600;
      sortItineraries(candidates, criterion, exact: true);
      for (final it in candidates) {
        if (result.length >= config.maxResults) break;
        if (result.contains(it) || it.duration.inSeconds > limit) continue;
        if (result.any(
          (r) =>
              r.sparesTheBus(it) ||
              (r.dominates(it) || r.outdoes(it)) && r.sharesLineWith(it),
        )) {
          continue;
        }
        // One let in before may be the worse of the two.
        result
          ..removeWhere((r) => it.outdoes(r) && it.sharesLineWith(r))
          ..add(it);
      }
    }
    sortItineraries(result, criterion);
    return result.take(config.maxResults).toList();
  }

  /// Whatever [Itinerary.outdoes] another goes before it.
  static int _simplestFirst(Itinerary a, Itinerary b) {
    final cost = (a.cost * 100).round() - (b.cost * 100).round();
    if (cost != 0) return cost;
    final transfers = a.transfers - b.transfers;
    return transfers != 0 ? transfers : a.duration.compareTo(b.duration);
  }

  Stop _point(String id, String name, LatLng p) =>
      Stop(id: id, name: name, position: p);

  /// Null when the streets do not lead there within reach.
  Itinerary? _walkOnly(LatLng origin, LatLng destination, DateTime depart) {
    final walks = graph.walks.from(
      origin,
      reach: config.quickWalkMaxMeters * config.walkReachFactor,
    );
    final walk = walks.walk(destination);
    if (walk == null) return null;
    final pieces = walks.pieces(destination);
    final leg = Leg(
      type: LegType.walk,
      from: _point('origin', 'Origen', origin),
      to: _point('destination', 'Destino', destination),
      path: lineOf(pieces),
      duration: Duration(seconds: walk.seconds.round()),
      startTime: depart,
      distanceMeters: walk.meters,
      climbMeters: climbOf(pieces),
      steps: walkSteps(pieces),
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
      final pieces = <WalkPiece>[];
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
        pieces.addAll(walks.pieces(other));
      }
      return leg.copyWith(
        path: lineOf(pieces),
        climbMeters: climbOf(pieces),
        steps: walkSteps(pieces),
      );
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

  String _towards(RoutePattern p) =>
      p.line.headingOf(back: p.reversed) ?? graph.stops[p.stops.last].name;

  /// The labels that lead to [last], the first one first.
  static List<_Label> _chain(_Label last) {
    final out = <_Label>[];
    for (_Label? l = last; l != null; l = l.parent) {
      out.add(l);
    }
    return out.reversed.toList();
  }

  Itinerary _build(
    _Label last,
    LatLng origin,
    LatLng destination,
    Walk egress,
    DateTime depart,
    Set<String> avoid, {
    required bool reducedFare,
    Aboard? aboard,
  }) {
    final labels = _chain(last);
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
              climbMeters: l.climb,
            ),
          );
        case _Kind.aboard:
          final p = graph.patterns[l.pattern];
          legs.add(
            Leg(
              type: LegType.ride,
              line: p.line,
              from: originStop,
              to: stops[l.stop],
              intermediate: [
                for (var i = aboard!.stops.first; i < l.alightPos; i++)
                  stops[p.stops[i]],
              ],
              path: p.pathFrom(aboard.along, l.alightPos),
              duration: Duration(seconds: l.time),
              startTime: depart,
              distanceMeters: p.stopCum[l.alightPos] - aboard.along,
              towards: _towards(p),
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
          final (:p, :board, :alight) = _surest(
            graph.patterns[l.pattern],
            l.boardPos,
            l.alightPos,
            start,
            reducedFare: reducedFare,
            avoid: avoid,
          );
          final wait = _whicheverFirst(
            p,
            board,
            alight,
            start,
            reducedFare: reducedFare,
            within: config.sameCornerMeters,
            avoid: avoid,
          ).wait.round();
          // Another line in its place brings its own wait and ride.
          final gain = p.line.id == graph.patterns[l.pattern].line.id
              ? math.max(0, l.wait - wait)
              : l.time -
                    prevTime -
                    wait -
                    (p.rideSeconds(board, alight) *
                            times.rideFactor(p.line, start))
                        .round();
          saved += gain;
          final waited = p.line.id == graph.patterns[l.pattern].line.id
              ? l.wait - gain
              : wait;
          legs.add(
            Leg(
              type: LegType.ride,
              line: p.line,
              from: stops[p.stops[board]],
              to: stops[p.stops[alight]],
              intermediate: [
                for (var i = board + 1; i < alight; i++) stops[p.stops[i]],
              ],
              path: p.pathBetween(board, alight),
              duration: Duration(seconds: l.time - prevTime - gain),
              wait: Duration(seconds: waited),
              startTime: start,
              distanceMeters: p.rideMeters(board, alight),
              cost: l.legCost,
              towards: _towards(p),
              alternatives: _whicheverFirst(
                p,
                board,
                alight,
                start,
                reducedFare: reducedFare,
                avoid: avoid,
              ).others,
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
        climbMeters: egress.climb + (prevWalk?.climbMeters ?? 0),
      ),
    );
    return Itinerary(
      legs: legs,
      duration: Duration(seconds: last.time - saved + egressSecs),
      cost: double.parse(last.cost.toStringAsFixed(2)),
      transfers: math.max(0, last.rides - (aboard == null ? 1 : 0)),
      walkMeters: walk,
      departAt: depart,
    );
  }
}
