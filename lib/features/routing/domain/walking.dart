import 'dart:math' as math;

import 'package:latlong2/latlong.dart';

import '../../../core/geo/geo.dart';
import 'min_heap.dart';
import 'street_graph.dart';
import 'walk_steps.dart';

/// How somebody walks: seconds over a piece of street.
///
/// Tobler's hiking function, scaled so that flat ground is walked at
/// [flatKmh]. See `docs/CALCULO.md`.
class WalkPace {
  /// Creates a pace.
  const WalkPace({this.flatKmh = 5});

  /// Speed on flat ground.
  final double flatKmh;

  /// Steepest slope the formula is trusted with; steeper ones are mostly
  /// noise of the terrain model.
  static const double _steepest = 0.35;

  /// Metres of street per second on steps, measured along the ground.
  static const double _stepsUp = 0.5, _stepsDown = 0.6;

  /// Seconds lost waiting to cross an avenue.
  static const double crossing = 60;

  /// Metres per second on flat ground.
  double get flatMs => flatKmh / 3.6;

  /// Metres per second on a street that rises [slope] (metres per metre).
  double speed(double slope) {
    final s = slope.clamp(-_steepest, _steepest);
    return flatMs * math.exp(-3.5 * ((s + 0.05).abs() - 0.05));
  }

  /// Seconds to walk [meters] of a piece of [kind] that rises [rise] metres.
  double seconds(StreetKind kind, double meters, double rise) {
    if (meters <= 0) return 0;
    if (kind == StreetKind.steps) {
      return meters / (rise >= 0 ? _stepsUp : _stepsDown) * 5 / flatKmh;
    }
    return meters / speed(rise / meters);
  }

  /// How much worse than an avenue a second on [edge] feels. It steers the
  /// choice of streets, never the time told to the rider.
  static double dislike(StreetGraph streets, int edge) =>
      switch (streets.kindOf(edge)) {
        StreetKind.private => 4,
        StreetKind.highway => 1.6,
        StreetKind.steps => 1.4,
        StreetKind.street when streets.isHidden(edge) => 1.6,
        StreetKind.street when streets.isAvenue(edge) => 1,
        StreetKind.street => 1.15,
      };
}

/// A walk between two points.
class Walk {
  /// Creates a walk.
  const Walk({required this.seconds, required this.meters, this.climb = 0});

  /// Time on foot.
  final double seconds;

  /// Metres of street.
  final double meters;

  /// Metres it goes up, without what it goes down.
  final double climb;

  /// Metres of flat street that tire as much; see [effortOf].
  double get effort => effortOf(meters, climb);

  /// Metres of flat street that tire as much as [meters] that go up [climb]:
  /// one up is eight along (Naismith's rule).
  static double effortOf(double meters, double climb) => meters + 8 * climb;

  /// [seconds] as a duration.
  Duration get duration => Duration(seconds: seconds.round());
}

/// Walks between one point and any other.
abstract interface class Walks {
  /// The walk to (or from) [p]; null when no street leads there within
  /// reach, such as across a ravine.
  Walk? walk(LatLng p);

  /// The streets of [walk], in the order they are walked.
  List<WalkPiece> pieces(LatLng p);
}

/// How to draw a walk.
extension WalkLine on Walks {
  /// The way to draw for the walk to (or from) [p], in the order it is walked.
  List<LatLng> path(LatLng p) => lineOf(pieces(p));
}

/// Finds walks.
abstract interface class WalkRouter {
  /// Walks that start at [origin], up to [reach] metres of street.
  Walks from(LatLng origin, {required double reach});

  /// Walks that end at [destination].
  Walks into(LatLng destination, {required double reach});
}

/// Walks in a straight line, lengthened by [detour]: what is left where the
/// streets are not known.
class StraightWalks implements WalkRouter {
  /// Creates a router.
  const StraightWalks({this.pace = const WalkPace(), this.detour = 1.3});

  /// Walking speed.
  final WalkPace pace;

  /// Metres of street per metre in a straight line.
  final double detour;

  /// The walk between two points [straight] metres apart.
  Walk over(double straight) =>
      Walk(seconds: straight * detour / pace.flatMs, meters: straight * detour);

  @override
  Walks from(LatLng origin, {required double reach}) =>
      _Straight(this, origin, back: false);

  @override
  Walks into(LatLng destination, {required double reach}) =>
      _Straight(this, destination, back: true);
}

class _Straight implements Walks {
  _Straight(this.router, this.center, {required this.back});

  final StraightWalks router;
  final LatLng center;
  final bool back;

  @override
  Walk walk(LatLng p) => router.over(GeoUtils.haversine(center, p));

  @override
  List<WalkPiece> pieces(LatLng p) => [
    WalkPiece(back ? [p, center] : [center, p]),
  ];
}

