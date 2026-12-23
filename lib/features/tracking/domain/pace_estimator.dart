import 'dart:math' as math;

/// Live estimate of how many seconds a vehicle takes per metre.
///
/// A conjugate (gamma) update: the timetable counts as [priorMeters] already
/// observed at the planned pace, and every stretch actually travelled adds to
/// it. Old stretches fade with [halfLife], so a jam shows within a couple of
/// minutes and is forgotten after it clears. Stops at red lights and at bus
/// stops are part of the pace on purpose: they are part of the trip.
class PaceEstimator {
  PaceEstimator({
    required this.plannedPace,
    this.priorMeters = 700,
    this.halfLife = const Duration(minutes: 5),
    this.reachMeters = 2500,
  }) : assert(plannedPace > 0);

  /// Planned seconds per metre.
  final double plannedPace;
  final double priorMeters;
  final Duration halfLife;

  /// How far ahead (m) today's traffic says something about the road.
  final double reachMeters;

  double _seconds = 0;
  double _meters = 0;

  /// Adds [meters] of progress made in [elapsed].
  void observe(double meters, Duration elapsed) {
    final dt = elapsed.inMilliseconds / 1000;
    if (dt <= 0) return;
    final keep = math.pow(0.5, dt / halfLife.inSeconds).toDouble();
    _seconds = _seconds * keep + dt;
    _meters = _meters * keep + math.max(0, meters);
  }

  /// Seconds per metre here and now.
  double get pace =>
      (plannedPace * priorMeters + _seconds) / (priorMeters + _meters);

  /// Time to cover [meters] from here. The deviation from the plan fades
  /// with distance: ∫(p₀ + (p−p₀) e^(−x/L))dx.
  Duration timeFor(double meters) {
    final x = math.max(0.0, meters);
    final extra =
        (pace - plannedPace) * reachMeters * (1 - math.exp(-x / reachMeters));
    return Duration(milliseconds: ((plannedPace * x + extra) * 1000).round());
  }
}
