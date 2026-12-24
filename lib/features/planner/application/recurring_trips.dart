import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/clock.dart';
import '../../../core/widgets/formatters.dart';
import '../../../data/models/models.dart';
import '../../profile/application/settings_controller.dart';
import '../../routing/application/learning.dart';
import '../../routing/application/places.dart';
import '../../routing/domain/rider_choice.dart';
import '../../routing/domain/routing.dart';

export '../../../core/clock.dart';

/// Spanish one-letter day labels, Monday first (L M X J V S D).
const List<String> kDayLetters = ['L', 'M', 'X', 'J', 'V', 'S', 'D'];
const List<String> kDayNames = [
  'lunes',
  'martes',
  'miércoles',
  'jueves',
  'viernes',
  'sábado',
  'domingo',
];

/// A trip the user repeats on some weekdays, arriving by a given time.
@immutable
class RecurringTrip {
  const RecurringTrip({
    required this.id,
    required this.from,
    required this.to,
    required this.days,
    required this.arriveBy,
    this.criterion,
    this.notify = false,
  });

  final String id;
  final Place from;
  final Place to;

  /// ISO weekdays (DateTime.monday = 1 … DateTime.sunday = 7).
  final Set<int> days;
  final TimeOfDay arriveBy;

  /// Null takes what suits this rider best, as the results do (`RiderChoice`).
  final RouteCriterion? criterion;
  final bool notify;

  RecurringTrip copyWith({
    Place? from,
    Place? to,
    Set<int>? days,
    TimeOfDay? arriveBy,
    bool? notify,
  }) => RecurringTrip(
    id: id,
    from: from ?? this.from,
    to: to ?? this.to,
    days: days ?? this.days,
    arriveBy: arriveBy ?? this.arriveBy,
    criterion: criterion,
    notify: notify ?? this.notify,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'from': from.toJson(),
    'to': to.toJson(),
    'days': (days.toList()..sort()),
    'arriveBy': arriveBy.hour * 60 + arriveBy.minute,
    'prefer': ?criterion?.name,
    'notify': notify,
  };

  static RecurringTrip? tryFromJson(Object? raw) {
    if (raw is! Map) return null;
    final from = Place.tryFromJson(raw['from']);
    final to = Place.tryFromJson(raw['to']);
    final id = raw['id'];
    final minutes = raw['arriveBy'];
    if (from == null || to == null || id is! String || minutes is! int) {
      return null;
    }
    return RecurringTrip(
      id: id,
      from: from,
      to: to,
      days: {
        if (raw['days'] case final List<Object?> l)
          for (final d in l)
            if (d is int && d >= 1 && d <= 7) d,
      },
      arriveBy: TimeOfDay(hour: (minutes ~/ 60) % 24, minute: minutes % 60),
      criterion:
          RouteCriterion.values.asNameMap()[raw['prefer'] ??
              // Until December 2026 every trip was saved as the fastest one,
              // whether or not anybody asked for it.
              (raw['criterion'] == 'fastest' ? null : raw['criterion'])],
      notify: raw['notify'] == true,
    );
  }

  /// Next date-time (from [now]) at which the user wants to arrive, on any of
  /// its days or only on [weekday]. Classes and offices close on holidays:
  /// only who also travels on Sundays goes.
  DateTime? nextArrival(DateTime now, {int? weekday}) {
    // Christmas and New Year fall on the same weekday, a week apart.
    for (var i = 0; i < 22; i++) {
      final day = DateTime(now.year, now.month, now.day + i);
      if (!days.contains(day.weekday)) continue;
      if (weekday != null && day.weekday != weekday) continue;
      if (isHoliday(day) && !days.contains(DateTime.sunday)) continue;
      final at = DateTime(
        day.year,
        day.month,
        day.day,
        arriveBy.hour,
        arriveBy.minute,
      );
      if (at.isAfter(now)) return at;
    }
    return null;
  }

  /// "L M X J V" style summary.
  String get daysLabel => [
    for (var d = 1; d <= 7; d++)
      if (days.contains(d)) kDayLetters[d - 1],
  ].join(' ');

  @override
  bool operator ==(Object other) =>
      other is RecurringTrip &&
      jsonEncode(other.toJson()) == jsonEncode(toJson());

  @override
  int get hashCode => jsonEncode(toJson()).hashCode;
}

/// Persisted recurring trips.
class RecurringTripsController extends Notifier<List<RecurringTrip>> {
  static const _key = 'planner.trips';

  @override
  List<RecurringTrip> build() {
    final raw = ref.watch(sharedPreferencesProvider).getString(_key);
    if (raw == null) return const [];
    try {
      final list = jsonDecode(raw);
      if (list is! List) return const [];
      return [for (final e in list) ?RecurringTrip.tryFromJson(e)];
    } on FormatException {
      return const [];
    }
  }

  void _save() => ref
      .read(sharedPreferencesProvider)
      .setString(_key, jsonEncode([for (final t in state) t.toJson()]));

  void upsert(RecurringTrip trip) {
    final i = state.indexWhere((t) => t.id == trip.id);
    state = i < 0
        ? [...state, trip]
        : [...state.take(i), trip, ...state.skip(i + 1)];
    _save();
  }