/// Walks along the streets of a [StreetGraph], uphill slower than downhill.
class StreetWalks implements WalkRouter {
  /// Creates a router over [streets].
  StreetWalks(
    this.streets, {
    this.pace = const WalkPace(),
    this.straight = const StraightWalks(),
  });

  /// The streets.
  final StreetGraph streets;

  /// Walking speed.
  final WalkPace pace;

  /// Used next to the point and away from any street.
  final StraightWalks straight;

  @override
  Walks from(LatLng origin, {required double reach}) =>
      _StreetTree(this, origin, reach, back: false);

  @override
  Walks into(LatLng destination, {required double reach}) =>
      _StreetTree(this, destination, reach, back: true);
}

/// What a stretch of street takes.
typedef _Stretch = ({double seconds, double cost, double meters, double climb});

/// The cheapest walks from a point to every junction within reach (Dijkstra).
/// With [back], from every junction to the point: uphill is then downhill.
class _StreetTree implements Walks {
  _StreetTree(this.router, this.center, this.reach, {required this.back})
    : _start = router.streets.snap(center) {
    if (_start case final start?) _grow(start);
  }

  final StreetWalks router;
  final LatLng center;
  final double reach;
  final bool back;
  final Snap? _start;

  StreetGraph get _g => router.streets;

  // One slot per junction reached.
  final Map<int, int> _slot = {};
  final List<int> _node = [];
  final List<double> _cost = [], _seconds = [], _meters = [], _climb = [];
  final List<int> _parent = []; // slot walked from, or -1
  final List<int> _edge = [];

  /// Seconds and cost over the share [part] of [edge], entered by its
  /// first end or, with [flipped], by its second.
  _Stretch _over(int edge, double part, {required bool flipped}) {
    final kind = _g.kindOf(edge);
    final meters = _g.metersOf(edge) * part;
    // Growing back, the tree leaves a junction the rider arrives at.
    var rise = _g.riseOf(edge) * part;
    if (flipped != back) rise = -rise;
    final seconds = router.pace.seconds(kind, meters, rise);
    return (
      seconds: seconds,
      cost: seconds * WalkPace.dislike(_g, edge),
      meters: meters,
      climb: math.max(0, rise),
    );
  }

  void _grow(Snap start) {
    final heap = MinHeap();

    void reachNode(
      int node,
      double cost,
      double seconds,
      double meters,
      double climb,
      int parent,
      int edge,
    ) {
      if (meters > reach) return;
      final known = _slot[node];
      if (known != null) {
        if (_cost[known] <= cost) return;
        _cost[known] = cost;
        _seconds[known] = seconds;
        _meters[known] = meters;
        _climb[known] = climb;
        _parent[known] = parent;
        _edge[known] = edge;
        heap.push(cost, known);
        return;
      }
      final slot = _node.length;
      _slot[node] = slot;
      _node.add(node);
      _cost.add(cost);
      _seconds.add(seconds);
      _meters.add(meters);
      _climb.add(climb);
      _parent.add(parent);
      _edge.add(edge);
      heap.push(cost, slot);
    }

    final off = start.offset / router.pace.flatMs;
    final toFirst = _over(start.edge, start.at, flipped: true);
    final toSecond = _over(start.edge, 1 - start.at, flipped: false);
    reachNode(
      _g.firstOf(start.edge),
      off + toFirst.cost,
      off + toFirst.seconds,
      start.offset + toFirst.meters,
      toFirst.climb,
      -1,
      start.edge,
    );
    reachNode(
      _g.secondOf(start.edge),
      off + toSecond.cost,
      off + toSecond.seconds,
      start.offset + toSecond.meters,
      toSecond.climb,
      -1,
      start.edge,
    );

    while (heap.isNotEmpty) {
      final (cost, slot) = heap.pop();
      if (cost > _cost[slot]) continue; // a better way was found meanwhile
      final node = _node[slot];
      for (final edge in _g.edgesAt(node)) {
        final flipped = _g.firstOf(edge) != node;
        final o = _over(edge, 1, flipped: flipped);
        reachNode(
          flipped ? _g.firstOf(edge) : _g.secondOf(edge),
          cost + o.cost,
          _seconds[slot] + o.seconds,
          _meters[slot] + o.meters,
          _climb[slot] + o.climb,
          slot,
          edge,
        );
      }
    }
  }

