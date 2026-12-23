import 'package:latlong2/latlong.dart';

import '../../../core/geo/geo.dart';
import 'compass.dart';

/// Decides which fixes are worth moving the position mark for.
///
/// The map animates the mark towards every position it is given, even one
/// it is already at, and each animation redraws the whole map (and, over
/// it, the app) for as long as it lasts. With a fix a second that never
/// ends: a phone lying on a table draws as much as one on a bus.
class PuckGate {
  /// Metres the mark has to move: about three pixels at street zoom.
  static const _step = 2.0;

  /// Degrees the course has to turn.
  static const _turn = 5.0;

  /// The map greys the mark out after 30 s without news.
  static const _refresh = Duration(seconds: 20);

  ({LatLng at, double? accuracy, double? heading, DateTime when})? _last;

  /// Whether to send this fix. Measured from the last one sent, so a slow
  /// walk adds up instead of being lost.
  bool admits(
    LatLng at, {
    double? accuracy,
    double? heading,
    required DateTime now,
  }) {
    final last = _last;
    final pass =
        last == null ||
        now.difference(last.when).abs() >= _refresh ||
        GeoUtils.haversine(last.at, at) >= _step ||
        _circleChanged(last.accuracy, accuracy) ||
        _turned(last.heading, heading);
    if (pass) {
      _last = (at: at, accuracy: accuracy, heading: heading, when: now);
    }
    return pass;
  }

  /// The next fix goes through whatever it is: the map lost the mark (a
  /// new style) and needs it again.
  void reset() => _last = null;

  static bool _turned(double? from, double? to) =>
      to != null && (from == null || angleDelta(from, to).abs() >= _turn);

  /// A quarter bigger or smaller, and by metres someone would notice.
  static bool _circleChanged(double? from, double? to) {
    if (from == null || to == null) return from != to;
    final d = (to - from).abs();
    return d >= 3 && d >= from * 0.25;
  }
}
