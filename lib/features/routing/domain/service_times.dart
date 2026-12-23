import 'dart:math' as math;

import '../../../data/api/muevete_api.dart';
import '../../../data/models/models.dart';

/// How long the network really takes, as the planner sees it.
abstract interface class ServiceTimes {
  /// Multiplier over the timetable's running time.
  double rideFactor(TransitLine line, DateTime at);

  /// Expected wait (seconds) for a rider who arrives without looking at the
  /// clock.
  double waitSeconds(TransitLine line, DateTime at);
}

/// The published frequency corrected for irregular service.
///
/// With buses every H minutes the mean wait is H/2 only if they come evenly.
/// Riders fall more often in the long gaps, so E[W] = H/2 × (1 + CV²), with CV
/// the coefficient of variation of the headway (Osuna & Newell, 1972).
class TimetableTimes implements ServiceTimes {
  const TimetableTimes();

  /// Assumed CV by mode: starting values, not measurements. What riders
  /// observe replaces them (see [LearnedTimes]).
  static double headwayCv(TransitMode mode) => switch (mode) {
    TransitMode.metro => 0.1,
    TransitMode.trolebus || TransitMode.ecovia => 0.4,
    TransitMode.corredor || TransitMode.alimentador => 0.5,
    _ => 0.65,
  };

  @override
  double rideFactor(TransitLine line, DateTime at) => 1;

  @override
  double waitSeconds(TransitLine line, DateTime at) {
    final cv = headwayCv(line.mode);
    return line.headway.minutesAt(at) * 30 * (1 + cv * cv);
  }
}

/// What to expect where several [lines] do the same ride: one takes whichever
/// comes first, except those so slow that it pays to let them go by
/// (Chriqui & Robillard, 1975).
///
/// The lines taken, the wait and the ride on average, in seconds.
({List<T> taken, double wait, double ride}) whicheverFirst<T>(
  Iterable<({T line, double wait, double ride})> lines,
) {
  final taken = <T>[];
  var rate = 0.0, weighted = 0.0;
  for (final l in lines.toList()..sort((a, b) => a.ride.compareTo(b.ride))) {
    if (rate > 0 && l.ride >= (1 + weighted) / rate) break;
    final often = 1 / math.max(1.0, l.wait);
    taken.add(l.line);
    rate += often;
    weighted += l.ride * often;
  }
  return rate == 0
      ? (taken: taken, wait: 0, ride: 0)
      : (taken: taken, wait: 1 / rate, ride: weighted / rate);
}

/// Part of the week with similar traffic.
String timeBucket(DateTime at) {
  final day = switch (dayKind(at)) {
    DayKind.saturday => 'sab',
    DayKind.sunday => 'dom',
    DayKind.weekday => 'lab',
  };
  final part = switch (at.hour) {
    < 6 => 'madrugada',
    < 9 => 'pico-am',
    < 12 => 'manana',
    < 15 => 'mediodia',
    < 17 => 'tarde',
    < 20 => 'pico-pm',
    _ => 'noche',
  };
  return '$day.$part';
}

/// Running mean with fading memory.
class _Ratio {
  _Ratio([this.weight = 0, this.mean = 0]);

  double weight;
  double mean;

  void add(double x) {
    // Two months of commuting count; last year's traffic does not.
    weight = math.min(weight, 60) + 1;
    mean += (x - mean) / weight;
  }
}

/// Learns from finished rides and waits.
///
/// Each observation is a ratio against the plan. Running times are averaged
/// in log space, so twice as slow and twice as fast weigh the same. Waits are
/// averaged as they are: they are close to exponential, and the mean of their
/// logarithm would promise a bus in about half the real time.
///
/// Estimates are shrunk through a hierarchy (network → mode → line → line at
/// this time of day). A line with n rides keeps n/(n+k) of its own mean and
/// borrows the rest from its mode, so a new line starts from what its mode
/// does and one odd trip does not move the plan.
///
/// Upwards a line counts for one at most, however often it is ridden: a daily
/// commute says a lot about that bus and little about the other 197. The
/// Metro shares no street with them, so it neither teaches nor learns there.
///
/// What everybody measured on that line at that time ([community]) enters
/// just above the rider's own last level, weighed by how many rides back it.
class LearnedTimes implements ServiceTimes {
  LearnedTimes({this.base = const TimetableTimes(), this.community = const {}});

  factory LearnedTimes.fromJson(
    Map<String, Object?> json, {
    ServiceTimes base = const TimetableTimes(),
    Map<String, LineTime> community = const {},
  }) {
    final out = LearnedTimes(base: base, community: community);
    for (final e in json.entries) {
      if (e.value case [final num w, final num m]
          when w > 0 &&
              w.isFinite &&
              m.abs() < 6 &&
              // Older versions also kept the levels above the line.
              e.key.split('/').length > 2) {
        out._ratios[e.key] = _Ratio(w.toDouble(), m.toDouble());
      }
    }
    return out;
  }