  /// The walk along the streets to [at], and through which end of its street
  /// it gets there; no slot when it stays on the street it starts on.
  ({Walk walk, Snap at, int? slot})? _reach(Snap start, Snap at) {
    ({Walk walk, Snap at, int? slot})? best;
    var least = double.infinity;
    final off = at.offset / router.pace.flatMs;

    void offer(int? slot, _Stretch last) {
      final cost = (slot == null ? 0 : _cost[slot]) + last.cost;
      if (cost >= least) return;
      // From a junction the way to the street is already counted.
      final before = slot == null ? start.offset : 0;
      least = cost;
      best = (
        walk: Walk(
          seconds:
              (slot == null ? 0 : _seconds[slot]) +
              before / router.pace.flatMs +
              last.seconds +
              off,
          meters:
              (slot == null ? 0 : _meters[slot]) +
              before +
              last.meters +
              at.offset,
          climb: (slot == null ? 0 : _climb[slot]) + last.climb,
        ),
        at: at,
        slot: slot,
      );
    }

    if (at.edge == start.edge) {
      offer(
        null,
        _over(at.edge, (at.at - start.at).abs(), flipped: at.at < start.at),
      );
    }
    final first = _slot[_g.firstOf(at.edge)];
    if (first != null) offer(first, _over(at.edge, at.at, flipped: false));
    final second = _slot[_g.secondOf(at.edge)];
    if (second != null) offer(second, _over(at.edge, 1 - at.at, flipped: true));
    return best;
  }

  /// Up to here somebody crosses the avenue instead of looking for a corner.
  static const double _across = 100;

  /// Closer than this the streets add nothing but noise.
  static const double _nextTo = 50;

  /// The walk to [p], with its way along the streets unless it is a straight
  /// line. Null when [p] is out of reach.
  ({Walk walk, ({Snap at, int? slot})? way, bool crossing})? _find(LatLng p) {
    final straight = GeoUtils.haversine(center, p);
    final direct = router.straight.over(straight);
    final start = _start, at = _g.snap(p);
    if (start == null || at == null) {
      return (walk: direct, way: null, crossing: false);
    }

    final found = _reach(start, at);
    final along = found == null || found.walk.meters > reach
        ? null
        : (walk: found.walk, way: (at: at, slot: found.slot), crossing: false);
    if (straight > _across || _g.crossesHighway(center, p)) return along;
    // OSM knows few of the crossings between the two sides of an avenue: a
    // long way round to a point in sight is one that is missing.
    if (along == null || along.walk.meters > 2 * direct.meters + _nextTo) {
      return (
        walk: Walk(
          seconds: direct.seconds + WalkPace.crossing,
          meters: direct.meters,
        ),
        way: null,
        crossing: true,
      );
    }
    return straight < _nextTo
        ? (walk: direct, way: null, crossing: false)
        : along;
  }

  @override
  Walk? walk(LatLng p) => _find(p)?.walk;

  @override
  List<WalkPiece> pieces(LatLng p) {
    final found = _find(p);
    final way = found?.way, start = _start;
    if (way == null || start == null) {
      return [
        WalkPiece(
          back ? [p, center] : [center, p],
          crossing: found?.crossing ?? false,
        ),
      ];
    }

    // From p back to the center, then turned to the order it is walked in.
    final out = <WalkPiece>[];
    void add(int edge, double from, double to) {
      if (from == to) return;
      final line = _g.along(edge, from, to);
      final begins = back ? from : to;
      final corner = switch (begins) {
        0 => _g.firstOf(edge),
        1 => _g.secondOf(edge),
        _ => null,
      };
      out.add(
        WalkPiece(
          back ? line : line.reversed.toList(),
          street: _g.nameOf(edge),
          kind: _g.kindOf(edge),
          rise: _g.riseOf(edge) * (back ? to - from : from - to),
          footbridge: _g.isFootbridge(edge),
          choice: corner != null && _g.edgesAt(corner).length > 2,
          landmark: corner == null ? null : _g.landmarkOf(corner),
        ),
      );
    }

    void link(LatLng a, LatLng b) {
      if (a != b) out.add(WalkPiece(back ? [a, b] : [b, a]));
    }

    final at = way.at;
    link(p, _g.along(at.edge, at.at, at.at).first);
    if (way.slot == null) {
      add(at.edge, at.at, start.at);
    } else {
      var slot = way.slot!;
      final byFirst = _node[slot] == _g.firstOf(at.edge);
      add(at.edge, at.at, byFirst ? 0 : 1);
      while (_parent[slot] >= 0) {
        final edge = _edge[slot];
        final fromFirst = _node[slot] == _g.firstOf(edge);
        add(edge, fromFirst ? 0 : 1, fromFirst ? 1 : 0);
        slot = _parent[slot];
      }
      final fromFirst = _node[slot] == _g.firstOf(start.edge);
      add(start.edge, fromFirst ? 0 : 1, start.at);
    }
    link(_g.along(start.edge, start.at, start.at).first, center);
    return back ? out : out.reversed.toList();
  }
}
