import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:timezone/timezone.dart' as tz;

import '../../../core/notifications.dart';
import '../../../core/widgets/formatters.dart';
import '../../../data/providers.dart';
import '../../profile/application/settings_controller.dart';
import '../../routing/application/learning.dart';
import '../../routing/application/route_query.dart';
import '../../routing/domain/rider_choice.dart';
import '../../routing/domain/routing.dart';
import 'recurring_trips.dart';

/// How long before the leaving time the notice arrives: shoes, keys, card.
const Duration kNoticeLead = Duration(minutes: 10);

/// What the system lets us do. Without [exact] Android may hold a notice for
/// up to an hour.
typedef NoticeAccess = ({bool allowed, bool exact});

/// One notice that repeats every week.
@immutable
class DepartureNotice {
  const DepartureNotice({
    required this.at,
    required this.title,
    required this.body,
    required this.link,
    required this.stale,
  });

  static DepartureNotice? tryFromJson(Object? raw) => switch (raw) {
    {
      'at': final int at,
      'title': final String title,
      'body': final String body,
      'link': final String link,
      'stale': final int stale,
    } =>
      DepartureNotice(
        at: DateTime.fromMillisecondsSinceEpoch(at),
        title: title,
        body: body,
        link: link,
        stale: Duration(minutes: stale),
      ),
    _ => null,
  };

  /// First time it goes off; then every seven days.
  final DateTime at;
  final String title;
  final String body;

  /// Where a tap leads: the routes from there, planned at that moment.
  final String link;

  /// It goes away on its own once the hour to arrive has passed.
  final Duration stale;

  Map<String, Object?> toJson() => {
    'at': at.millisecondsSinceEpoch,
    'title': title,
    'body': body,
    'link': link,
    'stale': stale.inMinutes,
  };

  @override
  bool operator ==(Object other) =>
      other is DepartureNotice &&
      other.at == at &&
      other.title == title &&
      other.body == body &&
      other.link == link &&
      other.stale == stale;

  @override
  int get hashCode => Object.hash(at, title, body, link, stale);
}

/// The next date of each weekday of [trip], grouped by the days that share a
/// timetable (Monday to Friday, Saturday, Sunday): one plan serves the group.
Iterable<List<DateTime>> _arrivals(RecurringTrip trip, DateTime now) {
  final groups = <int, List<DateTime>>{};
  for (final day in trip.days.toList()..sort()) {
    final at = trip.copyWith(days: {day}).nextArrival(now);
    if (at == null) continue;
    groups.putIfAbsent(day < DateTime.saturday ? 0 : day, () => []).add(at);
  }
  return groups.values;
}

/// "098, 112 o 245": whichever comes first will do.
String _anyOf(Leg ride) {
  final names = {
    for (final l in [ride.line!, ...ride.alternatives]) l.shortName,
  }.take(3).toList();
  return names.length == 1
      ? names.single
      : '${names.take(names.length - 1).join(', ')} o ${names.last}';
}

/// The notices of [trips] for the coming week.
Future<List<DepartureNotice>> planNotices(
  RoutePlanner planner,
  Iterable<RecurringTrip> trips, {
  required DateTime now,
  required RiderChoice choice,
  required bool reducedFare,
}) async {
  final out = <DepartureNotice>[];
  for (final trip in trips) {
    if (!trip.notify) continue;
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
      final leave = s.leaveAt.copyWith(
        second: 0,
        millisecond: 0,
        microsecond: 0,
      );
      final before = s.arriveAt.difference(leave) + kNoticeLead;
      final by =
          'para llegar a ${trip.to.name} a las '
          '${Fmt.timeOfDay(trip.arriveBy)}';
      final ride = s.itinerary.rides.firstOrNull;
      for (final arrive in arrivals) {
        var at = arrive.subtract(before);
        // Today's has gone by: the next one is in a week.
        if (!at.isAfter(now)) {
          at = DateTime(at.year, at.month, at.day + 7, at.hour, at.minute);
        }
        out.add(
          DepartureNotice(
            at: at,
            title: 'Sal a las ${Fmt.time(leave)}',
            body: ride == null
                ? 'Camina $by.'
                : 'Toma ${_anyOf(ride)} en ${ride.from.name} $by.',
            link: RouteQuery(
              origin: trip.from,
              destination: trip.to,
              sort: trip.criterion,
            ).location(),
            stale: before,
          ),
        );
      }
    }
  }
  return out;
}

/// The system's side of the notices.
abstract interface class DepartureNotices {
  bool get supported;

  Future<NoticeAccess> access();

  /// Asks for the permission to notify. True: granted.
  Future<bool> ask();

  /// Opens the system screen that allows exact alarms.
  Future<void> askExact();

  /// Schedules [notices] in place of all the earlier ones.
  Future<void> schedule(List<DepartureNotice> notices, {required bool exact});
}

class LocalDepartureNotices implements DepartureNotices {
  LocalDepartureNotices(this._notifications);

  final AppNotifications _notifications;

  /// The trip alert is number 1.
  static const _firstId = 100;

  /// The hours are Quito's, wherever the phone is. Ecuador never changes the
  /// clock, so the whole time zone database would say just this.
  static final _quito = tz.Location('America/Guayaquil', const [], const [], [
    const tz.TimeZone(Duration(hours: -5), isDst: false, abbreviation: '-05'),
  ]);

  Future<void> _last = Future.value();
  (List<DepartureNotice>, bool)? _scheduled;

  @override
  bool get supported => AppNotifications.supported;

