import 'holidays.dart';
import 'json_utils.dart';

/// Days that share hours and traffic.
enum DayKind { weekday, saturday, sunday }

/// The kind of [date]; a holiday is one more Sunday.
DayKind dayKind(DateTime date) =>
    date.weekday == DateTime.sunday || isHoliday(date)
    ? DayKind.sunday
    : date.weekday == DateTime.saturday
    ? DayKind.saturday
    : DayKind.weekday;

/// Whether the city's own buses run Saturday's service on the holiday [date]:
/// so they do when it falls on a Tuesday, a Friday or a Saturday, except on New
/// Year's Day. See `docs/INVESTIGACION.md` in the database repository.
bool cityHolidayIsSaturday(DateTime date) =>
    isHoliday(date) &&
    !_isNewYear(date) &&
    const {
      DateTime.tuesday,
      DateTime.friday,
      DateTime.saturday,
    }.contains(date.weekday);

bool _isNewYear(DateTime date) => date.month == 1 && date.day == 1;

/// Daily service window, in minutes from midnight. `end` may be past 24 h
/// (e.g. 00:30 → 1470) when service crosses midnight.
class ServiceWindow {
  /// Creates a window.
  const ServiceWindow({required this.startMinute, required this.endMinute});

  /// Parses `{start: "05:30", end: "23:00"}`; `null` when invalid.
  static ServiceWindow? tryFromJson(Object? json) {
    final map = jsonMap(json);
    if (map == null) return null;
    final start = parseClock(jsonString(map['start']));
    var end = parseClock(jsonString(map['end']));
    if (start == null || end == null) return null;
    if (end <= start) end += 24 * 60; // crosses midnight
    return ServiceWindow(startMinute: start, endMinute: end);
  }

  /// Parses "HH:mm" into minutes from midnight.
  static int? parseClock(String? s) {
    if (s == null) return null;
    final m = RegExp(r'^\s*(\d{1,2}):(\d{2})').firstMatch(s);
    if (m == null) return null;
    final h = int.parse(m.group(1)!);
    final min = int.parse(m.group(2)!);
    if (h > 24 || min > 59) return null;
    return h * 60 + min;
  }

  /// Start, minutes from midnight.
  final int startMinute;

  /// End, minutes from midnight (may exceed 1440).
  final int endMinute;

  /// Whether [minuteOfDay] (0..1439) falls inside this window on its own day.
  bool contains(int minuteOfDay) =>
      minuteOfDay >= startMinute && minuteOfDay <= endMinute;

  String _fmt(int m) =>
      '${((m ~/ 60) % 24).toString().padLeft(2, '0')}:${(m % 60).toString().padLeft(2, '0')}';

  /// "05:30" style start.
  String get startLabel => _fmt(startMinute);

  /// "23:00" style end.
  String get endLabel => _fmt(endMinute);

  /// Serializes to JSON.
  Map<String, Object?> toJson() => {'start': startLabel, 'end': endLabel};
}

/// Weekly operating schedule of a line.
///
/// Parsing rules (tolerant): a missing day falls back to `weekday`; an
/// explicit `null` day means **no service** that day. A missing schedule
/// (see [Schedule.always]) means the line always operates.
class Schedule {
  /// Creates a schedule.
  const Schedule({
    this.weekday,
    this.saturday,
    this.sunday,
    this.cityHolidays = false,
  });

  /// A schedule that never restricts service (used when data is missing).
  static const Schedule always = Schedule(
    weekday: ServiceWindow(startMinute: 0, endMinute: 1440),
    saturday: ServiceWindow(startMinute: 0, endMinute: 1440),
    sunday: ServiceWindow(startMinute: 0, endMinute: 1440),
  );

  /// Parses the schedule object; returns [Schedule.always] if not an object.
  factory Schedule.fromJson(Object? json) {
    final map = jsonMap(json);
    if (map == null) return always;
    final weekday = ServiceWindow.tryFromJson(map['weekday']);
    ServiceWindow? day(String key) =>
        map.containsKey(key) ? ServiceWindow.tryFromJson(map[key]) : weekday;
    return Schedule(
      weekday: weekday,
      saturday: day('saturday'),
      sunday: day('sunday'),
      cityHolidays: map['cityHolidays'] == true,
    );
  }

  /// Monday–Friday window (`null` = no service).
  final ServiceWindow? weekday;

  /// Saturday window (`null` = no service).
  final ServiceWindow? saturday;

  /// Sunday / holiday window (`null` = no service).
  final ServiceWindow? sunday;

  /// Whether holidays go by [cityHolidayIsSaturday], with a start at 08:00 on
  /// New Year's Day: the Trolebús, the Ecovía and their feeders.
  final bool cityHolidays;

  /// When the city's buses start on New Year's Day, minutes from midnight.
  static const _newYearStart = 8 * 60;

  /// Window applying to the calendar day of [date]. Same rule as
  /// `network.operates` in the database.
  ServiceWindow? windowFor(DateTime date) {
    if (cityHolidays) {
      if (cityHolidayIsSaturday(date)) return saturday;
      if (_isNewYear(date)) {
        final day = sunday;
        return day == null || day.startMinute >= _newYearStart
            ? day
            : ServiceWindow(
                startMinute: _newYearStart,
                endMinute: day.endMinute,
              );
      }
    }
    return switch (dayKind(date)) {
      DayKind.saturday => saturday,
      DayKind.sunday => sunday,
      DayKind.weekday => weekday,
    };
  }

