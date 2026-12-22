import 'dart:math' as math;

import 'package:latlong2/latlong.dart';

import 'geo_utils.dart';

/// A search hit returned by [SpatialIndex.within] / [SpatialIndex.nearest].
class SpatialHit<T> {
  /// Creates a hit.
  const SpatialHit(this.item, this.distance);

  /// The indexed item.
  final T item;

  /// Great-circle distance from the query point, in meters.
  final double distance;
}

/// Uniform grid (bucket) index over geographic points for fast radius and
/// k-nearest queries. Built once; queries are O(items in nearby cells).
class SpatialIndex<T> {
  /// Builds an index over [items] using [positionOf] to locate each one.
  /// [cellSizeMeters] should be close to the typical query radius.
  SpatialIndex(
    Iterable<T> items,
    this.positionOf, {
    this.cellSizeMeters = 500,
  }) {
    for (final item in items) {
      final p = positionOf(item);
      (_cells[_key(_row(p.latitude), _col(p.longitude))] ??= []).add(item);
      _count++;
    }
  }

  /// Extracts the coordinate of an item.
  final LatLng Function(T item) positionOf;

  /// Grid cell size in meters.
  final double cellSizeMeters;

  final Map<int, List<T>> _cells = {};
  int _count = 0;

  // Quito is at the equator, so a fixed degree size per cell is accurate.
  double get _cellDeg => cellSizeMeters / 111320.0;

  /// Number of indexed items.
  int get length => _count;

  int _row(double lat) => (lat / _cellDeg).floor();
  int _col(double lng) => (lng / _cellDeg).floor();
  static int _key(int r, int c) => (r + 1000000) * 2000003 + (c + 1000000);

  /// All items within [radiusMeters] of [center], sorted by distance.
  List<SpatialHit<T>> within(LatLng center, double radiusMeters) {
    final latFactor = math.max(0.2, math.cos(center.latitude * math.pi / 180));
    final rr = (radiusMeters / cellSizeMeters).ceil();
    final rc = (radiusMeters / (cellSizeMeters * latFactor)).ceil();
    final r0 = _row(center.latitude);
    final c0 = _col(center.longitude);
    final out = <SpatialHit<T>>[];
    for (var r = r0 - rr; r <= r0 + rr; r++) {
      for (var c = c0 - rc; c <= c0 + rc; c++) {
        final bucket = _cells[_key(r, c)];
        if (bucket == null) continue;
        for (final item in bucket) {
          final d = GeoUtils.haversine(center, positionOf(item));
          if (d <= radiusMeters) out.add(SpatialHit(item, d));
        }
      }
    }
    out.sort((a, b) => a.distance.compareTo(b.distance));
    return out;
  }

  /// The [k] nearest items within [maxRadiusMeters] (expanding search).
  List<SpatialHit<T>> nearest(
    LatLng center, {
    int k = 5,
    double maxRadiusMeters = 5000,
  }) {
    var radius = math.min(cellSizeMeters, maxRadiusMeters);
    while (true) {
      final hits = within(center, radius);
      if (hits.length >= k || radius >= maxRadiusMeters) {
        return hits.take(k).toList();
      }
      radius = math.min(radius * 2, maxRadiusMeters);
    }
  }
}
