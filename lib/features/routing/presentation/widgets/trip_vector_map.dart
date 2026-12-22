import 'dart:math' show Point;

import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';
import 'package:maplibre_gl/maplibre_gl.dart' as ml;

import '../../../../core/geo/geo.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/mode_ui.dart';
import '../../../map/vector/map_style.dart';
import '../../../map/vector/vector_map.dart';
import '../../domain/routing.dart';

/// The color of the mode, the same as its badge: the dataset's own colors
/// clash with each other and with the alerts.
String _legColor(Leg leg, Brightness b) => cssHex(
  TransitModeStyle.of(
    leg.type == LegType.walk ? 'walk' : leg.line!.mode.styleKey,
    brightness: b,
  ).color.toARGB32(),
);

/// What trip mode draws, split by the rider's position: legs already done
/// and the traveled part of the current leg in grey, the rest in each
/// line's color (walks dashed), plus the stops where the rider boards and
/// gets off. Pure, so it is tested without the map engine.
@visibleForTesting
({Map<String, Object> done, Map<String, Object> ahead, double? bearing})
tripGeometry(
  Itinerary it, {
  required int? legIndex,
  required LatLng at,
  double? along,
  Brightness brightness = Brightness.light,
}) {
  final done = <Map<String, Object>>[];
  final ahead = <Map<String, Object>>[];
  double? bearing;
  void add(List<Map<String, Object>> to, Leg leg, List<LatLng> path) {
    final f = Geo.line(path, {
      'color': _legColor(leg, brightness),
      'walk': leg.type == LegType.walk,
    });
    if (f != null) to.add(f);
  }

  for (var i = 0; i < it.legs.length; i++) {
    final leg = it.legs[i];
    if (legIndex == null || i < legIndex) {
      add(done, leg, leg.path);
    } else if (i > legIndex) {
      add(ahead, leg, leg.path);
    } else {
      // The tracker knows which pass of a looping route this is; without it,
      // the nearest point of the leg.
      final snap = along == null ? GeoUtils.snapToPolyline(at, leg.path) : null;
      final from =
          along ?? (snap != null && snap.distance < 80 ? snap.along : 0.0);
      final cut = splitAlong(leg.path, from);
      add(done, leg, cut.done);
      add(ahead, leg, cut.ahead);
      bearing = bearingAlong(leg.path, from);
    }
  }
  return (
    done: Geo.collection(done),
    ahead: Geo.collection(ahead),
    bearing: bearing,
  );
}

/// Trip mode on the GPU vector map: tilted 3D view that follows the bus
/// and turns with the street, like a car navigator. The rider is MapLibre's
/// native navigation puck: it glides between fixes at frame rate and the
/// camera rides with it, so nothing jumps once a second. Panning frees the
/// map; the button brings the follow view back or shows the trip.
class TripVectorMap extends StatefulWidget {
  const TripVectorMap({
    super.key,
    required this.itinerary,
    required this.legIndex,
    required this.position,
    required this.listenable,
    required this.step,
    this.along,
    this.bottomPadding = 0,
  });

  final Itinerary itinerary;

  /// Leg of the current step; `null` once arrived.
  final int? legIndex;

  /// Rider's position (snapped GPS, raw GPS, or the simulated stop).
  final LatLng Function() position;

  /// Metres done of the current leg, when the tracker knows.
  final double? Function()? along;

  /// Fires when [position] changes.
  final Listenable listenable;

  /// Current step; a new one moves the simulated rider without GPS.
  final int step;

  /// Height covered by the bottom sheet.
  final double bottomPadding;

  @override
  State<TripVectorMap> createState() => _TripVectorMapState();
}

class _TripVectorMapState extends State<TripVectorMap> {
  ml.MapLibreMapController? _map;
  bool _ready = false;
  bool _follow = true;
  double _lastBearing = 0;

  @override
  void initState() {
    super.initState();
    widget.listenable.addListener(_update);
  }

