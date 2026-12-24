import '../../../core/widgets/formatters.dart';
import '../../../data/models/models.dart' show Stop;
import '../../map/application/location_controller.dart';
import '../../map/application/location_filter.dart';
import '../../routing/application/trip_progress.dart';
import '../../routing/domain/routing.dart';
import '../../tracking/application/trip_follower.dart';
import '../domain/trip_recording.dart';

/// One ride: what the app saw against what the rider marked.
class RideReport {
  RideReport(this.leg, {this.aboard = false});

  final Leg leg;

  /// The plan was made on this bus: there is no boarding to notice.
  final bool aboard;

  /// When the app noticed the boarding, and how.
  DateTime? boarded;
  StepBy? boardedBy;
  final Map<TripCue, DateTime> cues = {};

  /// When the app said that the stop was left behind.
  DateTime? missed;

  DateTime? markedOn;
  DateTime? markedOff;

  /// How late the app noticed the boarding.
  Duration? get boardingDelay =>
      markedOn == null ? null : boarded?.difference(markedOn!);

  /// The last call to get off.
  DateTime? get lastCall =>
      cues[TripCue.getOff] ?? cues[TripCue.here] ?? cues[TripCue.otherBus];

  /// How long before getting off [lastCall] sounded.
  Duration? get warning =>
      lastCall == null ? null : markedOff?.difference(lastCall!);
}

/// How the current code does on a recorded trip: the fixes go again through
/// the same filter and the same [TripFollower] as on the bus.
class QaReport {
  /// With [walks], the walks are made again on the way as in the app.
  QaReport(TripRecording recording, {WalkRouter? walks})
    : _start = recording.start {
    final trip = recording.start?.trip;
    final follower = trip == null ? null : TripFollower(trip, walks: walks);
    if (trip != null) _follows(trip);
    final filter = LocationFilter();
    var state = const LocationState();
    var on = 0, off = 0;
    for (final e in recording.events) {
      switch (e) {
        case QaFix():
          _fix(e);
          state = state.after(
            LocationFix(
              e.position,
              accuracy: e.accuracy,
              speed: e.speed,
              heading: e.heading,
              time: e.time,
            ),
            filter,
            e.at,
          );
          if (follower == null) continue;
          final passed = follower.add(
            state.position!,
            accuracy: state.accuracy,
            at: e.at,
          );
          _follows(follower.itinerary);
          _moved(follower, passed, e.at, StepBy.gps);
          if (follower.missed case final stop?) {
            _rideTo(stop)?.missed ??= e.at;
          }
          if (follower.live case final live? when arrivedAt == null) {
            _expected.add((e.at, live.arrival));
            if (!live.onRoute) _offRoute++;
          }
        case QaStep(by: StepBy.clock) when follower != null:
          _moved(follower, follower.tick(e.at), e.at, StepBy.clock);
        case QaStep(by: != StepBy.gps) when follower != null:
          final passed = <TripStep>[];
          while (follower.step < e.to && !follower.done) {
            passed.add(follower.current!);
            follower.advance(at: e.at);
          }
          _moved(follower, passed, e.at, e.by);
        case QaRoute(:final trip) when follower != null:
          // On a bus that today's code still follows, changing the plan was a
          // mistake of the code of that day. A plan that begins on another bus
          // is the rider's doing.
          if (follower.onWheels && !follower.lost && !trip.startsAboard) {
            continue;
          }
          follower.follow(trip);
          _follows(trip);
          // The app says where to get off along with the new plan.
          if (trip.startsAboard) {
            _rideTo(trip.legs.first.to)?.cues[TripCue.otherBus] = e.at;
          }
        case QaMarked(mark: QaMark.boarded):
          rides.elementAtOrNull(on++)?.markedOn = e.at;
        case QaMarked(mark: QaMark.alighted):
          rides.elementAtOrNull(off++)?.markedOff = e.at;
        case QaMarked(:final text):
          notes.add((e.at, text));
        case QaScreen():
          _screenOn = e.on;
        case QaStart() || QaStep() || QaRoute():
          break;
      }
    }
    _intervals.sort();
    _accuracies.sort();
  }

  final QaStart? _start;

  /// The rides that happened, then those the trip still has.
  List<RideReport> rides = [];
  final Map<int, RideReport> _byLeg = {};
  Itinerary? _trip;

  final List<(DateTime, String)> notes = [];

  DateTime? arrivedAt;
  final List<(DateTime, DateTime)> _expected = [];
  int _offRoute = 0;

  int fixes = 0;
  Duration longestGap = Duration.zero;

  /// The screen was off during [longestGap].
  bool gapScreenOff = false;
  DateTime? _lastFix;
  bool _screenOn = true;
  final List<Duration> _intervals = [];
  final List<double> _accuracies = [];

  Duration? get interval => _middle(_intervals);
  double? get accuracy => _middle(_accuracies);
  double? get offRoute =>
      _expected.isEmpty ? null : _offRoute / _expected.length;

  static T? _middle<T>(List<T> sorted) =>
      sorted.isEmpty ? null : sorted[sorted.length ~/ 2];