  /// Whether the line operates at [time], including service that started
  /// the previous day and runs past midnight.
  bool isOperating(DateTime time) {
    final minute = time.hour * 60 + time.minute;
    final today = windowFor(time);
    if (today != null && today.contains(minute)) return true;
    final yesterday = windowFor(time.subtract(const Duration(days: 1)));
    return yesterday != null &&
        yesterday.endMinute > 1440 &&
        minute + 1440 <= yesterday.endMinute;
  }

  /// When the service running at [time] ends; null when none runs then or
  /// it goes on day and night.
  DateTime? closesAt(DateTime time) {
    final yesterday = time.subtract(const Duration(days: 1));
    for (final day in [time, yesterday]) {
      final window = windowFor(day);
      if (window == null) continue;
      if (window.endMinute - window.startMinute >= 1440) return null;
      final midnight = DateTime(day.year, day.month, day.day);
      final ends = midnight.add(Duration(minutes: window.endMinute));
      final starts = midnight.add(Duration(minutes: window.startMinute));
      if (!time.isBefore(starts) && !time.isAfter(ends)) return ends;
    }
    return null;
  }

  /// The next time service starts after [time]; null when none does within
  /// a fortnight.
  DateTime? opensAfter(DateTime time) {
    for (var i = 0; i < 14; i++) {
      final day = DateTime(time.year, time.month, time.day + i);
      final window = windowFor(day);
      if (window == null) continue;
      final opens = day.add(Duration(minutes: window.startMinute));
      if (opens.isAfter(time)) return opens;
    }
    return null;
  }

  /// Serializes to JSON (explicit nulls for days without service).
  Map<String, Object?> toJson() => {
    'weekday': weekday?.toJson(),
    'saturday': saturday?.toJson(),
    'sunday': sunday?.toJson(),
    if (cityHolidays) 'cityHolidays': true,
  };
}

/// Headway (minutes between vehicles) at peak and off-peak hours, and on
/// weekends when they are known to differ.
class Headway {
  /// Creates a headway.
  const Headway({
    required this.peakMin,
    required this.offPeakMin,
    this.saturdayMin,
    this.sundayMin,
  });

  /// Parses `{peak: 4, offPeak: 8}` or a single number; defaults 10/15.
  /// [weekend] is `{saturday: 15, sunday: 20}`, either of them optional.
  factory Headway.fromJson(Object? json, [Object? weekend]) {
    final days = jsonMap(weekend) ?? const {};
    final saturday = jsonDouble(days['saturday']);
    final sunday = jsonDouble(days['sunday']);
    final single = jsonDouble(json);
    if (single != null) {
      return Headway(
        peakMin: single,
        offPeakMin: single,
        saturdayMin: saturday,
        sundayMin: sunday,
      );
    }
    final map = jsonMap(json) ?? const {};
    final peak = jsonDouble(map['peak']);
    final off = jsonDouble(map['offPeak'] ?? map['off_peak']);
    return Headway(
      peakMin: peak ?? off ?? 10,
      offPeakMin: off ?? (peak != null ? peak * 2 : 15),
      saturdayMin: saturday,
      sundayMin: sunday,
    );
  }

  /// Weekday morning peak window (minutes): 06:00–09:00.
  static const (int, int) morningPeak = (6 * 60, 9 * 60);

  /// Weekday evening peak window (minutes): 16:30–19:30.
  static const (int, int) eveningPeak = (16 * 60 + 30, 19 * 60 + 30);

  /// Whether [time] is a weekday peak hour in Quito.
  static bool isPeak(DateTime time) {
    if (dayKind(time) != DayKind.weekday) return false;
    final m = time.hour * 60 + time.minute;
    return (m >= morningPeak.$1 && m < morningPeak.$2) ||
        (m >= eveningPeak.$1 && m < eveningPeak.$2);
  }

  /// Peak headway in minutes.
  final double peakMin;

  /// Off-peak headway in minutes.
  final double offPeakMin;

  /// Headway on a Saturday; null when it is the one of [offPeakMin].
  final double? saturdayMin;

  /// Headway on Sundays and holidays; null when it is [offPeakMin].
  final double? sundayMin;

  /// Headway in minutes applicable at [time].
  double minutesAt(DateTime time) => switch (dayKind(time)) {
    DayKind.saturday => saturdayMin ?? offPeakMin,
    DayKind.sunday => sundayMin ?? offPeakMin,
    DayKind.weekday => isPeak(time) ? peakMin : offPeakMin,
  };

  /// Serializes to JSON.
  Map<String, Object?> toJson() => {'peak': peakMin, 'offPeak': offPeakMin};

  /// The weekend half of it; null when it says nothing.
  Map<String, Object?>? weekendToJson() =>
      saturdayMin == null && sundayMin == null
      ? null
      : {'saturday': ?saturdayMin, 'sunday': ?sundayMin};
}
