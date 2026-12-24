/// Whether [date] is a holiday in Quito: the national ones, on the day the law
/// moves them to, and the one of the city. Buses then keep Sunday's hours, except
/// the ones of `Schedule.cityHolidays`.
///
/// Same rule as `network.is_holiday` in the database. A day off that the
/// government adds for one year only is not here.
bool isHoliday(DateTime date) =>
    holidaysOf(date.year)
        .contains(DateTime.utc(date.year, date.month, date.day));

final _years = <int, Set<DateTime>>{};

/// The holidays of [year], at midnight UTC so that they compare by date.
Set<DateTime> holidaysOf(int year) => _years.putIfAbsent(year, () {
  final easter = _easter(year);
  final souls = DateTime.utc(year, 11, 2);
  DateTime plus(DateTime day, int days) => day.add(Duration(days: days));
  return {
    DateTime.utc(year),
    plus(easter, -48), // Carnival, Monday and Tuesday.
    plus(easter, -47),
    plus(easter, -2),
    for (final (month, day) in const [
      (5, 1),
      (5, 24),
      (8, 10),
      (10, 9),
      (12, 6),
    ])
      if (DateTime.utc(year, month, day) case final date)
        plus(date, _moved[date.weekday - 1]),
    plus(souls, _first[souls.weekday - 1]),
    plus(souls, _second[souls.weekday - 1]),
    DateTime.utc(year, 12, 25),
  };
});

/// Days a holiday moves, from Monday to Sunday: Tuesday rests on Monday;
/// Wednesday and Thursday, on Friday; Saturday, on Friday; Sunday, on Monday.
const _moved = [0, -1, 2, 1, 0, -1, 1];

/// 2 and 3 November move together: both from the 2nd.
const _first = [0, -1, 1, 0, -1, -1, 1];
const _second = [1, 0, 2, 1, 0, 2, 2];

/// Easter Sunday (Meeus, Jones and Butcher).
DateTime _easter(int y) {
  final a = y % 19;
  final b = y ~/ 100;
  final c = y % 100;
  final h = (19 * a + b - b ~/ 4 - (b - (b + 8) ~/ 25 + 1) ~/ 3 + 15) % 30;
  final l = (32 + 2 * (b % 4) + 2 * (c ~/ 4) - h - c % 4) % 7;
  final n = h + l - 7 * ((a + 11 * h + 22 * l) ~/ 451) + 114;
  return DateTime.utc(y, n ~/ 31, n % 31 + 1);
}
