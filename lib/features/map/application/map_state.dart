import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';

import '../../../core/geo/geo.dart';
import '../../../data/providers.dart';

/// Spatial index of stops (built once per network).
final stopIndexProvider = Provider<SpatialIndex<Stop>?>((ref) {
  final network = ref.watch(transitNetworkProvider).value;
  if (network == null) return null;
  return SpatialIndex<Stop>(network.stops, (s) => s.position);
});

/// Point around which "Cerca de ti" and live reports are computed: the
/// user's position when known, else the (debounced) map center.
class MapFocusController extends Notifier<LatLng> {
  @override
  LatLng build() => QuitoGeo.center;

  /// Rounded to ~100 m so small pans do not resubscribe streams.
  void set(LatLng p) {
    final r = LatLng(
      (p.latitude * 1000).round() / 1000,
      (p.longitude * 1000).round() / 1000,
    );
    if (r != state) state = r;
  }
}

final mapFocusProvider = NotifierProvider<MapFocusController, LatLng>(
  MapFocusController.new,
);

/// A stop with its distance to the focus point.
typedef NearbyStop = ({Stop stop, double meters, List<TransitLine> lines});

/// Stops within 1 km of [mapFocusProvider] (max 6), nearest first. A stop
/// whose lines all pass at a nearer one adds nothing and is left out.
final nearbyStopsProvider = Provider<List<NearbyStop>?>((ref) {
  final index = ref.watch(stopIndexProvider);
  final network = ref.watch(transitNetworkProvider).value;
  if (index == null || network == null) return null;
  final focus = ref.watch(mapFocusProvider);
  final seen = <String>{};
  final out = <NearbyStop>[];
  for (final h in index.within(focus, 1000)) {
    final lines = network.linesAt(h.item.id);
    var adds = false;
    for (final l in lines) {
      if (seen.add(l.id)) adds = true;
    }
    if (!adds) continue;
    out.add((stop: h.item, meters: h.distance, lines: lines));
    if (out.length == 6) break;
  }
  return out;
});

/// Live reports around the focus point (3 km).
final focusReportsProvider = Provider<AsyncValue<List<UserReport>>>((ref) {
  final focus = ref.watch(mapFocusProvider);
  return ref.watch(nearbyReportsProvider(NearbyQuery(focus, radiusM: 3000)));
});

/// What the camera does with the rider's position.
enum CameraMode {
  /// The rider moves the map; the camera ignores the GPS.
  free,

  /// Centered on the rider, north up.
  follow,

  /// Centered on the rider, turned so the rider's heading points up.
  followHeading,
}