  @override
  void didUpdateWidget(covariant TripVectorMap old) {
    super.didUpdateWidget(old);
    if (old.listenable != widget.listenable) {
      old.listenable.removeListener(_update);
      widget.listenable.addListener(_update);
    }
    if (old.step != widget.step ||
        old.legIndex != widget.legIndex ||
        !identical(old.itinerary, widget.itinerary)) {
      _update();
    }
  }

  @override
  void dispose() {
    widget.listenable.removeListener(_update);
    super.dispose();
  }

  Future<void> _onStyle() async {
    final map = _map;
    if (map == null || !mounted) return;
    final brightness = Theme.of(context).brightness;
    final dark = brightness == Brightness.dark;
    await addBuildings(map, dark: dark, belowLayerId: firstLabelLayer);
    final it = widget.itinerary;
    await map.addGeoJsonSource('trip-done', Geo.collection(const []));
    await map.addGeoJsonSource('trip-ahead', Geo.collection(const []));
    await map.addLineLayer(
      'trip-done',
      'trip-done',
      ml.LineLayerProperties(
        lineColor: dark ? '#6B7080' : '#A7ABB3',
        lineWidth: 6,
        lineCap: 'round',
        lineJoin: 'round',
      ),
    );
    // White casing under the colored line, so it reads over any street.
    await map.addLineLayer(
      'trip-ahead',
      'trip-ahead-casing',
      ml.LineLayerProperties(
        lineColor: dark ? '#14161C' : '#FFFFFF',
        lineWidth: 10,
        lineCap: 'round',
        lineJoin: 'round',
      ),
      filter: [
        '!',
        ['get', 'walk'],
      ],
    );
    await map.addLineLayer(
      'trip-ahead',
      'trip-ahead',
      const ml.LineLayerProperties(
        lineColor: ['get', 'color'],
        lineWidth: 6,
        lineCap: 'round',
        lineJoin: 'round',
      ),
      filter: [
        '!',
        ['get', 'walk'],
      ],
    );
    await map.addLineLayer(
      'trip-ahead',
      'trip-ahead-walk',
      const ml.LineLayerProperties(
        lineColor: ['get', 'color'],
        lineWidth: 4,
        lineDasharray: [0.5, 2],
        lineCap: 'round',
      ),
      filter: ['get', 'walk'],
    );
    await map.addGeoJsonSource(
      'trip-stops',
      Geo.collection([
        for (final l in it.legs)
          if (l.type == LegType.ride) ...[
            Geo.point(l.from.position, {'color': _legColor(l, brightness)}),
            Geo.point(l.to.position, {'color': _legColor(l, brightness)}),
          ],
        if (it.legs.isNotEmpty)
          Geo.point(it.legs.last.to.position, {'color': '#B3141B'}),
      ]),
    );
    await map.addCircleLayer(
      'trip-stops',
      'trip-stops',
      const ml.CircleLayerProperties(
        circleRadius: 7,
        circleColor: '#FFFFFF',
        circleStrokeColor: ['get', 'color'],
        circleStrokeWidth: 4,
        circlePitchAlignment: 'map',
      ),
    );
    if (!mounted) return;
    _ready = true;
    await map.updateContentInsets(
      EdgeInsets.only(bottom: widget.bottomPadding),
    );
    await _update();
    if (_follow) await _startFollow(animate: false);
  }

  Future<void> _update() async {
    final map = _map;
    if (map == null || !_ready || !mounted) return;
    final at = widget.position();
    final g = tripGeometry(
      widget.itinerary,
      legIndex: widget.legIndex,
      at: at,
      along: widget.along?.call(),
      brightness: Theme.of(context).brightness,
    );
    if (g.bearing != null) _lastBearing = g.bearing!;
    try {
      await Future.wait([
        map.setGeoJsonSource('trip-done', g.done),
        map.setGeoJsonSource('trip-ahead', g.ahead),
        // The arrow points along the route, not the noisy GPS course, and
        // the follow camera turns with it.
        map.updateManualLocation(
          ml.ManualLocationUpdate(
            target: toMl(at),
            bearing: _lastBearing,
            timestamp: DateTime.now(),
          ),
        ),
      ]);
    } catch (e) {
      debugPrint('TripVectorMap: update failed ($e)');
    }
  }

