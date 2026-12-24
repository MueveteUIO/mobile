import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/platform/home_widget.dart';
import '../../../core/widgets/formatters.dart';
import '../../../data/providers.dart';
import '../../profile/application/settings_controller.dart';
import '../../routing/application/learning.dart';
import '../../routing/application/route_query.dart';
import '../../routing/domain/rider_choice.dart';
import '../../routing/domain/routing.dart';
import 'recurring_trips.dart';

/// How far ahead the trips are worked out. Three weeks reach past Christmas
/// and New Year when both fall on the same weekday.
const Duration kDeparturesAhead = Duration(days: 22);

/// A trip of every week, worked out for one date.
@immutable
class Departure {
  const Departure({
    required this.trip,
    required this.leave,
    required this.arrive,
    required this.how,
    required this.reach,
    required this.link,
  });

  static Departure? tryFromJson(Object? raw) => switch (raw) {
    {
      'trip': final String trip,
      'leave': final int leave,
      'until': final int arrive,
      'how': final String how,
      'reach': final String reach,
      'link': final String link,
    } =>
      Departure(
        trip: trip,
        leave: DateTime.fromMillisecondsSinceEpoch(leave),
        arrive: DateTime.fromMillisecondsSinceEpoch(arrive),
        how: how,
        reach: reach,
        link: link,
      ),
    _ => null,
  };

  /// [RecurringTrip.id].
  final String trip;
  final DateTime leave;
  final DateTime arrive;

  /// "Toma el bus Alborada o Latina en La Marín", or "Camina".
  final String how;

  /// "para llegar a las 08:00 a EPN": when it does not fit, the place gives
  /// way and not the hour.
  final String reach;

  /// Where a tap leads: the routes leaving at that hour.
  final String link;

  /// DepartureWidget.kt reads this too.
  Map<String, Object?> toJson() => {
    'trip': trip,
    'leave': leave.millisecondsSinceEpoch,
    'until': arrive.millisecondsSinceEpoch,
    'time': Fmt.time(leave),
    'how': how,
    'reach': reach,
    'link': link,
  };

  @override
  bool operator ==(Object other) =>
      other is Departure &&
      other.trip == trip &&
      other.leave == leave &&
      other.arrive == arrive &&
      other.how == how &&
      other.reach == reach &&
      other.link == link;

  @override
  int get hashCode => Object.hash(trip, leave, arrive, how, reach, link);
}

/// The dates of [trip], grouped by the days that share a timetable: one plan
/// serves the group. Holidays go apart, as some lines have hours of their own.
Iterable<List<DateTime>> _arrivals(RecurringTrip trip, DateTime now) {
  final groups = <Object, List<DateTime>>{};
  final end = now.add(kDeparturesAhead);
  var at = trip.nextArrival(now);
  while (at != null && at.isBefore(end)) {
    groups.putIfAbsent(isHoliday(at) ? at : dayKind(at), () => []).add(at);
    at = trip.nextArrival(at);
  }
  return groups.values;
}

/// "el bus Alborada, Latina o Nacional": whichever comes first will do.
String _anyOf(Leg ride) {
  const bus = 'el bus ';
  final names = {
    for (final l in [ride.line!, ...ride.alternatives]) l.withArticle,
  }.take(3).toList();
  if (names.every((n) => n.startsWith(bus))) {
    for (var i = 1; i < names.length; i++) {
      names[i] = names[i].substring(bus.length);
    }
  }
  return names.length == 1
      ? names.single
      : '${names.take(names.length - 1).join(', ')} o ${names.last}';
}

/// Every departure of [trips] for the coming weeks, by date.
Future<List<Departure>> planDepartures(
  RoutePlanner planner,
  Iterable<RecurringTrip> trips, {
  required DateTime now,
  required RiderChoice choice,
  required bool reducedFare,
}) async {
  final out = <Departure>[];
  for (final trip in trips) {
    for (final arrivals in _arrivals(trip, now)) {
      final s = await suggestDeparture(
        planner,
        trip,
        arrivals.first,
        choice: choice,
        reducedFare: reducedFare,
      );
      // Lets a frame through: the planner works on this same thread.
      await Future<void>.delayed(Duration.zero);
      if (s == null) continue;
      final before = s.arriveAt.difference(
        s.leaveAt.copyWith(second: 0, millisecond: 0, microsecond: 0),
      );
      final ride = s.itinerary.rides.firstOrNull;
      for (final arrive in arrivals) {
        out.add(
          Departure(
            trip: trip.id,
            leave: arrive.subtract(before),
            arrive: arrive,
            how: ride == null
                ? 'Camina'
                : 'Toma ${_anyOf(ride)} en ${ride.from.name}',
            reach:
                'para llegar a las ${Fmt.timeOfDay(trip.arriveBy)} '
                'a ${trip.to.spoken}',
            link: RouteQuery(
              origin: trip.from,
              destination: trip.to,
              departAt: arrive.subtract(before),
              sort: trip.criterion,
            ).location(),
          ),
        );
      }
    }
  }
  return out..sort((a, b) => a.leave.compareTo(b.leave));
}

/// The coming departures of the saved trips. Worked out when a trip changes or
/// once a day (buses learn, hours move); the rest of the time, what it already
/// had. Read again when the app comes back: days go by.
final departuresProvider = FutureProvider<List<Departure>>((ref) async {
  const key = 'planner.departures';
  final trips = [
    for (final t in ref.watch(recurringTripsProvider))
      // Without a widget, only what will be told is worth the work.
      if (t.notify || hasHomeWidget) t,
  ];
  final prefs = ref.watch(sharedPreferencesProvider);
  if (trips.isEmpty) {
    await prefs.remove(key);
    return const [];
  }
  final reduced = ref.watch(settingsProvider.select((s) => s.reducedFare));
  final network = await ref.watch(transitNetworkProvider.future);
  if (!ref.mounted) return const [];
  final now = ref.read(clockProvider)();
  final stamp = jsonEncode([
    '${now.year}-${now.month}-${now.day}',
    network.meta.version,
    reduced,
    for (final t in trips) t.toJson()..remove('notify'),
  ]);
  if (_read(prefs.getString(key), stamp) case final kept?) return kept;
  final planner = await ref.watch(routePlannerProvider.future);
  if (!ref.mounted) return const [];
  final list = await planDepartures(
    planner,
    trips,
    now: now,
    choice: ref.read(learningProvider).choice,
    reducedFare: reduced,
  );
  if (ref.mounted) {
    await prefs.setString(
      key,
      jsonEncode({'stamp': stamp, 'departures': list}),
    );
  }
  return list;
});

/// What was worked out for [stamp], or null if it was for something else.
List<Departure>? _read(String? kept, String stamp) {
  if (kept == null) return null;
  try {
    final json = jsonDecode(kept);
    if (json is! Map || json['stamp'] != stamp) return null;
    if (json['departures'] case final List<Object?> list) {
      return [for (final d in list) ?Departure.tryFromJson(d)];
    }
  } on FormatException {
    // Worked out again.
  }
  return null;
}

/// Keeps the widget of the home screen in step with the trips.
final homeWidgetSyncProvider = FutureProvider<void>((ref) async {
  if (!hasHomeWidget) return;
  final list = await ref.watch(departuresProvider.future);
  await showOnHome([for (final d in list) d.toJson()]);
});
