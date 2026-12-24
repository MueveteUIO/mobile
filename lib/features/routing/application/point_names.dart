import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';

import '../../../core/geo/geo_utils.dart';
import '../../../data/providers.dart';
import '../../map/traffic/road_network.dart';
import 'places.dart';
import 'place_search.dart' show closestApproach, cornerName;

/// A point picked on the map, called by what a rider would say to find it:
/// the corner it is on, or else the known place, the stop or the
/// neighbourhood next to it. "Punto en el mapa" only where there is nothing.
Place placeAtPoint(
  LatLng p, {
  RoadNetwork? roads,
  List<Place> known = const [],
  List<Stop> stops = const [],
}) {
  if (roads != null) {
    final corner = _corner(p, roads);
    if (corner != null) return Place.point(p, name: corner);
  }
  final near =
      _nearest(p, [
        for (final k in known)
          if (k.kind == PlaceKind.landmark && k.group != 'barrio')
            (k.name, k.position, 0),
      ], within: 100) ??
      _nearest(p, [
        for (final s in stops) (s.name, s.position, 0),
        for (final k in known)
          if (_halfWidth(k) case final reach?) (k.name, k.position, reach),
      ], within: 250) ??
      _nearest(p, [
        for (final k in known)
          // "Near Quito" says nothing.
          if (k.kind == PlaceKind.landmark &&
              k.group == 'barrio' &&
              k.name != 'Quito')
            (k.name, k.position, 0),
      ], within: 1000);
  return near == null ? Place.point(p) : Place.near(p, near);
}

/// How far from the point that marks it one is still in a place, in meters:
/// someone in the middle of a campus is at the university, not at the stop
/// past its fence.
double? _halfWidth(Place k) => k.kind != PlaceKind.landmark
    ? null
    : switch (k.subtitle?.split(',').first) {
        'Universidad' || 'Aeropuerto' => 150,
        'Centro comercial' || 'Estadio' || 'Hospital' || 'Terminal' => 80,
        'Parque' => 60,
        _ => null,
      };

/// The main street and the one it crosses, when [p] is where they meet.
String? _corner(LatLng p, RoadNetwork roads) {
  const reach = 60.0;
  final here = [
    for (final s in roads.segments)
      if (s.name != null &&
          _mayReach(p, s.points, reach) &&
          GeoUtils.snapToPolyline(p, s.points)!.distance <= reach)
        s,
  ];
  (double, String)? best;
  for (final (i, a) in here.indexed) {
    for (final b in here.skip(i + 1)) {
      if (a.name == b.name) continue;
      // Side by side is not a corner.
      final meet = closestApproach(a.points, b.points);
      if (meet == null || meet.$1 > 15) continue;
      final d = GeoUtils.haversine(p, meet.$2);
      if (d > reach * 1.5 || d >= (best?.$1 ?? double.infinity)) continue;
      final main = a.roadClass.index <= b.roadClass.index;
      best = (
        d,
        cornerName(main ? a.name! : b.name!, main ? b.name! : a.name!),
      );
    }
  }
  return best?.$2;
}

/// Whether some part of [line] can be within [meters] of [p]: its box, grown.
bool _mayReach(LatLng p, List<LatLng> line, double meters) {
  final grow = meters / 110000;
  var south = double.infinity, north = -double.infinity;
  var west = double.infinity, east = -double.infinity;
  for (final q in line) {
    south = math.min(south, q.latitude);
    north = math.max(north, q.latitude);
    west = math.min(west, q.longitude);
    east = math.max(east, q.longitude);
  }
  return p.latitude > south - grow &&
      p.latitude < north + grow &&
      p.longitude > west - grow &&
      p.longitude < east + grow;
}

/// The nearest of [places] (name, where, how far from there it reaches).
String? _nearest(
  LatLng p,
  List<(String, LatLng, double)> places, {
  required double within,
}) {
  String? name;
  var best = within;
  for (final (n, at, reach) in places) {
    final d = math.max(0.0, GeoUtils.haversine(p, at) - reach);
    if (d <= best) {
      best = d;
      name = n;
    }
  }
  return name;
}

/// Names a point with whatever has loaded so far.
final pointNamesProvider = Provider<Place Function(LatLng)>((ref) {
  final roads = ref.watch(roadNetworkProvider).value;
  final known = ref.watch(placeIndexProvider).value?.places ?? const <Place>[];
  final stops =
      ref.watch(transitNetworkProvider).value?.stops ?? const <Stop>[];
  return (p) => placeAtPoint(p, roads: roads, known: known, stops: stops);
});