  @override
  Future<NoticeAccess> access() async {
    if (!supported) return (allowed: false, exact: false);
    try {
      if (_notifications.android case final android?) {
        return (
          allowed: await android.areNotificationsEnabled() ?? false,
          exact: await android.canScheduleExactNotifications() ?? false,
        );
      }
      final ios = await _notifications.ios?.checkPermissions();
      return (allowed: ios?.isEnabled ?? false, exact: true);
    } catch (e) {
      debugPrint('Notice access unknown: $e');
      return (allowed: false, exact: false);
    }
  }

  @override
  Future<bool> ask() => _notifications.askPermission();

  @override
  Future<void> askExact() async {
    try {
      await _notifications.android?.requestExactAlarmsPermission();
    } catch (e) {
      debugPrint('Exact alarms not asked: $e');
    }
  }

  @override
  Future<void> schedule(List<DepartureNotice> notices, {required bool exact}) =>
      // One at a time: two at once would leave a mix of both.
      _last = _last.then((_) => _schedule(notices, exact));

  Future<void> _schedule(List<DepartureNotice> notices, bool exact) async {
    if (_scheduled case (final list, final was)
        when was == exact && listEquals(list, notices)) {
      return;
    }
    if (!await _notifications.ready()) return;
    final plugin = _notifications.plugin;
    try {
      await plugin.cancelAllPendingNotifications();
      for (final (i, n) in notices.indexed) {
        await _put(_firstId + i, n, exact: exact);
      }
      _scheduled = (notices, exact);
    } catch (e) {
      debugPrint('Notices not scheduled: $e');
    }
  }

  Future<void> _put(int id, DepartureNotice n, {required bool exact}) async {
    Future<void> put(AndroidScheduleMode mode) =>
        _notifications.plugin.zonedSchedule(
          id: id,
          title: n.title,
          body: n.body,
          payload: n.link,
          scheduledDate: tz.TZDateTime(
            _quito,
            n.at.year,
            n.at.month,
            n.at.day,
            n.at.hour,
            n.at.minute,
          ),
          matchDateTimeComponents: DateTimeComponents.dayOfWeekAndTime,
          androidScheduleMode: mode,
          notificationDetails: NotificationDetails(
            android: AndroidNotificationDetails(
              'departures',
              'Hora de salir',
              importance: Importance.high,
              priority: Priority.high,
              category: AndroidNotificationCategory.reminder,
              timeoutAfter: n.stale.inMilliseconds,
              styleInformation: BigTextStyleInformation(n.body),
            ),
            iOS: const DarwinNotificationDetails(
              interruptionLevel: InterruptionLevel.timeSensitive,
            ),
          ),
        );
    try {
      await put(
        exact
            ? AndroidScheduleMode.exactAllowWhileIdle
            : AndroidScheduleMode.inexactAllowWhileIdle,
      );
    } on PlatformException {
      // The permission was taken away a moment ago.
      if (!exact) rethrow;
      await put(AndroidScheduleMode.inexactAllowWhileIdle);
    }
  }
}

final departureNoticesProvider = Provider<DepartureNotices>(
  (ref) => LocalDepartureNotices(ref.watch(appNotificationsProvider)),
);

/// Read again when the app comes back: it changes in the phone's settings.
final noticeAccessProvider = FutureProvider<NoticeAccess>(
  (ref) => ref.watch(departureNoticesProvider).access(),
);

/// Keeps what is scheduled in step with the trips. Plans when they change or
/// once a day (buses learn, hours move); the rest of the time it repeats what
/// it already worked out, because closing an app by force drops its alarms.
final noticesSyncProvider = FutureProvider<void>((ref) async {
  const key = 'planner.notices';
  final trips = [
    for (final t in ref.watch(recurringTripsProvider))
      if (t.notify) t,
  ];
  final notices = ref.watch(departureNoticesProvider);
  final prefs = ref.watch(sharedPreferencesProvider);
  final kept = prefs.getString(key);
  if (trips.isEmpty) {
    if (kept == null) return;
    await prefs.remove(key);
    return notices.schedule(const [], exact: false);
  }
  final reduced = ref.watch(settingsProvider.select((s) => s.reducedFare));
  final access = await ref.watch(noticeAccessProvider.future);
  if (!ref.mounted || !access.allowed) return;
  final network = await ref.watch(transitNetworkProvider.future);
  if (!ref.mounted) return;
  final now = ref.read(clockProvider)();
  final stamp = jsonEncode([
    '${now.year}-${now.month}-${now.day}',
    network.meta.version,
    reduced,
    for (final t in trips) t.toJson(),
  ]);
  var list = _read(kept, stamp);
  if (list == null) {
    final planner = await ref.watch(routePlannerProvider.future);
    if (!ref.mounted) return;
    list = await planNotices(
      planner,
      trips,
      now: now,
      choice: ref.read(learningProvider).choice,
      reducedFare: reduced,
    );
    if (!ref.mounted) return;
    await prefs.setString(
      key,
      jsonEncode({
        'stamp': stamp,
        'notices': [for (final n in list) n.toJson()],
      }),
    );
    if (!ref.mounted) return;
  }
  await notices.schedule(list, exact: access.exact);
});

/// What was worked out for [stamp], or null if it was for something else.
List<DepartureNotice>? _read(String? kept, String stamp) {
  if (kept == null) return null;
  try {
    final json = jsonDecode(kept);
    if (json is! Map || json['stamp'] != stamp) return null;
    if (json['notices'] case final List<Object?> list) {
      return [for (final n in list) ?DepartureNotice.tryFromJson(n)];
    }
  } on FormatException {
    // Worked out again.
  }
  return null;
}
