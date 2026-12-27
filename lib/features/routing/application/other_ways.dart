import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart' show LatLng;

import '../../../core/geo/geo.dart';
import '../../../core/widgets/formatters.dart';
import '../../live/application/live.dart';
import '../domain/routing.dart';
import 'route_query.dart';

/// Another way to go, to draw next to the one being looked at.
@immutable
class OtherWay {
  const OtherWay(this.index, this.itinerary, this.apart);

  /// Its place in the list of the planner, the one in `/routes/:index`.
  final int index;
  final Itinerary itinerary;

  /// Where it goes farthest from the rest, clear of the pin of the
  /// destination: the place to write about it.
  final LatLng apart;
}

/// The other ways to go on [query], seen from the one at [index]. A bus that
/// is not coming is not one of them.
final otherWaysProvider = Provider.autoDispose
    .family<List<OtherWay>, ({RouteQuery query, int index})>((ref, seen) {
      final options =
          ref.watch(routeOptionsProvider(seen.query.base)).value ?? const [];
      if (seen.index >= options.length) return const [];
      final live = ref.watch(
        lineStatusesProvider(
          statusKey([for (final it in options) ...it.lines]),
        ),
      );
      return otherWays(
        options,
        seen.index,
        skip: (it) =>
            it.lines.any((l) => live[l.id]?.state == ServiceState.suspected),
      );
    });

/// Closer than this all along, two ways look like one on the map: the same
/// avenue, or the next street.
const _sameWay = 150.0;

/// How often a way is measured against the rest.
const _every = 100.0;

/// The part of the map around the destination that its pin needs.
const _pin = 0.2;

/// The [most] first of [options] that go somewhere else than the [chosen]
/// one, and than each other. The ones to [skip] are left out.
List<OtherWay> otherWays(
  List<Itinerary> options,
  int chosen, {
  bool Function(Itinerary)? skip,
  int most = 2,
}) {
  // The corners of the streets do not matter from this far.
  List<LatLng> line(Itinerary it) => GeoUtils.simplify(it.fullPath, 15);
  final drawn = [line(options[chosen])];
  final found = <int>[];
  for (var i = 0; i < options.length && found.length < most; i++) {
    if (i == chosen || (skip?.call(options[i]) ?? false)) continue;
    final path = line(options[i]);
    final far = _farthest(path, drawn);
    if (far == null || far.distance < _sameWay) continue;
    found.add(i);
    drawn.add(path);
  }
  final end = drawn.first.last;
  final around =
      _pin *
      [
        for (final path in drawn)
          for (final p in path) GeoUtils.haversine(end, p),
      ].reduce(math.max);
  LatLng? apart(int n) {
    final rest = [
      for (final (m, path) in drawn.indexed)
        if (m != n) path,
    ];
    final far = _farthest(
      drawn[n],
      rest,
      where: (p) => GeoUtils.haversine(end, p) > around,
    );
    return far != null && far.distance >= _sameWay
        ? far.point
        : _farthest(drawn[n], rest)?.point;
  }

  return [
    for (final (n, i) in found.indexed)
      if (apart(n + 1) case final at?) OtherWay(i, options[i], at),
  ];
}

/// The point of [path] farthest from all the [others], of those [where] it
/// may be.
({LatLng point, double distance})? _farthest(
  List<LatLng> path,
  List<List<LatLng>> others, {
  bool Function(LatLng)? where,
}) {
  ({LatLng point, double distance})? best;
  for (final p in _spots(path)) {
    if (!(where?.call(p) ?? true)) continue;
    var near = double.infinity;
    for (final other in others) {
      final d = GeoUtils.snapToPolyline(p, other)?.distance;
      if (d != null && d < near) near = d;
    }
    if (near.isFinite && near > (best?.distance ?? -1)) {
      best = (point: p, distance: near);
    }
  }
  return best;
}

Iterable<LatLng> _spots(List<LatLng> path) sync* {
  for (var i = 0; i + 1 < path.length; i++) {
    final a = path[i], b = path[i + 1];
    final parts = (GeoUtils.haversine(a, b) / _every).ceil();
    for (var k = 0; k < parts; k++) {
      yield GeoUtils.lerp(a, b, k / parts);
    }
  }
  if (path.isNotEmpty) yield path.last;
}

/// How [other] compares with the [chosen] way: when it gets there, by the
/// clock that both show, and what it costs if that changes.
String comparedWith(Itinerary chosen, Itinerary other) {
  DateTime minute(Itinerary it) {
    final t = Fmt.nearestMinute(it.arriveAt);
    return DateTime(t.year, t.month, t.day, t.hour, t.minute);
  }

  final late = minute(other).difference(minute(chosen)).inMinutes;
  final dearer = ((other.cost - chosen.cost) * 100).round();
  String than(String much, int sign) => '$much ${sign > 0 ? 'más' : 'menos'}';
  return [
    if (late != 0)
      than(Fmt.duration(Duration(minutes: late.abs())), late)
    else
      'Igual de rápida',
    if (dearer != 0) than(Fmt.money(dearer.abs() / 100), dearer),
  ].join('\n');
}
