/// Spanish (Ecuador) formatting helpers (DESIGN.md › Contenido y tono).
library;

import 'dart:math' as math;

import 'package:flutter/material.dart' show TimeOfDay;

import '../clock.dart';

abstract final class Fmt {
  static String _two(int v) => v.toString().padLeft(2, '0');

  /// 24 h clock: "07:54". Seconds are dropped, as on the phone's own clock: an
  /// hour to leave is never late.
  static String time(DateTime t) => '${_two(t.hour)}:${_two(t.minute)}';

  /// [t] to the nearest minute, as [duration] rounds: leaving at 08:30, a trip
  /// of "44 min" gets there at 09:14, not at 09:13.
  static DateTime nearestMinute(DateTime t) =>
      t.add(const Duration(seconds: 30));

  /// 24 h clock of an arrival.
  static String eta(DateTime t) => time(nearestMinute(t));

  /// 24 h clock for a [TimeOfDay].
  static String timeOfDay(TimeOfDay t) => '${_two(t.hour)}:${_two(t.minute)}';

  static const _months = [
    'enero', 'febrero', 'marzo', 'abril', 'mayo', 'junio', //
    'julio', 'agosto', 'septiembre', 'octubre', 'noviembre', 'diciembre',
  ];

  /// "1 de enero".
  static String dayMonth(DateTime d) => '${d.day} de ${_months[d.month - 1]}';

  /// "1 ene 2027", never cut at the end of a line.
  static String shortDate(DateTime d) =>
      '${d.day}\u00A0${_months[d.month - 1].substring(0, 3)}\u00A0${d.year}';

  /// "octubre de 2021".
  static String month(DateTime d) => '${_months[d.month - 1]} de ${d.year}';

  static const _weekdays = [
    'lunes', 'martes', 'miércoles', 'jueves', 'viernes', 'sábado', //
    'domingo',
  ];

  /// "mañana a las 05:00", "el lunes a las 05:00"; today, only the hour.
  static String when(DateTime t, DateTime now) {
    final days = DateTime.utc(
      t.year,
      t.month,
      t.day,
    ).difference(DateTime.utc(now.year, now.month, now.day)).inDays;
    final hour = 'a las ${time(t)}';
    return switch (days) {
      0 => hour,
      1 => 'mañana $hour',
      < 7 => 'el ${_weekdays[t.weekday - 1]} $hour',
      _ => 'el ${dayMonth(t)} $hour',
    };
  }

  /// USD with decimal point, as used in Ecuador: "$0.45".
  static String money(double v) => '\$${v.toStringAsFixed(2)}';

  /// Spoken money for TalkBack: "45 centavos", "1 dólar con 20 centavos",
  /// "gratis".
  static String moneySpoken(double v) {
    final cents = (v * 100).round();
    if (cents == 0) return 'gratis';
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
    if (m % 60 == 0) return '${m ~/ 60} h';
    return '${m ~/ 60} h ${_two(m % 60)} min';
  }

  /// "Llegas 08:25, en 12 min", without the wait when there is none left.
  /// The wait is counted from the minute the phone shows, so that both add up,
  /// but never says a minute more than what is left. [about]: the hour is a
  /// guess.
  static String arrival(
    DateTime at, {
    required DateTime now,
    bool about = false,
  }) {
    final left = at.difference(now);
    final wait = Duration(
      minutes: math.min(
        nearestMinute(at).difference(wholeMinute(now)).inMinutes,
        (left.inSeconds / 60).ceil(),
      ),
    );
    return 'Llegas ${about ? '~' : ''}${eta(at)}'
        '${left.inSeconds < 30 ? '' : ', en ${duration(wait)}'}';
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
    final tens = (meters / 10).round() * 10;
    if (tens < 1000) return '$tens m';
    return '${(meters / 1000).toStringAsFixed(1).replaceAll('.', ',')} km';
  }

  /// "hace 4 min", "hace un momento".
  static String ago(DateTime t, DateTime now) {
    final diff = now.difference(t);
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