  void remove(String id) {
    // Not to be offered as something new right after.
    if (byId(id) case final trip?) {
      ref.read(refusedTripsProvider.notifier).refuse(trip);
    }
    state = [
      for (final t in state)
        if (t.id != id) t,
    ];
    _save();
  }

  RecurringTrip? byId(String id) {
    for (final t in state) {
      if (t.id == id) return t;
    }
    return null;
  }
}

/// Trips the rider does not want here: those they deleted, and those the app
/// offered and got a no for.
class RefusedTripsController extends Notifier<List<RecurringTrip>> {
  static const _key = 'trips.refused';
  static const _max = 20;

  @override
  List<RecurringTrip> build() {
    final raw = ref.watch(sharedPreferencesProvider).getStringList(_key);
    try {
      return [
        for (final e in raw ?? const <String>[])
          ?RecurringTrip.tryFromJson(jsonDecode(e)),
      ];
    } on FormatException {
      return const [];
    }
  }

  void refuse(RecurringTrip trip) {
    state = [trip, ...state].take(_max).toList();
    ref.read(sharedPreferencesProvider).setStringList(_key, [
      for (final t in state) jsonEncode(t.toJson()),
    ]);
  }
}

final refusedTripsProvider =
    NotifierProvider<RefusedTripsController, List<RecurringTrip>>(
      RefusedTripsController.new,
    );

final recurringTripsProvider =
    NotifierProvider<RecurringTripsController, List<RecurringTrip>>(
      RecurringTripsController.new,
    );

/// Suggested departure for a recurring trip.
@immutable
class DepartureSuggestion {
  const DepartureSuggestion({
    required this.arriveAt,
    required this.leaveAt,
    required this.itinerary,
    required this.margin,
  });

  final DateTime arriveAt;
  final DateTime leaveAt;
  final Itinerary itinerary;
  final Duration margin;
}

/// "Sal a las 07:10" today, "Sal mañana a las 07:10", "Sal el lunes a las
/// 07:10" later in the week, "Sal el viernes 8 a las 07:10" beyond it, or
/// "Sal ya" when the time has passed.
String departureLabel(DateTime leaveAt, DateTime now) {
  if (!leaveAt.isAfter(now)) return 'Sal ya';
  final today = DateTime(now.year, now.month, now.day);
  final day = DateTime(leaveAt.year, leaveAt.month, leaveAt.day);
  // Calendar days (DST-safe for local dates).
  final days = DateTime.utc(
    day.year,
    day.month,
    day.day,
  ).difference(DateTime.utc(today.year, today.month, today.day)).inDays;
  final time = Fmt.time(leaveAt);
  return switch (days) {
    0 => 'Sal a las $time',
    1 => 'Sal mañana a las $time',
    < 7 => 'Sal el ${kDayNames[leaveAt.weekday - 1]} a las $time',
    _ => 'Sal el ${kDayNames[leaveAt.weekday - 1]} ${leaveAt.day} a las $time',
  };
}

/// Safety margin: 10 min in Quito peak hours (06:30–08:30, 17:00–19:30),
/// 5 min otherwise (DESIGN.md S9).
Duration departureMargin(TimeOfDay arrival) {
  final m = arrival.hour * 60 + arrival.minute;
  final peak =
      (m >= 6 * 60 + 30 && m <= 8 * 60 + 30) ||
      (m >= 17 * 60 && m <= 19 * 60 + 30);
  return Duration(minutes: peak ? 10 : 5);
}

/// leave = arrival − duration of the best route for the trip criterion −
/// margin. Planned twice so headways match the actual departure hour.
Future<DepartureSuggestion?> suggestDeparture(
  RoutePlanner planner,
  RecurringTrip trip,
  DateTime arrive, {
  required RiderChoice choice,
  required bool reducedFare,
}) async {
  final margin = departureMargin(trip.arriveBy);
  var depart = arrive.subtract(const Duration(minutes: 60));
  DepartureSuggestion? result;
  for (var i = 0; i < 2; i++) {
    final options = await planner.plan(
      origin: trip.from.position,
      destination: trip.to.position,
      departAt: depart,
      criterion: trip.criterion ?? RouteCriterion.fastest,
      reducedFare: reducedFare,
    );
    if (options.isEmpty) return result;
    final best = trip.criterion == null
        ? choice.rank(options).first
        : options.first;
    depart = arrive.subtract(best.duration).subtract(margin);
    result = DepartureSuggestion(
      arriveAt: arrive,
      leaveAt: depart,
      itinerary: best,
      margin: margin,
    );
  }
  return result;
}

/// Departure for the next time the trip is made.
final departureSuggestionProvider = FutureProvider.autoDispose
    .family<DepartureSuggestion?, RecurringTrip>((ref, trip) async {
      // Again only when that time is over.
      final arrive = ref.watch(screenTimeProvider.select(trip.nextArrival));
      if (arrive == null) return null;
      final reduced = ref.watch(settingsProvider.select((s) => s.reducedFare));
      return suggestDeparture(
        await ref.watch(routePlannerProvider.future),
        trip,
        arrive,
        choice: ref.watch(learningProvider).choice,
        reducedFare: reduced,
      );
    });