  /// Average error of the arrival time shown along the trip.
  Duration? get arrivalError {
    final end = arrivedAt;
    if (end == null || _expected.isEmpty) return null;
    final sum = _expected.fold(
      0,
      (acc, e) => acc + e.$2.difference(end).inSeconds.abs(),
    );
    return Duration(seconds: sum ~/ _expected.length);
  }

  void _fix(QaFix e) {
    fixes++;
    if (e.accuracy case final a?) _accuracies.add(a);
    if (_lastFix case final last?) {
      final gap = e.at.difference(last);
      _intervals.add(gap);
      if (gap > longestGap) {
        longestGap = gap;
        gapScreenOff = !_screenOn;
      }
    }
    _lastFix = e.at;
  }

  /// Keeps the report of each ride when the trip changes on the way.
  void _follows(Itinerary trip) {
    if (identical(trip, _trip)) return;
    _trip = trip;
    _byLeg.clear();
    final before = rides;
    rides = [
      for (final r in before)
        if (r.boarded != null || r.markedOn != null || r.aboard) r,
    ];
    // The ride marked as begun was on this other bus.
    final taken = trip.startsAboard ? rides.lastOrNull : null;
    final other = taken?.boarded == null && taken?.markedOff == null;
    if (taken != null && other) rides.removeLast();
    for (final (i, leg) in trip.legs.indexed) {
      if (leg.type != LegType.ride) continue;
      final known = before
          .where(
            (r) =>
                r.leg.line?.id == leg.line?.id &&
                r.leg.from.id == leg.from.id &&
                r.leg.to.id == leg.to.id,
          )
          .lastOrNull;
      final ride = _byLeg[i] =
          known ??
          (RideReport(leg, aboard: i == 0 && trip.startsAboard)
            ..markedOn = i == 0 && other ? taken?.markedOn : null);
      if (!rides.contains(ride)) rides.add(ride);
    }
  }

  void _moved(TripFollower f, List<TripStep> passed, DateTime at, StepBy by) {
    if (passed.isEmpty) return;
    for (final s in passed) {
      if (s.kind != TripStepKind.board) continue;
      _byLeg[s.legIndex]!
        ..boarded = at
        ..boardedBy = by;
    }
    if (f.alert case final alert?) {
      _rideTo(alert.stop)?.cues[alert.cue] = at;
    }
    if (f.done) arrivedAt ??= at;
  }

  RideReport? _rideTo(Stop stop) =>
      rides.where((r) => r.leg.to.id == stop.id).lastOrNull;

  /// The report as label and value, for the phone and the terminal.
  List<(String, String)> get rows => [
    for (final r in rides) ...[
      (
        'Subida a ${lineLabel(r.leg.line!)}',
        switch ((r.boarded, r.boardingDelay)) {
          _ when r.aboard => 'no era el bus del plan',
          (null, _) => 'no la vio',
          (final at?, null) => '${Fmt.time(at)}, ${_by(r.boardedBy)}',
          (_, final d?) =>
            '${_seconds(d)} ${d.isNegative ? 'antes' : 'después'} de tu marca, '
                '${_by(r.boardedBy)}',
        },
      ),
      (
        'Aviso para ${r.leg.to.name}',
        switch ((r.lastCall, r.warning)) {
          (null, _) => switch (r.missed) {
            final at? => 'tarde, a las ${Fmt.time(at)}',
            _ => 'no sonó',
          },
          (final at?, null) => Fmt.time(at),
          (_, final d?) =>
            '${_seconds(d)} ${d.isNegative ? 'tarde' : 'antes de bajarte'}',
        },
      ),
    ],
    if (arrivalError case final e?)
      ('Hora de llegada', 'error medio de ${_seconds(e)}'),
    if (offRoute case final o?)
      ('Fuera de la ruta', '${(o * 100).round()} % del viaje'),
    if (interval case final i?)
      (
        'GPS',
        'una lectura cada ${_seconds(i)}'
            '${accuracy == null ? '' : ', ±${accuracy!.round()} m'}',
      ),
    if (longestGap > const Duration(seconds: 10))
      (
        'Hueco más largo',
        '${_seconds(longestGap)}${gapScreenOff ? ', con la pantalla apagada' : ''}',
      ),
    for (final (at, text) in notes) ('Nota de las ${Fmt.time(at)}', text),
  ];

  /// [rows] to paste in a message.
  String get text => [
    if (_start case final s?)
      '${s.title}, ${Fmt.dayMonth(s.at)}, ${Fmt.time(s.at)} (${s.build})',
    for (final (label, value) in rows) '$label: $value',
  ].join('\n');

  static String _by(StepBy? by) => switch (by) {
    StepBy.gps => 'por GPS',
    StepBy.rider => 'con el botón',
    StepBy.clock => 'por horario',
    _ => 'simulada',
  };

  static String _seconds(Duration d) {
    final s = d.inSeconds.abs();
    return s < 100 ? '$s s' : '${(s / 60).round()} min';
  }
}