  final ServiceTimes base;

  /// By "line/time of day".
  final Map<String, LineTime> community;
  final Map<String, _Ratio> _ratios = {};

  /// What each mode does, by "kind/mode"; null after something new.
  Map<String, double>? _modes;

  /// Rides a line needs to weigh as much as its mode.
  static const _k = 4.0;

  /// The same between modes and network, counted in lines and in modes.
  static const _kAbove = 1.0;

  Map<String, Object?> toJson() => {
    for (final e in _ratios.entries)
      e.key: [
        double.parse(e.value.weight.toStringAsFixed(2)),
        double.parse(e.value.mean.toStringAsFixed(4)),
      ],
  };

  static List<String> _levels(String kind, TransitLine line, DateTime at) => [
    '$kind/${line.mode.name}/${line.id}',
    '$kind/${line.mode.name}/${line.id}/${timeBucket(at)}',
  ];

  Map<String, double> _aboveLines() {
    final own = <String, ({double lines, double sum})>{};
    for (final MapEntry(:key, value: r) in _ratios.entries) {
      final parts = key.split('/');
      if (parts.length != 3) continue;
      final mode = '${parts[0]}/${parts[1]}';
      final was = own[mode] ?? (lines: 0.0, sum: 0.0);
      final counts = r.weight / (r.weight + _k);
      own[mode] = (lines: was.lines + counts, sum: was.sum + counts * r.mean);
    }
    bool onStreets(String mode) => !mode.endsWith('/${TransitMode.metro.name}');
    double network(String kind) {
      var modes = 0.0, sum = 0.0;
      for (final MapEntry(:key, value: m) in own.entries) {
        if (!key.startsWith('$kind/') || !onStreets(key)) continue;
        final counts = m.lines / (m.lines + _kAbove);
        modes += counts;
        sum += counts * m.sum / m.lines;
      }
      return sum / (modes + _kAbove);
    }

    return {
      for (final kind in ['ride', 'wait'])
        for (final mode in TransitMode.values)
          if ('$kind/${mode.name}' case final key)
            key:
                ((own[key]?.sum ?? 0) +
                    (onStreets(key) ? _kAbove * network(kind) : 0)) /
                ((own[key]?.lines ?? 0) + _kAbove),
    };
  }

  void _learn(
    String kind,
    TransitLine line,
    DateTime at,
    Duration planned,
    Duration observed,
  ) {
    if (planned.inSeconds < 30 || observed.inSeconds <= 0) return;
    final ratio = observed.inSeconds / planned.inSeconds;
    final wait = kind == 'wait';
    // Beyond this it was something else (a stop for lunch, a taxi).
    if (ratio > (wait ? 6 : 4) || (!wait && ratio < 0.25)) return;
    final x = wait ? ratio - 1 : math.log(ratio);
    for (final key in _levels(kind, line, at)) {
      (_ratios[key] ??= _Ratio()).add(x);
    }
    _modes = null;
  }

  void learnRide(
    TransitLine line,
    DateTime at, {
    required Duration planned,
    required Duration observed,
  }) => _learn('ride', line, at, planned, observed);

  void learnWait(
    TransitLine line,
    DateTime at, {
    required Duration planned,
    required Duration observed,
  }) => _learn('wait', line, at, planned, observed);

  double _factor(String kind, TransitLine line, DateTime at) {
    var estimate = (_modes ??= _aboveLines())['$kind/${line.mode.name}'] ?? 0;
    void blend(double weight, double mean) =>
        estimate = (weight * mean + _k * estimate) / (weight + _k);
    final levels = _levels(kind, line, at);
    for (final key in levels) {
      if (key == levels.last) {
        final all = community['${line.id}/${timeBucket(at)}'];
        final factor = kind == 'wait' ? all?.waitFactor : all?.rideFactor;
        if (all != null && factor != null && factor > 0) {
          // Forty strangers do not outweigh ten rides of your own for ever.
          blend(
            math.min(all.rides, 40).toDouble(),
            kind == 'wait' ? factor - 1 : math.log(factor),
          );
        }
      }
      if (_ratios[key] case final r?) blend(r.weight, r.mean);
    }
    return kind == 'wait' ? math.max(0.2, 1 + estimate) : math.exp(estimate);
  }

  @override
  double rideFactor(TransitLine line, DateTime at) =>
      base.rideFactor(line, at) * _factor('ride', line, at);

  @override
  double waitSeconds(TransitLine line, DateTime at) =>
      base.waitSeconds(line, at) * _factor('wait', line, at);
}
