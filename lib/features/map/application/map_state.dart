import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';

import '../../../core/clock.dart';
import '../../../core/geo/geo.dart';
import '../../../data/providers.dart';
import '../../routing/domain/routing.dart';
import 'location_controller.dart';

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
  LatLng build() => ref.read(openingPlaceProvider) ?? QuitoGeo.center;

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

/// Stops within 1 km of a point and the walk to each, quickest first. A stop
/// no street leads to is left out; until the streets are read, walks are
/// estimated.
final stopsOnFootProvider = Provider.autoDispose
    .family<List<({Stop stop, Walk walk})>?, LatLng>((ref, point) {
      final index = ref.watch(stopIndexProvider);
      if (index == null) return null;
      const config = RoutingConfig();
      final router = ref.watch(
        networkGraphProvider.select((g) => g.value?.walks),
      );
      final walks = (router ?? config.straightWalks).from(
        point,
        reach: config.maxAccessMeters * config.walkReachFactor,
      );
      return [
        for (final h in index.within(point, config.maxAccessMeters))
          if (walks.walk(h.item.position) case final walk?)
            (stop: h.item, walk: walk),
      ]..sort((a, b) => a.walk.seconds.compareTo(b.walk.seconds));
    });

/// A stop, the walk to it from the focus point and the lines there.
typedef NearbyStop = ({Stop stop, Walk walk, List<TransitLine> lines});

/// Stops around [mapFocusProvider] (max 6), quickest to reach first. A stop
/// whose lines all pass at a nearer one adds nothing and is left out.
final nearbyStopsProvider = Provider<List<NearbyStop>?>((ref) {
  final network = ref.watch(transitNetworkProvider).value;
  final stops = ref.watch(stopsOnFootProvider(ref.watch(mapFocusProvider)));
  if (stops == null || network == null) return null;
  final now = ref.watch(screenTimeProvider);
  final seen = <String>{};
  final out = <NearbyStop>[];
  for (final (:stop, :walk) in stops) {
    final lines = network.linesToCatchAt(stop.id, now);
    var adds = false;
    for (final l in lines) {
      if (seen.add(l.id)) adds = true;
    }
    if (!adds) continue;
    out.add((stop: stop, walk: walk, lines: lines));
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
