import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/providers.dart';
import '../../live/application/live.dart';
import '../../profile/application/settings_controller.dart';
import '../../tracking/domain/trip_tracker.dart';
import '../domain/itinerary.dart';
import '../domain/rider_choice.dart';
import '../domain/service_times.dart';

/// Sends a finished ride to the community. Null while the rider has not
/// agreed or there is no API.
typedef ShareRide = Future<void> Function({
  required String lineId,
  required String bucket,
  required Duration planned,
  required Duration observed,
  Duration? plannedWait,
  Duration? waited,
});

/// What the app has learned from this rider. It lives on the phone; only
/// with permission each ride also helps everybody's times.
///
/// The models are updated in place, on purpose without notifying: a trip in
/// progress must not be planned again under the rider's feet. The next
/// search uses what was learned.
class Learning {
  Learning(this._save, {LearnedTimes? times, RiderChoice? choice, this.share})
    : times = times ?? LearnedTimes(),
      choice = choice ?? RiderChoice();

  final void Function(String key, String json) _save;
  final LearnedTimes times;
  final RiderChoice choice;
  final ShareRide? Function()? share;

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
      // The plan already included what was learned; compare with the
      // timetable, or the correction would eat itself.
      final planned = r.planned * (1 / times.rideFactor(line, trip.departAt));
      final plannedWait =
          leg.wait *
          (times.base.waitSeconds(line, trip.departAt) /
              times.waitSeconds(line, trip.departAt));
      times.learnRide(
        line,
        r.startedAt,
        planned: planned,
        observed: r.observed,
      );
      if (r.waited case final waited?) {
        times.learnWait(
          line,
          r.startedAt,
          planned: plannedWait,
          observed: waited,
        );
      }
      if (share?.call() case final send?) {
        unawaited(
          send(
            lineId: line.id,
            bucket: timeBucket(r.startedAt),
            planned: planned,
            observed: r.observed,
            plannedWait: r.waited == null ? null : plannedWait,
            waited: r.waited,
          ).onError((e, _) => debugPrint('Ride not shared: $e')),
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
  final community = ref.watch(communityTimesProvider);
  return Learning(
    prefs.setString,
    times: LearnedTimes.fromJson(times ?? const {}, community: community),
    share: () => ref.read(settingsProvider).shareRides
        ? ref.read(mueveteApiProvider)?.ride
        : null,
    choice: RiderChoice([
      for (final w in weights ?? const [])
        if (w is num) w.toDouble(),
    ]),
  );
});
