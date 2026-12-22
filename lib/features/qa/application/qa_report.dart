import '../../../core/widgets/formatters.dart';
import '../../map/application/location_controller.dart';
import '../../map/application/location_filter.dart';
import '../../routing/application/trip_progress.dart';
import '../../routing/domain/itinerary.dart';
import '../../tracking/application/trip_follower.dart';
import '../domain/trip_recording.dart';

/// One ride: what the app saw against what the rider marked.
class RideReport {
  RideReport(this.leg);

  final Leg leg;

  /// When the app noticed the boarding, and how.
  DateTime? boarded;
  StepBy? boardedBy;
  final Map<TripCue, DateTime> cues = {};

  DateTime? markedOn;
  DateTime? markedOff;

  /// How late the app noticed the boarding.
  Duration? get boardingDelay =>
      markedOn == null ? null : boarded?.difference(markedOn!);

  /// How long before getting off the last call sounded.
  Duration? get warning {
    final last = cues[TripCue.getOff] ?? cues[TripCue.here];
    return last == null ? null : markedOff?.difference(last);
  }
}

/// How the current code does on a recorded trip: the fixes go again through
/// the same filter and the same [TripFollower] as on the bus.
class QaReport {
  QaReport(TripRecording recording) {
    final trip = recording.start?.trip;
    final follower = trip == null ? null : TripFollower(trip);
    if (trip != null) {
      for (final (i, leg) in trip.legs.indexed) {
        if (leg.type == LegType.ride) _byLeg[i] = RideReport(leg);
      }
    }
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
          final before = follower.step;
          follower.add(state.position!, accuracy: state.accuracy, at: e.at);
          _moved(follower, before, e.at, StepBy.gps);
          if (follower.live case final live? when arrivedAt == null) {
            _expected.add((e.at, live.arrival));
            if (!live.onRoute) _offRoute++;
          }
        case QaStep(by: != StepBy.gps) when follower != null:
          final before = follower.step;
          while (follower.step < e.to && !follower.done) {
            follower.advance();
          }
          _moved(follower, before, e.at, e.by);
        case QaMarked(mark: QaMark.boarded):
          rides.elementAtOrNull(on++)?.markedOn = e.at;
        case QaMarked(mark: QaMark.alighted):
          rides.elementAtOrNull(off++)?.markedOff = e.at;
        case QaMarked(:final text):
          notes.add((e.at, text));
        case QaScreen():
          _screenOn = e.on;
        case QaStart() || QaStep():
          break;
      }
    }
    _intervals.sort();
    _accuracies.sort();
  }

  final Map<int, RideReport> _byLeg = {};
  List<RideReport> get rides => _byLeg.values.toList();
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

  void _moved(TripFollower f, int before, DateTime at, StepBy by) {
    if (f.step == before) return;
    for (final s in f.plan.steps.sublist(before, f.step)) {
      if (s.kind != TripStepKind.board) continue;
      _byLeg[s.legIndex]!
        ..boarded = at
        ..boardedBy = by;
    }
    if (f.alert case final alert?) {
      rides
              .where((r) => r.leg.to.id == alert.stop.id)
              .lastOrNull
              ?.cues[alert.cue] =
          at;
    }
    if (f.done) arrivedAt ??= at;
  }

  /// The report as label and value, for the phone and the terminal.
  List<(String, String)> get rows => [
    for (final r in rides) ...[
      (
        'Subida a ${lineLabel(r.leg.line!)}',
        switch ((r.boarded, r.boardingDelay)) {
          (null, _) => 'no la vio',
          (final at?, null) => '${Fmt.time(at)}, ${_by(r.boardedBy)}',
          (_, final d?) =>
            '${_seconds(d)} ${d.isNegative ? 'antes' : 'después'} de tu marca, '
                '${_by(r.boardedBy)}',
        },
      ),
      (
        'Aviso para ${r.leg.to.name}',
        switch ((r.cues[TripCue.getOff] ?? r.cues[TripCue.here], r.warning)) {
          (null, _) => 'no sonó',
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

  static String _by(StepBy? by) => switch (by) {
    StepBy.gps => 'por GPS',
    StepBy.rider => 'con el botón',
    _ => 'simulada',
  };

  static String _seconds(Duration d) {
    final s = d.inSeconds.abs();
    return s < 100 ? '$s s' : '${(s / 60).round()} min';
  }
}
