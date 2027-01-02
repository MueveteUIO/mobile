import 'dart:math' as math;

import 'itinerary.dart';

/// Learns what this rider values from the trips they pick, on the phone.
///
/// A multinomial logit (McFadden, 1974): the chance of choosing a trip falls
/// with its generalized cost Σ wᵢ xᵢ. Every choice is one step of stochastic
/// gradient on the log-likelihood, pulled back toward the starting weights so
/// a few odd choices cannot turn the ranking upside down.
class RiderChoice {
  RiderChoice([List<double>? weights])
    : weights = List.of(
        weights != null &&
                weights.length == start.length &&
                weights.every((w) => w.isFinite && w > 0)
            ? weights
            : start,
      );

  /// Generalized minutes per unit: minute on the bus, minute waiting, minute
  /// walking, transfer, and dime (USD 0.10). Waiting and walking weigh about
  /// twice the ride, as mode-choice studies usually find; the dime puts an hour
  /// at USD 2.40, somewhat less than the minimum wage pays for it: a second
  /// fare is worth it from a quarter of an hour saved. Starting values, to be
  /// replaced by the rider's own.
  static const start = [1.0, 1.8, 2.0, 6.0, 2.5];

  final List<double> weights;

  /// Minutes a bus that may not run has to save to go first: about what it
  /// costs to find out at the stop. Not a taste, so it is not learned.
  static const _doubt = 12.0;

  /// Minutes on foot, in one go, that nobody minds much. From there on each
  /// one counts [_tooFar] more: a walk is to get to the bus, not the trip.
  static const _near = 10.0, _tooFar = 2.0;

  static double _farWalks(Itinerary it) => it.legs.fold(0, (sum, l) {
    if (l.type != LegType.walk) return sum;
    return sum + math.max(0, l.duration.inSeconds / 60 - _near) * _tooFar;
  });

  static const _rate = 0.04;
  static const _pull = 0.02;
  static const _scale = 6.0; // generalized minutes per unit of utility

  static List<double> _features(Itinerary it) {
    var wait = 0.0, walk = 0.0;
    for (final l in it.legs) {
      wait += l.wait.inSeconds / 60;
      if (l.type == LegType.walk) walk += l.duration.inSeconds / 60;
    }
    return [
      it.duration.inSeconds / 60 - wait - walk,
      wait,
      walk,
      it.transfers.toDouble(),
      it.cost * 10,
    ];
  }

  /// Generalized cost in minutes; lower is better for this rider.
  double cost(Itinerary it) {
    final x = _features(it);
    var sum = _farWalks(it);
    for (var i = 0; i < x.length; i++) {
      sum += weights[i] * x[i];
    }
    return it.weakLine == null ? sum : sum + _doubt;
  }

  /// Best first for this rider.
  List<Itinerary> rank(Iterable<Itinerary> options) =>
      options.toList()..sort((a, b) => cost(a).compareTo(cost(b)));

  /// The rider started [chosen] having seen [shown].
  void learn(Itinerary chosen, List<Itinerary> shown) {
    if (shown.length < 2 || !shown.contains(chosen)) return;
    final xs = [for (final it in shown) _features(it)];
    final costs = [for (final it in shown) cost(it) / _scale];
    final low = costs.reduce(math.min);
    final p = [for (final c in costs) math.exp(low - c)];
    final total = p.reduce((a, b) => a + b);
    final picked = xs[shown.indexOf(chosen)];
    for (var i = 0; i < weights.length; i++) {
      var expected = 0.0;
      for (var j = 0; j < xs.length; j++) {
        expected += p[j] / total * xs[j][i];
      }
      // Took more of it than expected → it bothers them less.
      final gradient = (expected - picked[i]) / _scale;
      weights[i] +=
          _rate * start[i] * gradient.clamp(-3, 3) +
          _pull * (start[i] - weights[i]);
      weights[i] = weights[i].clamp(start[i] / 4, start[i] * 4);
    }
  }
}
