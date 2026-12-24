import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';
import 'package:maplibre_gl/maplibre_gl.dart' as ml;

import '../../../core/theme/app_tokens.dart';
import '../../../data/providers.dart';
import '../application/location_controller.dart';
import '../application/map_state.dart';
import '../vector/vector_map.dart';
import '../widgets/map_credits.dart';
import 'widgets/map_layers.dart';

/// "Elegir en mapa": fixed center pin; pops with the chosen [LatLng].
/// Text search remains the alternative to dragging (WCAG 2.5.7).
class PickOnMapScreen extends ConsumerStatefulWidget {
  const PickOnMapScreen({super.key, this.title = 'Elegir en mapa'});

  final String title;

  @override
  ConsumerState<PickOnMapScreen> createState() => _PickOnMapScreenState();
}

class _PickOnMapScreenState extends ConsumerState<PickOnMapScreen>
    with RestingMap {
  final MapController _map = MapController();
  late LatLng _center =
      ref.read(locationControllerProvider).position ??
      ref.read(mapFocusProvider);

  ml.MapLibreMapController? _vector;

  /// The point under the pin.
  LatLng get _chosen {
    final t = _vector?.cameraPosition?.target;
    return t == null ? _center : LatLng(t.latitude, t.longitude);
  }

  @override
  void dispose() {
    _map.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: Text(widget.title)),
      body: Stack(
        children: [
          Positioned.fill(
            child: ref.watch(vectorMapsProvider)
                ? CreditedMap(
                    credits: MapSource.streets,
                    margin: const EdgeInsets.all(AppSpacing.md),
                    map: ml.MapLibreMap(
                      androidView: androidMapView,
                      styleString: VectorStyle.of(
                        dark: Theme.of(context).brightness == Brightness.dark,
                      ),
                      initialCameraPosition: ml.CameraPosition(
                        target: toMl(_center),
                        zoom: 15.5,
                      ),
                      trackCameraPosition: true,
                      onMapCreated: (c) {
                        _vector = c;
                        restWhenCovered(c);
                      },
                      compassEnabled: false,
                      tiltGesturesEnabled: false,
                      attributionButtonMargins: noCreditsButton,
                      minMaxZoomPreference: const ml.MinMaxZoomPreference(
                        10,
                        19,
                      ),
                    ),
                  )
                : AppMap(
                    controller: _map,
                    initialCenter: _center,
                    initialZoom: 15,
                    onPositionChanged: (camera, _) => _center = camera.center,
                    children: const [_PickLines()],
                  ),
          ),
          IgnorePointer(
            child: Center(
              child: Padding(
                padding: const EdgeInsets.only(bottom: 40),
                child: Icon(
                  Icons.location_on,
                  size: 48,
                  color: cs.secondary,
                  semanticLabel: 'Punto elegido (centro del mapa)',
                ),
              ),
            ),
          ),
          Positioned(
            left: AppSpacing.gutter,
            right: AppSpacing.gutter,
            bottom: AppSpacing.xxxl,
            child: SafeArea(
              top: false,
              child: FilledButton.icon(
                onPressed: () => context.pop(_chosen),
                icon: const Icon(Icons.check),
                label: const Text('Elegir este punto'),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _PickLines extends ConsumerWidget {
  const _PickLines();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lines = ref.watch(
      transitNetworkProvider.select((n) => n.value?.lines),
    );
    if (lines == null) return const SizedBox.shrink();
    return ModeLinesLayer(lines: lines, dim: true, busMinZoom: 14);
  }
}
