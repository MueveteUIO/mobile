import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:timezone/timezone.dart' as tz;

import '../../../core/notifications.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/formatters.dart';
import '../../profile/application/settings_controller.dart';
import 'departures.dart';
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

  /// First time it goes off; then every seven days.
  final DateTime at;
  final String title;
  final String body;

  /// Where a tap leads: the routes from there, planned at that moment.
  final String link;

  /// It goes away on its own once the hour to arrive has passed.
  final Duration stale;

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

/// One notice a week for each day of the trips in [trips], out of what was
/// worked out for them. The first is the next one still ahead.
List<DepartureNotice> noticesOf(
  Iterable<Departure> departures,
  Set<String> trips,
  DateTime now,
) {
  final days = <(String, int)>{};
  return [
    for (final d in departures)
      if (trips.contains(d.trip))
        if (d.leave.subtract(kNoticeLead) case final at
            when at.isAfter(now) && days.add((d.trip, at.weekday)))
          DepartureNotice(
            at: at,
            title: 'Sal a las ${Fmt.time(d.leave)}',
            body: '${d.how} ${d.reach}.',
            link: d.link,
            stale: d.arrive.difference(at),
          ),
  ];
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
              color: AppBrandColors.blue,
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

/// Keeps what is scheduled in step with the trips. It says it again every time
/// the app comes back, because closing an app by force drops its alarms.
final noticesSyncProvider = FutureProvider<void>((ref) async {
  // Present while the phone holds any.
  const key = 'planner.notices';
  final prefs = ref.watch(sharedPreferencesProvider);
  final trips = {
    for (final t in ref.watch(recurringTripsProvider))
      if (t.notify) t.id,
  };
  final notices = ref.watch(departureNoticesProvider);
  if (trips.isEmpty) {
    if (!prefs.containsKey(key)) return;
    await prefs.remove(key);
    return notices.schedule(const [], exact: false);
  }
  final access = await ref.watch(noticeAccessProvider.future);
  if (!ref.mounted || !access.allowed) return;
  final departures = await ref.watch(departuresProvider.future);
  if (!ref.mounted) return;
  await prefs.setBool(key, true);
  if (!ref.mounted) return;
  await notices.schedule(
    noticesOf(departures, trips, ref.read(clockProvider)()),
    exact: access.exact,
  );
});
