import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_tokens.dart';
import '../widgets/uio_map.dart';
import 'road_network.dart';
import 'traffic_model.dart';

/// Live traffic tiles (TomTom) drawn right above the basemap. Only built
/// when [liveTrafficAvailable].
Widget liveTrafficTiles({required bool dark}) => Opacity(
  opacity: 0.9,
  child: TileLayer(
    urlTemplate: tomTomFlowTemplate(dark: dark),
    userAgentPackageName: UioMap.userAgentPackageName,
    maxNativeZoom: 18,
  ),
);

/// Estimated traffic drawn as Google-Maps-style colored road strokes.
///
/// Level of detail follows the zoom (like the transit lines): below 12.5
/// only expressways, below 14 expressways and primary avenues, then every
/// main road. Polylines are cached per snapshot, zoom tier and theme.
class EstimatedTrafficLayer extends ConsumerStatefulWidget {
  const EstimatedTrafficLayer({super.key});

  @override
  ConsumerState<EstimatedTrafficLayer> createState() =>
      _EstimatedTrafficLayerState();
}

class _EstimatedTrafficLayerState extends ConsumerState<EstimatedTrafficLayer> {
  Object? _key;
  List<Polyline> _cache = const [];

  static int _tier(double zoom) =>
      zoom < 12.5 ? 0 : (zoom < 14 ? 1 : (zoom < 16 ? 2 : 3));

  static bool _visible(RoadSegment s, int tier) => switch (tier) {
    0 => s.roadClass == RoadClass.trunk,
    1 => s.roadClass == RoadClass.trunk || s.roadClass == RoadClass.primary,
    _ => true,
  };

  List<Polyline> _build(TrafficSnapshot snap, int tier, Brightness b) {
    final width = switch (tier) {
      0 => 2.5,
      1 => 3.5,
      2 => 4.5,
      _ => 6.0,
    };
    final casing = b == Brightness.dark
        ? AppColorsDark.mapCasing
        : AppColorsLight.mapCasing;
    // Draw calm roads first so jams sit on top at junctions.
    final byLevel = List.generate(
      TrafficLevel.values.length,
      (_) => <Polyline>[],
    );
    for (final s in snap.network.segments) {
      if (!_visible(s, tier)) continue;
      final l = snap.levelOf(s.id);
      if (l == TrafficLevel.fluido) {
        // Free flow is the quiet default: a thin translucent stroke on the
        // main avenues only, so it never competes with the Ecovía green or
        // the bus lines. Full weight starts at "moderado".
        if (s.roadClass != RoadClass.trunk &&
            s.roadClass != RoadClass.primary) {
          continue;
        }
        byLevel[l.index].add(
          Polyline(
            points: s.points,
            color: l.color(b).withValues(alpha: 0.5),
            strokeWidth: width * 0.5,
            strokeCap: StrokeCap.round,
            strokeJoin: StrokeJoin.round,
          ),
        );
        continue;
      }
      byLevel[l.index].add(
        Polyline(
          points: s.points,
          color: l.color(b),
          strokeWidth: width,
          borderStrokeWidth: tier >= 2 ? 1.2 : 0.6,
          borderColor: casing.withValues(alpha: 0.85),
          strokeCap: StrokeCap.round,
          strokeJoin: StrokeJoin.round,
        ),
      );
    }
    return [for (final list in byLevel) ...list];
  }

  @override
  Widget build(BuildContext context) {
    final snap = ref.watch(trafficSnapshotProvider);
    if (snap == null) return const SizedBox.shrink();
    final tier = _tier(MapCamera.of(context).zoom);
    final b = Theme.of(context).brightness;
    final key = (snap, tier, b);
    if (key != _key) {
      _key = key;
      _cache = _build(snap, tier, b);
    }
    return PolylineLayer(polylines: _cache, simplificationTolerance: 0.5);
  }
}
