import 'dart:math' as math;
import 'dart:typed_data';

import '../../../core/geo/geo.dart';
import 'network_graph.dart';
import 'service_times.dart';
import 'walking.dart';

/// A ride on a pattern, from one of its positions to another.
typedef RideStep = ({int pattern, int board, int alight});

/// The rides that lead to [stop], walking to it from where the last one ends
/// when that is another stop.
typedef RideWay = ({List<RideStep> rides, int stop});

/// The soonest one gets to every stop of the network by bus, with one more
/// bus in each round.
///
/// Where several lines of a kind do the same ride, the rider takes whichever
/// comes first ([whicheverFirst]). Only time counts: the planner, which also
/// weighs money and lines, waits for one line at a time and asks here whether
/// a corridor with many is quicker. See `docs/CALCULO.md`.
class SoonestRides {
  /// Searches from the stops of [access], leaving at [departAt] and going no
  /// further than [limit] seconds.
  SoonestRides(
    this.graph, {
    required this.access,
    required this.departAt,
    required this.limit,
    this.times = const TimetableTimes(),
    int? maxTransfers,
    this.avoid = const {},
  }) : _off = Float64List(graph.stops.length)
         ..fillRange(0, graph.stops.length, double.infinity) {
    _search((maxTransfers ?? graph.config.maxTransfers) + 1);
  }

  /// Where the buses go.
  final NetworkGraph graph;

  /// The stops one can walk to at the start.
  final Map<int, Walk> access;

  /// When the rider leaves.
  final DateTime departAt;

  /// Nothing later than this many seconds matters.
  final double limit;

  /// Expected waits and running times.
  final ServiceTimes times;

  /// Lines not to take.
  final Set<String> avoid;

  final Float64List _off;
  final List<_Round> _rounds = [];

  /// Seconds until getting off a bus at [stop]; infinity when none leads
  /// there.
  double off(int stop) => _off[stop];

  /// The soonest way into any of the stops of [egress] with one bus, and with
  /// each one more that makes it sooner.
  List<RideWay> waysInto(Map<int, Walk> egress) {
    final out = <RideWay>[];
    var best = double.infinity;
    for (var k = 1; k < _rounds.length; k++) {
      int? door;
      for (final MapEntry(key: stop, value: walk) in egress.entries) {
        final total = _rounds[k].at[stop] + walk.seconds;
        if (total >= best) continue;
        best = total;
        door = stop;
      }
      final rides = door == null ? const <RideStep>[] : _ridesTo(door, k);
      if (rides.isNotEmpty) out.add((rides: rides, stop: door!));
    }
    return out;
  }

  List<RideStep> _ridesTo(int stop, int round) {
    final out = <RideStep>[];
    var s = stop;
    for (var k = round; k > 0; k--) {
      final r = _rounds[k];
      if (r.came[s] == _Round.before) continue;
      if (r.came[s] >= 0) s = r.came[s];
      final ride = r.ride[s]!;
      out.add(ride);
      s = graph.patterns[ride.pattern].stops[ride.board];
    }
    return out.reversed.toList();
  }

  /// [stop] and those so near that one sees the buses of all of them come.
  Iterable<int> _corner(int stop) sync* {
    yield stop;
    final here = graph.stops[stop].position;
    for (final e in graph.transfers[stop]) {
      if (GeoUtils.haversine(here, graph.stops[e.to].position) <=
          graph.config.sameCornerMeters) {
        yield e.to;
      }
    }
  }

  void _search(int rounds) {
    final n = graph.stops.length;
    var last = _Round(n);
    _rounds.add(last);
    var marked = <int>{};
    for (final MapEntry(key: stop, value: walk) in access.entries) {
      if (walk.seconds > limit) continue;
      last.at[stop] = walk.seconds;
      marked.add(stop);
    }
    final pace = {
      for (final line in graph.network.lines)
        line.id: times.rideFactor(line, departAt),
    };
    final offers = _Offers(n);

    for (var k = 0; k < rounds && marked.isNotEmpty; k++) {
      final next = _Round.after(last);
      final rode = <int>{};
      for (final s in marked) {
        final now = last.at[s];
        final clock = departAt.add(Duration(seconds: now.round()));
        final leaving = [
          for (final stop in _corner(s))
            for (final (p, pos) in graph.patternsAtStop[stop])
              if (pos + 1 < graph.patterns[p].stops.length &&
                  !avoid.contains(graph.patterns[p].line.id) &&
                  graph.patterns[p].line.isOperating(clock))
                (p, pos),
        ];
        final modes = {
          for (final (p, _) in leaving) graph.patterns[p].line.mode,
        };
        for (final mode in modes) {
          for (final (pi, pos) in leaving) {
            final p = graph.patterns[pi];
            if (p.line.mode != mode) continue;
            final wait = math.max(1.0, times.waitSeconds(p.line, clock));
            final speed = pace[p.line.id]!;
            for (var i = pos + 1; i < p.stops.length; i++) {
              final seconds = p.rideSeconds(pos, i) * speed;
              if (now + seconds > limit) break;
              offers.add(p.stops[i], pi, pos, i, wait, seconds);
            }
          }
          for (final to in offers.stops) {
            final (seconds, ride) = offers.best(to, s, graph);
            if (ride == null) continue;
            final at = now + seconds;
            if (at > limit) continue;
            if (at < _off[to]) _off[to] = at;
            if (at < next.at[to]) {
              next.at[to] = at;
              next.came[to] = _Round.rode;
              next.ride[to] = ride;
              rode.add(to);
            }
          }
          offers.clear();
        }
      }
      final walked = <int>{};
      for (final (s, at) in [for (final s in rode) (s, next.at[s])]) {
        for (final e in graph.transfers[s]) {
          final then = at + e.seconds;
          if (then > limit || then >= next.at[e.to]) continue;
          next.at[e.to] = then;
          next.came[e.to] = s;
          walked.add(e.to);
        }
      }
      _rounds.add(next);
      last = next;
      marked = {...rode, ...walked};
    }
  }
}

