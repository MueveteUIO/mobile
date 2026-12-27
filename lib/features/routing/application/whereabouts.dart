import 'dart:math' as math;

import 'package:latlong2/latlong.dart';

import '../../../core/geo/geo.dart';
import '../domain/itinerary.dart';

/// Where the rider stands before a trip begins.
enum Whereabouts {
  /// Where the trip begins, or on its way.
  onTheWay,

  /// Where the trip ends: it is planned the other way round.
  atDestination,

  /// Neither: the trip cannot begin from here.
  elsewhere,
}

/// Where someone at [here], give or take [accuracy] metres, stands with
/// respect to [trip].
///
/// A trip is planned from a pin or from a name, and the rider waits at a door
/// or at the next corner, so its beginning is a neighbourhood and not a point.
/// Past it, the trip can be joined halfway: on its first walk, at its stop or
/// already on the bus.
Whereabouts whereabouts(Itinerary trip, LatLng here, {double? accuracy}) {
  final off = accuracy ?? 0;
  final toStart = GeoUtils.haversine(here, trip.legs.first.from.position);
  final toEnd = GeoUtils.haversine(here, trip.legs.last.to.position);
  if (toStart <= math.max(_nearStart, off)) return Whereabouts.onTheWay;
  if (toEnd <= math.max(_nearEnd, off) && toEnd < toStart) {
    return Whereabouts.atDestination;
  }
  final toWay = trip.legs
      .map((l) => GeoUtils.snapToPolyline(here, l.path)?.distance)
      .nonNulls
      .fold(double.infinity, math.min);
  return toWay <= math.max(_nearWay, off)
      ? Whereabouts.onTheWay
      : Whereabouts.elsewhere;
}

const _nearStart = 300.0;
const _nearEnd = 200.0;
const _nearWay = 150.0;
