import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';

import '../../../core/geo/geo_utils.dart';
import '../../../data/providers.dart';
import '../../routing/application/places.dart';
import '../../routing/application/point_names.dart';
import '../../routing/application/way_back.dart';
import 'recurring_trips.dart';
import 'saved_places.dart';

/// One time the rider looked for the way to a place, or set off to it.
@immutable
class Outing {
  const Outing({required this.to, required this.at, this.from, this.arriveAt});

  final Place to;
  final DateTime at;

  /// From where, and when the bus was due there: only of trips started.
  final LatLng? from;
  final DateTime? arriveAt;

  Map<String, Object?> toJson() => {
    'to': to.toJson(),
    'at': at.millisecondsSinceEpoch,
    if (from case final p?) 'from': [p.latitude, p.longitude],
    'arriveAt': ?arriveAt?.millisecondsSinceEpoch,
  };

  static Outing? tryFromJson(Object? raw) {
    if (raw is! Map) return null;
    final to = Place.tryFromJson(raw['to']);
    final at = raw['at'];
    if (to == null || at is! int) return null;
    final arriveAt = raw['arriveAt'];
    return Outing(
      to: to,
      at: DateTime.fromMillisecondsSinceEpoch(at),
      from: switch (raw['from']) {
        [final num lat, final num lng] => LatLng(
          lat.toDouble(),
          lng.toDouble(),
        ),
        _ => null,
      },
      arriveAt: arriveAt is int
          ? DateTime.fromMillisecondsSinceEpoch(arriveAt)
          : null,
    );
  }
}

/// A trip made again and again that nobody has saved.
@immutable
class RepeatedTrip {
  const RepeatedTrip({
    required this.from,
    required this.to,
    required this.days,
    required this.arriveBy,
    required this.times,
  });

  final LatLng from;
  final Place to;

  /// ISO weekdays, as in [RecurringTrip.days].
  final Set<int> days;
  final TimeOfDay arriveBy;

  /// On how many days it was made.
  final int times;
}

/// Where this rider goes and when. People repeat themselves by the hour and by
/// the kind of day, so that is all it looks at. Pure Dart, no clock.
@immutable
class Habits {
  const Habits([this.outings = const []]);

  /// Oldest first.
  final List<Outing> outings;

  static const _max = 150;

  /// What an outing is worth halves every month.
  static const _halfLife = Duration(days: 30);

  /// How far from its hour an outing still says something, in minutes.
  static const _spread = 75.0;

  /// Two looks at the same trip are one outing.
  static const _same = Duration(hours: 3);

  /// Two outings of these days at this hour, not long ago.
  static const _enough = 1.5;

  /// This one more. The trip that starts takes the place of the search before
  /// it, and looking the same place up again on the way adds nothing.
  Habits plus(Outing outing) {
    bool again(Outing o) =>
        outing.at.difference(o.at).abs() < _same && near(o.to, outing.to);
    if (outing.from == null && outings.any((o) => again(o) && o.from != null)) {
      return this;
    }
    final kept = [
      for (final o in outings)
        if (!again(o)) o,
    ];
    return Habits([...kept.skip(math.max(0, kept.length + 1 - _max)), outing]);
  }

  /// Where the rider most likely goes at [now], or null while it is a guess.
  /// Nobody is going to where they are: [here] does not count.
  Place? next(DateTime now, {LatLng? here}) {
    var all = 0.0;
    final scores = <(Place, double)>[];
    for (final o in outings.reversed) {
      if (here != null && _near(o.to.position, here)) continue;
      final w = _weight(o.at, now);
      all += w;
      final i = scores.indexWhere((s) => near(s.$1, o.to));
      // Called as it was the last time.
      if (i < 0) {
        scores.add((o.to, w));
      } else {
        scores[i] = (scores[i].$1, scores[i].$2 + w);
      }
    }
    (Place, double)? best;
    for (final s in scores) {
      if (best == null || s.$2 > best.$2) best = s;
    }
    if (best == null || best.$2 < _enough || best.$2 < all / 2) return null;
    return best.$1;
  }

  static double _weight(DateTime at, DateTime now) {
    final age = now.difference(at);
    if (age.isNegative) return 0;
    final apart = _minutesApart(at, now) / _spread;
    return math.pow(2, -age.inMinutes / _halfLife.inMinutes) *
        math.exp(-apart * apart / 2) *
        (dayKind(serviceDay(at)) == dayKind(serviceDay(now)) ? 1 : 0.25);
  }

  /// The places gone to on three days or more of the last four weeks, the most
  /// visited first, that are not one of [known].
  List<Place> frequent(DateTime now, {List<LatLng> known = const []}) {
    final groups = <(Place, Set<DateTime>)>[];
    for (final o in outings.reversed) {
      if (o.at.isAfter(now) || now.difference(o.at).inDays >= 28) continue;
      if (known.any((k) => _near(k, o.to.position))) continue;
      final day = serviceDay(o.at);
      final group = groups.where((g) => near(g.$1, o.to)).firstOrNull;
      if (group == null) {
        groups.add((o.to, {day}));
      } else {
        group.$2.add(day);
      }
    }
    groups
      ..removeWhere((g) => g.$2.length < 3)
      ..sort((a, b) => b.$2.length.compareTo(a.$2.length));
    return [for (final g in groups.take(3)) g.$1];
  }