/// The soonest at each stop with so many buses at most, and how.
class _Round {
  _Round(int stops)
    : at = Float64List(stops)..fillRange(0, stops, double.infinity),
      came = Int32List(stops)..fillRange(0, stops, before),
      ride = List.filled(stops, null);

  /// Nothing changes until some bus does it.
  _Round.after(_Round last)
    : at = Float64List.fromList(last.at),
      came = Int32List(last.at.length)..fillRange(0, last.at.length, before),
      ride = List.filled(last.at.length, null);

  /// How one came: as in the round before, by bus, or else on foot from the
  /// stop with that index.
  static const int before = -2, rode = -1;

  final Float64List at;
  final Int32List came;

  /// The last ride to each stop, kept when walking there turns out sooner:
  /// others may walk on from it.
  final List<RideStep?> ride;
}

/// The lines that lead from one stop to each of the others, while it is being
/// looked at.
class _Offers {
  _Offers(int stops)
    : _count = Uint8List(stops),
      _wait = Float64List(stops * _most),
      _ride = Float64List(stops * _most),
      _what = Int32List(stops * _most * 3);

  /// More lines than this for the same ride hardly shorten the wait.
  static const int _most = 24;

  /// The stops with some offer.
  final List<int> stops = [];

  final Uint8List _count;
  final Float64List _wait, _ride;
  final Int32List _what;

  void clear() {
    for (final s in stops) {
      _count[s] = 0;
    }
    stops.clear();
  }

  /// Keeps the offers of [to] sorted by the length of the ride.
  void add(int to, int pattern, int board, int alight, double w, double r) {
    final n = _count[to];
    if (n == 0) stops.add(to);
    if (n == _most) return;
    final first = to * _most;
    var k = first + n;
    for (; k > first && _ride[k - 1] > r; k--) {
      _wait[k] = _wait[k - 1];
      _ride[k] = _ride[k - 1];
      _what.setRange(k * 3, k * 3 + 3, _what, k * 3 - 3);
    }
    _wait[k] = w;
    _ride[k] = r;
    _what[k * 3] = pattern;
    _what[k * 3 + 1] = board;
    _what[k * 3 + 2] = alight;
    _count[to] = n + 1;
  }

  /// Seconds of wait and ride from the stop [from] to [to] taking whichever
  /// comes first, and the ride to look out for: the soonest on its own of
  /// those that stop right there, or null when none of them is worth it.
  (double, RideStep?) best(int to, int from, NetworkGraph graph) {
    final first = to * _most;
    var rate = 0.0, weighted = 0.0, alone = double.infinity;
    int? chosen;
    for (var k = first; k < first + _count[to]; k++) {
      if (rate > 0 && _ride[k] >= (1 + weighted) / rate) break;
      final pattern = graph.patterns[_what[k * 3]];
      final line = pattern.line;
      var twice = false; // a line that calls again further on
      for (var j = first; j < k && !twice; j++) {
        twice = identical(graph.patterns[_what[j * 3]].line, line);
      }
      if (twice) continue;
      rate += 1 / _wait[k];
      weighted += _ride[k] / _wait[k];
      if (pattern.stops[_what[k * 3 + 1]] == from &&
          _wait[k] + _ride[k] < alone) {
        alone = _wait[k] + _ride[k];
        chosen = k;
      }
    }
    return (
      (1 + weighted) / rate,
      chosen == null
          ? null
          : (
              pattern: _what[chosen * 3],
              board: _what[chosen * 3 + 1],
              alight: _what[chosen * 3 + 2],
            ),
    );
  }
}
