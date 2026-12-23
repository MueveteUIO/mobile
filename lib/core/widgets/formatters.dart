/// Spanish (Ecuador) formatting helpers (DESIGN.md › Contenido y tono).
library;

import 'package:flutter/material.dart' show TimeOfDay;

abstract final class Fmt {
  static String _two(int v) => v.toString().padLeft(2, '0');

  /// 24 h clock: "07:54".
  static String time(DateTime t) => '${_two(t.hour)}:${_two(t.minute)}';

  /// 24 h clock for a [TimeOfDay].
  static String timeOfDay(TimeOfDay t) => '${_two(t.hour)}:${_two(t.minute)}';

  static const _months = [
    'enero', 'febrero', 'marzo', 'abril', 'mayo', 'junio', //
    'julio', 'agosto', 'septiembre', 'octubre', 'noviembre', 'diciembre',
  ];

  /// "1 de enero".
  static String dayMonth(DateTime d) => '${d.day} de ${_months[d.month - 1]}';

  /// USD with decimal point, as used in Ecuador: "$0.45".
  static String money(double v) => '\$${v.toStringAsFixed(2)}';

  /// Spoken money for TalkBack: "45 centavos", "1 dólar con 20 centavos".
  static String moneySpoken(double v) {
    final cents = (v * 100).round();
    final d = cents ~/ 100;
    final c = cents % 100;
    if (d == 0) return '$c centavos';
    final dl = d == 1 ? '1 dólar' : '$d dólares';
    return c == 0 ? dl : '$dl con $c centavos';
  }

  /// "42 min", "1 h 05 min".
  static String duration(Duration d) {
    final m = (d.inSeconds / 60).round();
    if (m < 60) return '$m min';
    return '${m ~/ 60} h ${_two(m % 60)} min';
  }

  /// "Llegas 08:25, en 12 min", without the wait when there is none left.
  /// [about]: the hour is a guess.
  static String arrival(
    DateTime at, {
    required DateTime now,
    bool about = false,
  }) {
    final left = at.difference(now);
    return 'Llegas ${about ? '~' : ''}${time(at)}'
        '${left.inSeconds < 30 ? '' : ', en ${duration(left)}'}';
  }

  /// Rounded minutes (at least 1).
  static int minutes(Duration d) {
    final m = (d.inSeconds / 60).round();
    return m < 1 ? 1 : m;
  }

  /// "350 m" / "1,2 km".
  static String distance(double meters) {
    // Rounded to 10 m; a few metres would otherwise read "0 m".
    if (meters < 10) return 'menos de 10 m';
    if (meters < 1000) return '${(meters / 10).round() * 10} m';
    return '${(meters / 1000).toStringAsFixed(1).replaceAll('.', ',')} km';
  }

  /// "hace 4 min", "hace un momento".
  static String ago(DateTime t, [DateTime? now]) {
    final diff = (now ?? DateTime.now()).difference(t);
    if (diff.inMinutes < 1) return 'hace un momento';
    if (diff.inMinutes < 60) return 'hace ${diff.inMinutes} min';
    return 'hace ${diff.inHours} h';
  }

  /// Headway label: "cada 4 min", "cada 4–8 min".
  static String headway(double peak, double offPeak) {
    final p = peak.round();
    final o = offPeak.round();
    if (p == o) return 'cada $p min';
    final lo = p < o ? p : o;
    final hi = p < o ? o : p;
    return 'cada $lo–$hi min';
  }

  /// Plural helper.
  static String plural(int n, String one, String many) =>
      '$n ${n == 1 ? one : many}';
}

/// Lowercases and strips Spanish diacritics for tolerant search.
String normalizeForSearch(String s) {
  const from = 'áàäâéèëêíìïîóòöôúùüûñç';
  const to = 'aaaaeeeeiiiioooouuuunc';
  final buf = StringBuffer();
  for (final ch in s.toLowerCase().runes) {
    final c = String.fromCharCode(ch);
    final i = from.indexOf(c);
    buf.write(i >= 0 ? to[i] : c);
  }
  return buf.toString().trim();
}
