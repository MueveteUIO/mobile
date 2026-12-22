import 'package:latlong2/latlong.dart';

import '../../../core/geo/geo.dart';
import '../../../data/models/models.dart';
import '../../routing/application/trip_progress.dart';
import '../../routing/domain/routing.dart';
import '../domain/trip_tracker.dart';

/// What the rider has to know now, looking at the phone or not.
enum TripCue {
  /// Two stops left.
  prepare,

  /// The next stop is the one.
  getOff,

  /// This is the stop: the GPS came back (a tunnel) with the bus already at
  /// it, too late for the other two.
  here,
}

/// A [TripCue] and the stop to get off at.
typedef TripAlert = ({TripCue cue, Stop stop});

/// Moves a trip forward, fix by fix or by hand. Trip mode and the replay of
/// a recorded trip run this same class, so a trip that failed on the bus
/// fails again on the desk.
class TripFollower {
  TripFollower(this.itinerary)
    : plan = TripPlan(itinerary),
      _tracker = TripTracker(itinerary);

  Itinerary itinerary;
  TripPlan plan;
  final TripTracker _tracker;

  /// Distance along its leg's path of each ride step's stop (cached).
  final Map<int, double> _alongTarget = {};

  int _step = 0;

  /// Steps completed; the length of [plan] once arrived.
  int get step => _step;

  /// Latest answer of the tracker; null until the first usable fix.
  TripUpdate? live;

  bool get done => _step >= plan.length;
  TripStep? get current => done ? null : plan.steps[_step];

  /// Set when the last fix jumped over the whole warning.
  Stop? _here;

  /// What to tell the rider at the current step.
  TripAlert? get alert {
    if (_here case final stop?) return (cue: TripCue.here, stop: stop);
    final step = current;
    if (step == null || step.kind != TripStepKind.ride) return null;
    final stop = itinerary.legs[step.legIndex].to;
    return switch (step.remainingInLeg) {
      2 => (cue: TripCue.prepare, stop: stop),
      1 => (cue: TripCue.getOff, stop: stop),
      _ => null,
    };
  }

  /// Takes a fix and returns the steps it completed. One fix can be past
  /// several stops (GPS lost in a tunnel, a fast Ecovía).
  List<TripStep> add(LatLng p, {double? accuracy, required DateTime at}) {
    live = _tracker.add(p, accuracy: accuracy, at: at);
    final from = _step;
    while (!done && _passed(p)) {
      _step++;
    }
    final passed = plan.steps.sublist(from, _step);
    if (passed.isNotEmpty) {
      // The first of them was announced when it became the current one.
      _here = passed
          .skip(1)
          .where((s) => s.kind == TripStepKind.ride && s.remainingInLeg == 1)
          .lastOrNull
          ?.target;
    }
    return passed;
  }

  /// The rider says the current step is done.
  void advance() {
    if (done) return;
    _here = null;
    _step++;
  }

  /// The same route planned again: only its times changed.
  void retime(Itinerary it) {
    itinerary = it;
    plan = TripPlan(it);
    _step = _step.clamp(0, plan.length);
  }

  /// Ends the trip and returns what each ride took, to learn from.
  List<RideObservation> finish() {
    _tracker.finish();
    return _tracker.takeObservations();
  }

  /// Whether the rider at [p] has already reached the current step.
  bool _passed(LatLng p) {
    final step = plan.steps[_step];
    if (step.kind == TripStepKind.board) {
      return live?.legIndex == step.legIndex && live!.aboard;
    }
    if (GeoUtils.haversine(p, step.target.position) < 60) return true;
    // The transit leg that can prove it: the one being ridden or, while
    // walking to a stop, the one about to be boarded (the rider got on
    // without a fix near the stop, or forgot to tap).
    final leg = switch (step.kind) {
      TripStepKind.ride => step.legIndex,
      _ =>
        _step + 1 < plan.steps.length &&
                plan.steps[_step + 1].kind == TripStepKind.board
            ? plan.steps[_step + 1].legIndex
            : null,
    };
    if (leg == null) return false;
    // The tracker knows which pass of a looping route this is.
    final now = live;
    if (now == null || !now.onRoute || now.legIndex != leg) return false;
    final path = itinerary.legs[leg].path;
    final target = _alongTarget[_step] ??=
        GeoUtils.snapToPolyline(step.target.position, path)?.along ?? 0;
    // On the bus a stop counts once the rider is beyond it along the
    // route, even if no fix landed within 60 m of it.
    return step.kind == TripStepKind.ride
        ? now.alongLeg >= target - 20
        : now.alongLeg >= target + 100;
  }
}
