import 'package:latlong2/latlong.dart';
import 'package:muevete_uio/core/geo/geo.dart';
import 'package:muevete_uio/data/models/models.dart';
import 'package:muevete_uio/features/routing/domain/itinerary.dart';

const _base = LatLng(-0.20, -78.49);
final DateTime tripStart = DateTime(2027, 1, 4, 7);

/// Point [east], [north] metres from the base.
LatLng metres(double east, double north) =>
    LatLng(_base.latitude + north / 111320, _base.longitude + east / 111320);

Stop namedStop(String id, LatLng p) =>
    Stop(id: id, name: id, position: p, modes: const [TransitMode.busUrbano]);

/// A 3 km avenue north with a stop every 500 m, planned at 5 m/s, then a
/// short walk east. The last stop can be further, at [last] metres.
Itinerary straightTrip({
  List<LatLng>? path,
  TransitLine? line,
  DateTime? starts,
  double last = 3000,
}) {
  final stops = [
    for (var i = 0; i < 6; i++) namedStop('s$i', metres(0, i * 500.0)),
    namedStop('s6', metres(0, last)),
  ];
  final road = path ?? [for (final s in stops) s.position];
  final ride = Leg(
    type: LegType.ride,
    line: line,
    from: stops.first,
    to: stops.last,
    intermediate: stops.sublist(1, 6),
    path: road,
    duration: Duration(seconds: last ~/ 5 + 240),
    wait: const Duration(seconds: 240),
    startTime: starts ?? tripStart,
    distanceMeters: GeoUtils.polylineLength(road),
  );
  final dest = namedStop('destination', metres(200, last));
  final walk = Leg(
    type: LegType.walk,
    from: stops.last,
    to: dest,
    path: [stops.last.position, dest.position],
    duration: const Duration(seconds: 150),
    startTime: tripStart,
    distanceMeters: 200,
  );
  return Itinerary(
    legs: [ride, walk],
    duration: ride.duration + walk.duration,
    cost: 0.4,
    transfers: 0,
    walkMeters: 200,
    departAt: tripStart,
  );
}
