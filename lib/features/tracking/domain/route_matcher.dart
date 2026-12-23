import 'dart:math' as math;

import 'package:latlong2/latlong.dart';

import '../../../core/geo/geo.dart';
import '../../routing/domain/itinerary.dart';

/// Where the rider is on the itinerary.
class RouteMatch {
  const RouteMatch({
    required this.legIndex,
    required this.alongLeg,
    required this.point,
    required this.offset,
    required this.confidence,
    required this.onRoute,
  });

  final int legIndex;

  /// Metres from the start of the leg.
  final double alongLeg;

  /// Position on the drawn route.
  final LatLng point;

  /// Metres between the fix and [point].
  final double offset;

  /// Share of the probability held by this hypothesis (0–1).
  final double confidence;

  /// False once "left the route" is the most likely explanation.
  final bool onRoute;
}

class _Hypothesis {
  _Hypothesis(this.leg, this.along, this.alongLeg, this.point, this.offset);

  final int leg;
  final double along; // metres from the start of the trip
  final double alongLeg;
  final LatLng point;
  final double offset;
  double logP = 0;
}

/// Matches live GPS fixes to an itinerary with an online hidden Markov model
/// (Newson & Krumm, "Hidden Markov Map Matching Through Noise and
/// Sparseness", ACM GIS 2009), reduced to one dimension because the route is
/// already known.
///
/// Why not the nearest point: out-and-back streets, loops and the
/// Trolebús/Ecovía couplets put two parts of the trip a few metres apart.
/// The nearest one flips between them and "passes" stops that are still
/// ahead. Here a hypothesis must explain both the fix (Gaussian in the
/// distance, with the fix's own accuracy as sigma) and the movement since the
/// previous one (exponential in |progress − distance moved|).
class RouteMatcher {
  /// Follows [legs] from the leg [from] on: what was already travelled is not
  /// where the rider is.
  RouteMatcher(List<Leg> legs, {this.from = 0}) {
    var offset = 0.0;
    for (final leg in legs) {
      final path = leg.path.length > 1
          ? leg.path
          : [leg.from.position, leg.to.position];
      final cum = GeoUtils.cumulativeDistances(path);
      _legs.add((
        path: path,
        cum: cum,
        start: offset,
        // A walk without streets is a line between its ends, and the way
        // walked strays from it by about a block.
        slack: leg.type == LegType.walk && path.length < 3 ? 35 : 0,
      ));
      offset += cum.last;
    }
  }

  /// First leg looked at.
  final int from;

  final List<
    ({List<LatLng> path, List<double> cum, double start, double slack})
  >
  _legs = [];
  List<_Hypothesis> _beam = const [];
  double _offRoute = _leave; // log-probability of being off the route
  LatLng? _lastFix;
  DateTime? _lastAt;

  /// Scale (m) of the mismatch between progress and movement. Larger than
  /// the paper's because phones report ~1 Hz with correlated noise.
  static const _beta = 12.0;
  static const _maxBeam = 12;
  static final double _leave = math.log(0.02);
  static final double _return = math.log(0.15);

  /// Distance at which a fix fits "off route" as well as "on route".
  static const _offRouteMeters = 65.0;

  /// Feeds a filtered fix. Null while nothing on the route is near.
  RouteMatch? add(LatLng p, {double? accuracy, required DateTime at}) {
    final sigma = (accuracy ?? 15).clamp(8.0, 40.0).toDouble();
    final gap = _lastAt == null
        ? 0.0
        : at.difference(_lastAt!).inMilliseconds / 1000;
    // After a long silence (tunnel, phone asleep) the past says little.
    final fresh = _lastFix == null || gap > 120;
    final moved = fresh ? 0.0 : GeoUtils.haversine(_lastFix!, p);
    final previous = fresh ? const <_Hypothesis>[] : _beam;
    final onBefore = previous.fold(
      double.negativeInfinity,
      (double best, h) => math.max(best, h.logP),
    );

    final next = _candidates(p, sigma);
    for (final h in next) {
      final s = _sigmaOf(h.leg, sigma);
      final emission = -0.5 * math.pow(h.offset / s, 2) - math.log(s);
      var arrive = previous.isEmpty
          // Nothing known yet: people open trip mode at the beginning.
          ? (_legs[from].start - h.along) / 4000
          : _offRoute + _return;
      for (final q in previous) {
        final progress = h.along - q.along;
        final mismatch = progress >= -20
            ? (progress - moved).abs()
            // Trips do not run backwards; GPS noise does, a little.
            : progress.abs() * 2 + moved;
        arrive = math.max(arrive, q.logP - mismatch / _beta);
      }
      h.logP = arrive + emission;
    }

    final off =
        math.max(previous.isEmpty ? _leave : _offRoute, onBefore + _leave) -
        0.5 * math.pow(_offRouteMeters / (sigma + 10), 2) -
        math.log(sigma + 10);

    next.sort((a, b) => b.logP.compareTo(a.logP));
    final beam = next.take(_maxBeam).toList();
    final top = math.max(off, beam.isEmpty ? off : beam.first.logP);
    // Normalise: only the ratios matter, and they must not underflow.
    var total = math.exp(off - top);
    for (final h in beam) {
      h.logP -= top;
      total += math.exp(h.logP);
    }
    _offRoute = math.max(off - top, -40);
    _beam = beam;
    _lastFix = p;
    _lastAt = at;
    if (beam.isEmpty) return null;
    final best = beam.first;
    return RouteMatch(
      legIndex: best.leg,
      alongLeg: best.alongLeg,
      point: best.point,
      offset: best.offset,
      confidence: math.exp(best.logP) / total,
      onRoute: best.logP >= _offRoute,
    );
  }

  double _sigmaOf(int leg, double sigma) => sigma + _legs[leg].slack;

  /// The closest point of every stretch of the route within reach.
  List<_Hypothesis> _candidates(LatLng p, double sigma) {
    final out = <_Hypothesis>[];
    for (var l = from; l < _legs.length; l++) {
      final leg = _legs[l];
      final reach = _sigmaOf(l, sigma) * 5;
      _Hypothesis? run;
      for (var i = 1; i < leg.path.length; i++) {
        final a = leg.path[i - 1], b = leg.path[i];
        final r = GeoUtils.projectOnSegment(p, a, b);
        if (r.distance > reach) {
          if (run != null) out.add(run);
          run = null;
          continue;
        }
        if (run != null && r.distance >= run.offset) {
          // Moving away again: close this stretch once it is a new one.
          if (leg.cum[i] - run.alongLeg > 80) {
            out.add(run);
            run = null;
          }
          if (run != null) continue;
        }
        final along = leg.cum[i - 1] + (leg.cum[i] - leg.cum[i - 1]) * r.t;
        run = _Hypothesis(
          l,
          leg.start + along,
          along,
          GeoUtils.lerp(a, b, r.t),
          r.distance,
        );
      }
      if (run != null) out.add(run);
    }
    return out;
  }
}