  /// The trip made on three days or more of the last four weeks, to the same
  /// place and at the same hour, that none of [saved] covers.
  RepeatedTrip? repeated(DateTime now, {List<RecurringTrip> saved = const []}) {
    final trips = [
      for (final o in outings.reversed)
        if (o.from != null &&
            o.arriveAt != null &&
            !o.at.isAfter(now) &&
            now.difference(o.at) < const Duration(days: 28))
          o,
    ];
    RepeatedTrip? best;
    for (final last in trips) {
      final alike = [
        for (final o in trips)
          if (near(o.to, last.to) &&
              _near(o.from!, last.from!) &&
              _minutesApart(o.arriveAt!, last.arriveAt!) <= 60)
            o,
      ];
      final dates = {for (final o in alike) serviceDay(o.at)};
      if (dates.length < 3 || dates.length <= (best?.times ?? 0)) continue;
      final weekdays = {for (final d in dates) d.weekday};
      // Three different ones between Monday and Friday: the whole week.
      final work = weekdays.where((d) => d <= DateTime.friday).length;
      final days = {
        ...weekdays,
        if (work >= 3)
          for (var d = DateTime.monday; d <= DateTime.friday; d++) d,
      };
      final arriveBy = _usual([for (final o in alike) o.arriveAt!]);
      if (saved.any(
        (t) =>
            // Wider than one place: the same trip counted from its next corner
            // is not another one.
            GeoUtils.haversine(t.to.position, last.to.position) < 600 &&
            GeoUtils.haversine(t.from.position, last.from!) < 600 &&
            t.days.intersection(days).isNotEmpty &&
            _circular(
                  t.arriveBy.hour * 60 + t.arriveBy.minute,
                  arriveBy.hour * 60 + arriveBy.minute,
                ) <=
                90,
      )) {
        continue;
      }
      best = RepeatedTrip(
        from: last.from!,
        to: last.to,
        days: days,
        arriveBy: arriveBy,
        times: dates.length,
      );
    }
    return best;
  }

  /// The middle one of [arrivals], up to the next quarter of an hour: people
  /// have to be there at eight, not at 07:52.
  static TimeOfDay _usual(List<DateTime> arrivals) {
    final minutes = [for (final a in arrivals) a.hour * 60 + a.minute]..sort();
    final m = (minutes[minutes.length ~/ 2] / 15).ceil() * 15 % (24 * 60);
    return TimeOfDay(hour: m ~/ 60, minute: m % 60);
  }

  /// Two entrances of one place, or two corners next to it.
  static bool near(Place a, Place b) => _near(a.position, b.position);

  static bool _near(LatLng a, LatLng b) => GeoUtils.haversine(a, b) < 300;

  static int _minutesApart(DateTime a, DateTime b) =>
      _circular(a.hour * 60 + a.minute, b.hour * 60 + b.minute);

  /// Half past eleven at night and midnight are thirty minutes apart.
  static int _circular(int a, int b) {
    final d = (a - b).abs();
    return math.min(d, 24 * 60 - d);
  }
}

/// [Habits] of this phone. They never leave it.
class HabitsController extends Notifier<Habits> {
  static const _key = 'habits.outings';

  @override
  Habits build() {
    final raw = ref.watch(sharedPreferencesProvider).getString(_key);
    if (raw == null) return const Habits();
    try {
      final list = jsonDecode(raw);
      if (list is! List) return const Habits();
      return Habits([for (final e in list) ?Outing.tryFromJson(e)]);
    } on FormatException {
      return const Habits();
    }
  }

  /// The rider goes to [to] now, or wants to.
  void goesTo(Place to, {LatLng? from, DateTime? arriveAt}) {
    if (to.kind == PlaceKind.currentLocation) return;
    state = state.plus(
      Outing(
        to: to,
        at: ref.read(clockProvider)(),
        from: from,
        arriveAt: arriveAt,
      ),
    );
    ref
        .read(sharedPreferencesProvider)
        .setString(
          _key,
          jsonEncode([for (final o in state.outings) o.toJson()]),
        );
  }
}

final habitsProvider = NotifierProvider<HabitsController, Habits>(
  HabitsController.new,
);

/// The trip worth offering to save, with the names this rider knows, and on how
/// many days it was made.
final repeatedTripProvider =
    Provider.autoDispose<({RecurringTrip trip, int times})?>((ref) {
      final again = ref
          .watch(habitsProvider)
          .repeated(
            ref.watch(screenTimeProvider),
            saved: [
              ...ref.watch(recurringTripsProvider),
              ...ref.watch(refusedTripsProvider),
            ],
          );
      if (again == null) return null;
      Place? saved(LatLng p) => ref
          .watch(savedPlacesProvider)
          .where((s) => Habits._near(s.place.position, p))
          .firstOrNull
          ?.asPlace;
      return (
        trip: RecurringTrip(
          id: 'suggested',
          from: saved(again.from) ?? ref.watch(pointNamesProvider)(again.from),
          to: saved(again.to.position) ?? again.to,
          days: again.days,
          arriveBy: again.arriveBy,
        ),
        times: again.times,
      );
    });
