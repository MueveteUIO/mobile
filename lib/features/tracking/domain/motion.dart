import 'package:latlong2/latlong.dart';

import '../../../core/geo/geo.dart';

/// How the rider moves, whatever the trip says.
class Motion {
  final List<({LatLng p, DateTime at})> _trail = [];
  ({LatLng p, DateTime at})? _rest;

  /// Logarithm of how much likelier it is to be on a vehicle than on foot.
  double _odds = _atFirst;
  DateTime? _strollingSince;

  /// One to four: most trips begin on foot.
  static const _atFirst = -1.4;

  /// No amount of evidence takes longer than half a minute to undo.
  static const _sure = 4.0;

  /// Over less time than this, the noise of the GPS looks like movement.
  static const _stretch = Duration(seconds: 6);

  /// A bus crosses the walking pace each time it brakes, and leaves it soon.
  static const _strolling = Duration(seconds: 15);

  DateTime? get last => _trail.lastOrNull?.at;

  /// Whether the rider goes on a vehicle. Standing still says nothing: a bus
  /// in a jam is still a bus, and it takes a while of walking to have got
  /// off. The pace of one moment is no answer, as a third of the time on a
  /// bus in Quito goes by standing still.
  bool get onWheels => _odds > 0;

  /// The rider got off, by other signs than their pace.
  void alight() {
    _odds = _atFirst;
    _strollingSince = null;
  }

  void add(LatLng p, DateTime at) {
    final before = last;
    _trail
      ..add((p: p, at: at))
      ..removeWhere((f) => at.difference(f.at) > const Duration(seconds: 30));
    final rest = _rest;
    if (rest == null || GeoUtils.haversine(rest.p, p) > 40) {
      _rest = (p: p, at: at);
    }
    if (before != null) _weigh(at, at.difference(before));
  }

  /// Adds what the last seconds say of being on a vehicle or on foot
  /// (sequential test of Wald).
  void _weigh(DateTime at, Duration since) {
    if (since > const Duration(minutes: 2)) {
      _odds = _atFirst;
      _strollingSince = null;
      return;
    }
    final from = _trail.reversed
        .where((f) => at.difference(f.at) >= _stretch)
        .firstOrNull;
    if (from == null) return;
    final pace = _paceFrom(from);
    final walks = pace >= 0.6 && pace < 2.1;
    _strollingSince = walks ? _strollingSince ?? at : null;
    final weight = switch (pace) {
      < 0.6 => 0.0,
      < 2.1 => at.difference(_strollingSince!) < _strolling ? 0.0 : -0.34,
      < 2.5 => 0.0,
      < 3.5 => 0.2,
      _ => 0.8,
    };
    final seconds = (since.inMilliseconds / 1000).clamp(0.0, 10.0);
    _odds = (_odds + weight * seconds).clamp(-_sure, _sure);
  }

  /// Metres per second over the last half minute: straight from the oldest
  /// fix to the newest, so noise around one place does not add up. Zero until
  /// there are ten seconds to tell.
  double get speed {
    if (_trail.length < 2) return 0;
    final a = _trail.first;
    return last!.difference(a.at) < const Duration(seconds: 10)
        ? 0
        : _paceFrom(a);
  }

  double _paceFrom(({LatLng p, DateTime at}) a) {
    final b = _trail.last;
    return GeoUtils.haversine(a.p, b.p) /
        (b.at.difference(a.at).inMilliseconds / 1000);
  }

  /// How long the rider has stayed in the same place.
  Duration restedFor(DateTime at) =>
      _rest == null ? Duration.zero : at.difference(_rest!.at);
}
