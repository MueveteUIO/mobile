import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:maplibre_gl/maplibre_gl.dart' as ml;

import '../../../core/theme/app_tokens.dart';
import '../../../data/providers.dart';
import '../application/location_controller.dart';
import '../vector/vector_map.dart';

/// Lines of [net] as GeoJSON, ranked so Metro and BRT draw wider and on top.
@visibleForTesting
Map<String, Object> networkLines(TransitNetwork net) => Geo.collection([
  for (final l in net.lines)
    ?Geo.line(l.shape, {
      'color': cssHex(l.colorValue),
      'rank': switch (l.mode) {
        TransitMode.metro => 3,
        TransitMode.trolebus || TransitMode.ecovia || TransitMode.corredor => 2,
        _ => 1,
      },
    }),
]);

/// Phase 2 preview: the whole network on the GPU vector map. Lines, stops
/// (clustered natively while zoomed out) and the rider are style layers,
/// so they stay crisp at any zoom, rotate and tilt with the map.
class VectorMapPreviewScreen extends ConsumerStatefulWidget {
  const VectorMapPreviewScreen({super.key});

  @override
  ConsumerState<VectorMapPreviewScreen> createState() =>
      _VectorMapPreviewScreenState();
}

class _VectorMapPreviewScreenState
    extends ConsumerState<VectorMapPreviewScreen> {
  ml.MapLibreMapController? _map;
  bool _styleReady = false;
  bool _tilted = false;

  static const _epn = ml.LatLng(-0.2105, -78.4890);

  @override
  void initState() {
    super.initState();
    ref.listenManual(locationControllerProvider.select((s) => s.position), (
      _,
      p,
    ) {
      if (p != null) _showRider(p);
    });
  }

  Future<void> _onStyleLoaded() async {
    final map = _map;
    if (map == null || !mounted) return;
    final dark = Theme.of(context).brightness == Brightness.dark;
    await addBuildings(map, dark: dark);
    final net = ref.read(transitNetworkProvider).value;
    if (net != null) await _addNetwork(map, net);
    await addRider(map, at: ref.read(locationControllerProvider).position);
    _styleReady = true;
  }

  Future<void> _addNetwork(
    ml.MapLibreMapController map,
    TransitNetwork net,
  ) async {
    await map.addGeoJsonSource('lines', networkLines(net));
    await map.addLineLayer(
      'lines',
      'lines',
      const ml.LineLayerProperties(
        lineColor: ['get', 'color'],
        lineJoin: 'round',
        lineCap: 'round',
        lineOpacity: 0.85,
        lineWidth: [
          'interpolate',
          ['linear'],
          ['zoom'],
          11,
          [
            '*',
            1.2,
            ['get', 'rank'],
          ],
          16,
          [
            '*',
            2.5,
            ['get', 'rank'],
          ],
        ],
        lineSortKey: ['get', 'rank'],
      ),
    );
    // Thousands of stops: grouped into counted bubbles until zoom 15, so
    // the city view is readable and the GPU, not Dart, does the work.
    await map.addSource(
      'stops',
      ml.GeojsonSourceProperties(
        data: Geo.collection([
          for (final s in net.stops) Geo.point(s.position),
        ]),
        cluster: true,
        clusterRadius: 44,
        clusterMaxZoom: 14,
      ),
    );
    await map.addCircleLayer(
      'stops',
      'stop-clusters',
      const ml.CircleLayerProperties(
        circleColor: VectorStyle.rider,
        circleOpacity: 0.9,
        circleStrokeColor: '#FFFFFF',
        circleStrokeWidth: 2,
        circleRadius: [
          'step',
          ['get', 'point_count'],
          12,
          20,
          16,
          100,
          21,
        ],
      ),
      filter: ['has', 'point_count'],
    );
    await map.addSymbolLayer(
      'stops',
      'stop-cluster-count',
      const ml.SymbolLayerProperties(
        textField: ['get', 'point_count_abbreviated'],
        textFont: VectorStyle.fontBold,
        textSize: 12,
        textColor: '#FFFFFF',
        textAllowOverlap: true,
      ),
      filter: ['has', 'point_count'],
    );
    await map.addCircleLayer(
      'stops',
      'stops',
      const ml.CircleLayerProperties(
        circleRadius: [
          'interpolate',
          ['linear'],
          ['zoom'],
          13,
          2.5,
          17,
          5,
        ],
        circleColor: '#FFFFFF',
        circleStrokeColor: '#3C3F48',
        circleStrokeWidth: 1.5,
      ),
      filter: [
        '!',
        ['has', 'point_count'],
      ],
    );
  }

  Future<void> _showRider(LatLng p) async {
    final map = _map;
    if (map == null || !_styleReady) return;
    await moveRider(map, p);
  }

  Future<void> _toggleTilt() async {
    final map = _map;
    if (map == null) return;
    setState(() => _tilted = !_tilted);
    final cam = map.cameraPosition;
    await map.animateCamera(
      ml.CameraUpdate.newCameraPosition(
        ml.CameraPosition(
          target: cam?.target ?? _epn,
          zoom: _tilted ? 16.5 : (cam?.zoom ?? 14),
          bearing: cam?.bearing ?? 0,
          tilt: _tilted ? 60 : 0,
        ),
      ),
      duration: const Duration(milliseconds: 600),
    );
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    // Load the network before the style asks for it.
    ref.watch(transitNetworkProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Mapa vectorial (beta)')),
      body: ml.MapLibreMap(
        styleString: VectorStyle.of(dark: dark),
        initialCameraPosition: const ml.CameraPosition(target: _epn, zoom: 13),
        onMapCreated: (c) => _map = c,
        onStyleLoadedCallback: _onStyleLoaded,
        trackCameraPosition: true,
        compassEnabled: true,
        minMaxZoomPreference: const ml.MinMaxZoomPreference(10, 19),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _toggleTilt,
        icon: Icon(_tilted ? Icons.map_outlined : Icons.view_in_ar),
        label: Text(_tilted ? 'Vista plana' : 'Vista 3D'),
      ),
      floatingActionButtonLocation: FloatingActionButtonLocation.endFloat,
      bottomNavigationBar: const Padding(
        padding: EdgeInsets.all(AppSpacing.sm),
        child: Text(
          'Teselas vectoriales de OpenFreeMap (OpenStreetMap), dibujadas con '
          'la GPU. En el modo viaje el mapa se inclina y sigue al bus.',
          textAlign: TextAlign.center,
        ),
      ),
    );
  }
}
