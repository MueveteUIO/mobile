import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../profile/application/settings_controller.dart';
import '../../tracking/domain/trip_tracker.dart';
import '../domain/itinerary.dart';
import '../domain/rider_choice.dart';
import '../domain/service_times.dart';

/// What the app has learned from this rider. It lives only on the phone.
///
/// The models are updated in place, on purpose without notifying: a trip in
/// progress must not be planned again under the rider's feet. The next
/// search uses what was learned.
class Learning {
  Learning(this._save, {LearnedTimes? times, RiderChoice? choice})
    : times = times ?? LearnedTimes(),
      choice = choice ?? RiderChoice();

  final void Function(String key, String json) _save;
  final LearnedTimes times;
  final RiderChoice choice;

  static const timesKey = 'learning.times';
  static const choiceKey = 'learning.choice';

  void tripChosen(Itinerary chosen, List<Itinerary> shown) {
    choice.learn(chosen, shown);
    _save(choiceKey, jsonEncode(choice.weights));
  }

  void ridesFinished(Itinerary trip, List<RideObservation> rides) {
    if (rides.isEmpty) return;
    for (final r in rides) {
      final leg = trip.legs[r.legIndex];
      final line = leg.line;
      if (line == null) continue;
      times.learnRide(
        line,
        r.startedAt,
        // The plan already included what was learned; compare with the
        // timetable, or the correction would eat itself.
        planned: r.planned * (1 / times.rideFactor(line, trip.departAt)),
        observed: r.observed,
      );
      if (r.waited case final waited?) {
        final now = times.waitSeconds(line, trip.departAt);
        final timetable = times.base.waitSeconds(line, trip.departAt);
        times.learnWait(
          line,
          r.startedAt,
          planned: leg.wait * (timetable / now),
          observed: waited,
        );
      }
    }
    _save(timesKey, jsonEncode(times.toJson()));
  }
}

final learningProvider = Provider<Learning>((ref) {
  final prefs = ref.watch(sharedPreferencesProvider);
  T? read<T>(String key) {
    try {
      final v = jsonDecode(prefs.getString(key) ?? 'null');
      return v is T ? v : null;
    } on FormatException {
      return null; // a damaged store only costs what was learned
    }
  }

  final times = read<Map<String, Object?>>(Learning.timesKey);
  final weights = read<List<Object?>>(Learning.choiceKey);
  return Learning(
    prefs.setString,
    times: times == null ? null : LearnedTimes.fromJson(times),
    choice: RiderChoice([
      for (final w in weights ?? const [])
        if (w is num) w.toDouble(),
    ]),
  );
});