  /// Tilted, close and turned along the route; then MapLibre's GPS
  /// tracking keeps the puck centered and the street pointing up.
  Future<void> _startFollow({bool animate = true}) async {
    final map = _map;
    if (map == null || !_ready) return;
    final cam = ml.CameraUpdate.newCameraPosition(
      ml.CameraPosition(
        target: toMl(widget.position()),
        zoom: 17,
        tilt: 55,
        bearing: _lastBearing,
      ),
    );
    if (animate) {
      await map.animateCamera(cam, duration: const Duration(milliseconds: 700));
    } else {
      await map.moveCamera(cam);
    }
    if (!mounted || !_follow) return;
    await map.updateMyLocationTrackingMode(
      ml.MyLocationTrackingMode.trackingGps,
    );
  }

  Future<void> _overview() async {
    final map = _map;
    final b = boundsOf(widget.itinerary.fullPath);
    if (map == null || b == null) return;
    // Flat and north-up first, so the bounds fit the screen.
    await map.moveCamera(ml.CameraUpdate.tiltTo(0));
    await map.moveCamera(ml.CameraUpdate.bearingTo(0));
    await map.animateCamera(
      ml.CameraUpdate.newLatLngBounds(
        b,
        left: 48,
        top: 160,
        right: 48,
        bottom: 48,
      ),
      duration: const Duration(milliseconds: 600),
    );
  }

  Future<void> _setFollow(bool on) async {
    setState(() => _follow = on);
    if (on) {
      await _startFollow();
    } else {
      await _map?.updateMyLocationTrackingMode(ml.MyLocationTrackingMode.none);
      await _overview();
    }
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final cs = Theme.of(context).colorScheme;
    final start = widget.position();
    return Stack(
      children: [
        ml.MapLibreMap(
          styleString: VectorStyle.of(dark: dark),
          initialCameraPosition: ml.CameraPosition(
            target: toMl(start),
            zoom: 16,
          ),
          onMapCreated: (c) => _map = c,
          onStyleLoadedCallback: _onStyle,
          // A pan ends GPS tracking; a pinch zoom keeps following.
          onCameraTrackingDismissed: () {
            if (_follow && mounted) setState(() => _follow = false);
          },
          locationSource: const ml.ManualLocationSource(),
          myLocationEnabled: true,
          myLocationRenderMode: ml.MyLocationRenderMode.gps,
          // No fill tint: on Android it floods the whole navigation icon
          // and the arrow disappears into a solid disc.
          myLocationStyle: const ml.MyLocationStyle(
            accuracyCircleEnabled: false,
          ),
          compassEnabled: false,
          // OpenStreetMap credit stays visible above the sheet.
          attributionButtonPosition: ml.AttributionButtonPosition.bottomLeft,
          attributionButtonMargins: Point(12, widget.bottomPadding + 12),
          minMaxZoomPreference: const ml.MinMaxZoomPreference(10, 19),
        ),
        Positioned(
          right: 16,
          bottom: widget.bottomPadding + 16,
          child: FloatingActionButton.small(
            heroTag: null,
            tooltip: _follow ? 'Ver todo el viaje' : 'Seguir el bus en 3D',
            backgroundColor: dark
                ? cs.surfaceContainerHigh
                : cs.surfaceContainerLowest,
            foregroundColor: _follow ? cs.onSurfaceVariant : cs.primary,
            onPressed: () => _setFollow(!_follow),
            child: Icon(_follow ? Icons.route_outlined : Icons.navigation),
          ),
        ),
      ],
    );
  }
}
