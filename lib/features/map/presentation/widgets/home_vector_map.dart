import 'dart:async';
import 'dart:math' show Point;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:maplibre_gl/maplibre_gl.dart' as ml;

import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/app_tokens.dart';
import '../../../../core/widgets/mode_ui.dart';
import '../../../../core/widgets/report_type_ui.dart';
import '../../../../data/providers.dart';
import '../../../reports/application/reports_controller.dart';
import '../../application/compass.dart';
import '../../application/location_controller.dart';
import '../../application/map_layers.dart';
import '../../application/map_state.dart';
import '../../application/puck_gate.dart';
import '../../traffic/traffic_model.dart';
import '../../vector/home_layers.dart';
import '../../vector/map_style.dart';
import '../../vector/own_moves.dart';
import '../../vector/vector_map.dart';
import '../../widgets/map_credits.dart';

/// On Android the app says which way the rider faces. MapLibre's own
/// compass animates the mark twice a second, for good: a phone lying still
/// redrew the map 50 times a second. It also points where the phone does,
/// which on a bus is anywhere. iOS filters its compass in the system and
/// knows no other way to show a heading.
bool get _appTurnsPuck => defaultTargetPlatform == TargetPlatform.android;

/// Drives a [HomeVectorMap] from the home screen: flights, the follow
/// modes and north-up. Reads the camera back for the screen.
class HomeVectorController {
  _HomeVectorMapState? _state;

  /// Last follow mode asked for: a style switch (map type, theme) resets
  /// MapLibre's tracking, so it is put back once the new style is up.
  CameraMode _mode = CameraMode.free;

  final _own = OwnMoves();

  ml.MapLibreMapController? get _map => _state?._map;

  /// The style and its layers are up.
  bool get ready => _state?._ready ?? false;

  LatLng? get center {
    final t = _map?.cameraPosition?.target;
    return t == null ? null : LatLng(t.latitude, t.longitude);
  }

  double? get zoom => _map?.cameraPosition?.zoom;

  /// Eased flight to [p]. [rotation] uses the screen's convention (the
  /// negative of MapLibre's bearing).
  Future<void> flyTo(
    LatLng p, {
    double? zoom,
    double? rotation,
    Duration duration = const Duration(milliseconds: 700),
    bool reduceMotion = false,
  }) async {
    final map = _map;
    if (map == null) return;
    final cam = map.cameraPosition;
    final update = ml.CameraUpdate.newCameraPosition(
      ml.CameraPosition(
        target: toMl(p),
        zoom: zoom ?? cam?.zoom ?? 15,
        bearing: rotation == null ? (cam?.bearing ?? 0) : -rotation,
        tilt: cam?.tilt ?? 0,
      ),
    );
    if (reduceMotion) {
      await map.moveCamera(update);
    } else {
      await map.animateCamera(update, duration: duration);
    }
  }

  /// Hands the camera to MapLibre's location component: it follows the
  /// puck at frame rate (no per-fix camera jumps) until a pan dismisses it.
  /// With [at] the camera first flies there at [zoom].
  Future<void> setMode(
    CameraMode mode, {
    LatLng? at,
    double? zoom,
    bool reduceMotion = false,
  }) async {
    _mode = mode;
    final map = _map;
    if (map == null) return;
    if (mode == CameraMode.free) {
      await map.updateMyLocationTrackingMode(ml.MyLocationTrackingMode.none);
      return;
    }
    await _keepFollowing(map, () async {
      if (at != null) await flyTo(at, zoom: zoom, reduceMotion: reduceMotion);
    });
  }

  Future<void> _keepFollowing(
    ml.MapLibreMapController map,
    Future<void> Function() move,
  ) => _own.run(
    move,
    follow: () async {
      if (_mode != CameraMode.free) await _track(map);
    },
  );

  Future<void> _track(ml.MapLibreMapController map) =>
      map.updateMyLocationTrackingMode(switch (_mode) {
        CameraMode.free => ml.MyLocationTrackingMode.none,
        CameraMode.follow => ml.MyLocationTrackingMode.tracking,
        CameraMode.followHeading =>
          _appTurnsPuck
              ? ml.MyLocationTrackingMode.trackingGps
              : ml.MyLocationTrackingMode.trackingCompass,
      });

  Future<void> northUp({bool reduceMotion = false}) async {
    final map = _map;
    if (map == null) return;
    final update = ml.CameraUpdate.bearingTo(0);
    await _keepFollowing(
      map,
      () => reduceMotion
          ? map.moveCamera(update)
          : map.animateCamera(
              update,
              duration: const Duration(milliseconds: 400),
            ),
    );
  }
}

/// The home map on the GPU vector engine (MapLibre): the
/// same layers as the raster map, drawn as style layers, plus the native
/// location puck, which MapLibre animates between GPS fixes so the rider
/// glides instead of jumping once a second.
class HomeVectorMap extends ConsumerStatefulWidget {
  const HomeVectorMap({
    super.key,
    required this.controller,
    required this.initialCenter,
    required this.pin,
    required this.bottomInset,
    required this.creditsMargin,
    this.initialZoom = 14,
    this.onReady,
    this.onGesture,
    this.onIdle,
    this.onRotation,
    this.onTrackingDismissed,
    this.onLongPress,
    this.onStopTap,
    this.onReportTap,
  });

  final HomeVectorController controller;
  final LatLng initialCenter;
  final double initialZoom;

  /// Dropped pin (long press), if any.
  final ValueListenable<LatLng?> pin;

  /// Height covered by the collapsed sheet: the camera centers above it.
  final double bottomInset;

  /// How far the credits stay from the edges.
  final EdgeInsets creditsMargin;

  final VoidCallback? onReady;

  /// The rider started moving the map with a finger.
  final VoidCallback? onGesture;

  /// The camera settled at this center.
  final ValueChanged<LatLng>? onIdle;

  /// Map rotation in the screen's convention (degrees, -bearing).
  final ValueChanged<double>? onRotation;

  /// A pan ended the follow mode.
  final VoidCallback? onTrackingDismissed;
  final ValueChanged<LatLng>? onLongPress;
  final ValueChanged<Stop>? onStopTap;
  final ValueChanged<UserReport>? onReportTap;

  @override
  ConsumerState<HomeVectorMap> createState() => _HomeVectorMapState();
}

/// Layer ids per toggle of the layers sheet.
enum _Group { lines, stops, reports, traffic, liveTraffic }

class _HomeVectorMapState extends ConsumerState<HomeVectorMap> with RestingMap {
  ml.MapLibreMapController? _map;
  bool _ready = false;
  final _gate = PuckGate();

  /// Last way the rider faced; null until something knows.
  double? _heading;
  String? _style;
  final Map<_Group, List<String>> _ids = {};

  // What the map shows now, to upload only what changed.
  Object? _linesKey, _nearKey, _stopsKey, _reportsKey, _trafficKey, _visKey;
  double? _busMinZoom;
  List<UserReport> _reports = const [];
  bool _syncing = false, _dirty = false;

  static const _empty = <String, Object>{
    'type': 'FeatureCollection',
    'features': <Object>[],
  };

  @override
  void initState() {
    super.initState();
    widget.controller._state = this;
    widget.pin.addListener(_pushPin);
    ref.listenManual(locationControllerProvider, (_, s) => _pushLocation(s));
    if (_appTurnsPuck) {
      ref.listenManual(riderHeadingProvider, (_, h) {
        if (h == null) return;
        final first = _heading == null;
        _heading = h;
        // From a plain dot to an arrow.
        if (first) setState(() {});
        _pushLocation(ref.read(locationControllerProvider));
      }, fireImmediately: true);
    }
  }

  @override
  void didUpdateWidget(covariant HomeVectorMap old) {
    super.didUpdateWidget(old);
    if (old.controller != widget.controller) {
      old.controller._state = null;
      widget.controller._state = this;
    }
    if (old.pin != widget.pin) {
      old.pin.removeListener(_pushPin);
      widget.pin.addListener(_pushPin);
    }
    final map = _map;
    if (old.bottomInset != widget.bottomInset && map != null && _ready) {
      widget.controller._keepFollowing(
        map,
        () => map.updateContentInsets(
          EdgeInsets.only(bottom: widget.bottomInset),
        ),
      );
    }
  }

  @override
  void dispose() {
    widget.pin.removeListener(_pushPin);
    if (widget.controller._state == this) widget.controller._state = null;
    _map?.onFeatureTapped.remove(_onFeatureTap);
    super.dispose();
  }

  void _onMapCreated(ml.MapLibreMapController c) {
    _map = c;
    restWhenCovered(c);
    c.onFeatureTapped.add(_onFeatureTap);
  }

  // ---------------------------------------------------------------- style

  Future<void> _onStyle() async {
    final map = _map;
    if (map == null || !mounted) return;
    _ready = false;
    _linesKey = _nearKey = _stopsKey = null;
    _reportsKey = _trafficKey = _visKey = null;
    _busMinZoom = null;
    _ids.clear();
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final brightness = theme.brightness;
    final dark = brightness == Brightness.dark;
    final casing = cssHex(
      (dark ? AppColorsDark.mapCasing : AppColorsLight.mapCasing).toARGB32(),
    );
    final reportStyles = {
      for (final t in ReportType.values) t: t.style(context),
    };
    final heat = cssHex(AppSemanticColors.of(context).heat.toARGB32());

    try {
      // Marker images, drawn by Flutter so they match the app's icons.
      for (final e in reportStyles.entries) {
        await map.addImage(
          reportIcon(e.key),
          await markerPng(
            icon: e.value.icon,
            color: e.value.color,
            fill: cs.surfaceContainerLowest,
            ring: e.value.color,
            shadow: true,
          ),
          false,
          imageScale,
        );
      }
      await map.addImage(
        'pin',
        await markerPng(
          icon: Icons.location_on,
          color: cs.secondary,
          size: 48,
          iconSize: 44,
          shadow: true,
        ),
        false,
        imageScale,
      );

      // Routes and traffic run under the street names.
      final names = hasOwnLabels(_style ?? '') ? firstLabelLayer : null;

      // Traffic, right above the basemap.
      if (liveTrafficAvailable) {
        await map.addSource(
          'traffic-live',
          ml.RasterSourceProperties(
            tiles: [tomTomFlowTemplate(dark: dark)],
            tileSize: 256,
            maxzoom: 18,
          ),
        );
        await map.addRasterLayer(
          'traffic-live',
          'traffic-live',
          const ml.RasterLayerProperties(rasterOpacity: 0.9),
        );
        _ids[_Group.liveTraffic] = ['traffic-live'];
      }
      // Under everything else: how far off the position may be.
      await map.addGeoJsonSource('accuracy', _empty);
      await map.addFillLayer(
        'accuracy',
        'accuracy',
        const ml.FillLayerProperties(
          fillColor: VectorStyle.rider,
          fillOpacity: 0.12,
        ),
        enableInteraction: false,
      );

      await map.addGeoJsonSource('traffic', _empty);
      final traffic = <String>[];
      // Zoom may only drive a top-level step, so each width variant is a
      // step of its own and free flow gets its own layer.
      List<Object> width(double k) => [
        'step',
        ['zoom'],
        2.5 * k,
        12.5,
        3.5 * k,
        14,
        4.5 * k,
        16,
        6 * k,
      ];
      for (final (rank, minzoom) in [(0, null), (1, 12.5), (2, 14.0)]) {
        final only = [
          '==',
          ['get', 'rank'],
          rank,
        ];
        const jam = [
          '!',
          ['get', 'free'],
        ];
        await map.addLineLayer(
          'traffic',
          'traffic-free-$rank',
          ml.LineLayerProperties(
            lineColor: ['get', 'color'],
            lineOpacity: 0.5,
            lineWidth: width(0.5),
            lineCap: 'round',
            lineJoin: 'round',
          ),
          minzoom: minzoom,
          filter: [
            'all',
            only,
            ['get', 'free'],
          ],
          belowLayerId: names,
          enableInteraction: false,
        );
        await map.addLineLayer(
          'traffic',
          'traffic-casing-$rank',
          ml.LineLayerProperties(
            lineColor: casing,
            lineOpacity: 0.85,
            lineWidth: [
              'step',
              ['zoom'],
              3.7,
              12.5,
              4.7,
              14,
              6.9,
              16,
              8.4,
            ],
            lineCap: 'round',
            lineJoin: 'round',
          ),
          minzoom: minzoom,
          filter: ['all', only, jam],
          belowLayerId: names,
          enableInteraction: false,
        );
        await map.addLineLayer(
          'traffic',
          'traffic-$rank',
          ml.LineLayerProperties(
            lineColor: ['get', 'color'],
            lineWidth: width(1),
            lineCap: 'round',
            lineJoin: 'round',
            lineSortKey: ['get', 'lvl'],
          ),
          minzoom: minzoom,
          filter: ['all', only, jam],
          belowLayerId: names,
          enableInteraction: false,
        );
        traffic.addAll([
          'traffic-free-$rank',
          'traffic-casing-$rank',
          'traffic-$rank',
        ]);
      }
      _ids[_Group.traffic] = traffic;

      // Transit lines: faint street buses, cased rapid transit, one layer
      // per dash pattern (MapLibre cannot vary dashes per feature).
      final groups = <String, double>{};
      for (final m in TransitMode.values) {
        final s = TransitModeStyle.of(m.styleKey, brightness: brightness);
        groups.putIfAbsent(dashGroup(s), () => s.strokeWidth);
      }
      final lineIds = <String>[];
      // The network, and over it the lines near the rider.
      for (final (source, casingWidth) in [('lines', 2), ('near', 4)]) {
        await map.addGeoJsonSource(source, _empty);
        await map.addLineLayer(
          source,
          '$source-casing',
          ml.LineLayerProperties(
            lineColor: casing,
            lineOpacity: ['get', 'a'],
            lineWidth: [
              '+',
              ['get', 'w'],
              casingWidth,
            ],
            lineCap: 'round',
            lineJoin: 'round',
          ),
          filter: [
            '!',
            ['get', 'bus'],
          ],
          belowLayerId: names,
          enableInteraction: false,
        );
        lineIds.add('$source-casing');
        for (final MapEntry(key: g, value: w) in groups.entries) {
          await map.addLineLayer(
            source,
            '$source-$g',
            ml.LineLayerProperties(
              lineColor: ['get', 'color'],
              lineOpacity: ['get', 'a'],
              lineWidth: ['get', 'w'],
              lineCap: 'round',
              lineJoin: 'round',
              lineDasharray: dashArray(g, w),
            ),
            filter: [
              'all',
              [
                '!',
                ['get', 'bus'],
              ],
              [
                '==',
                ['get', 'g'],
                g,
              ],
            ],
            belowLayerId: names,
            enableInteraction: false,
          );
          lineIds.add('$source-$g');
        }
      }
      _ids[_Group.lines] = lineIds;

      // Reports heat under the stops, markers above them.
      await map.addGeoJsonSource('reports-all', _empty);
      await map.addHeatmapLayer(
        'reports-all',
        'reports-heat',
        ml.HeatmapLayerProperties(
          heatmapRadius: [
            'interpolate',
            ['linear'],
            ['zoom'],
            11,
            12,
            16,
            48,
          ],
          heatmapOpacity: 0.55,
          heatmapColor: [
            'interpolate',
            ['linear'],
            ['heatmap-density'],
            0,
            'rgba(0,0,0,0)',
            0.3,
            heat,
            1,
            heat,
          ],
        ),
        maxzoom: 17,
      );

      await map.addGeoJsonSource('stops', _empty);
      final stopCircle = ml.CircleLayerProperties(
        circleColor: ['get', 'color'],
        circleRadius: [
          'interpolate',
          ['linear'],
          ['zoom'],
          14,
          3.5,
          17,
          7,
        ],
        circleStrokeColor: cssHex(cs.surfaceContainerLowest.toARGB32()),
        circleStrokeWidth: 2,
        circlePitchAlignment: 'map',
      );
      await map.addCircleLayer(
        'stops',
        'stops-stations',
        stopCircle,
        minzoom: 14,
        filter: ['get', 'station'],
      );
      await map.addCircleLayer(
        'stops',
        'stops-bus',
        stopCircle,
        minzoom: 15.5,
        filter: [
          '!',
          ['get', 'station'],
        ],
      );
      _ids[_Group.stops] = ['stops-stations', 'stops-bus'];

      await map.addGeoJsonSource('reports', _empty);
      await map.addSymbolLayer(
        'reports',
        'reports-markers',
        const ml.SymbolLayerProperties(
          iconImage: ['get', 'icon'],
          iconAllowOverlap: true,
          iconIgnorePlacement: true,
        ),
        minzoom: 13,
      );
      _ids[_Group.reports] = ['reports-heat', 'reports-markers'];

      await map.addGeoJsonSource('pin', _empty);
      await map.addSymbolLayer(
        'pin',
        'pin',
        const ml.SymbolLayerProperties(
          iconImage: 'pin',
          iconAnchor: 'bottom',
          iconAllowOverlap: true,
          iconIgnorePlacement: true,
        ),
        enableInteraction: false,
      );
      await map.updateContentInsets(
        EdgeInsets.only(bottom: widget.bottomInset),
      );
    } catch (e) {
      // A style switch mid-setup (theme or map type changed): the new
      // style calls back here and starts over.
      debugPrint('HomeVectorMap: style setup interrupted ($e)');
      return;
    }
    if (!mounted) return;
    _ready = true;
    _gate.reset();
    _pushLocation(ref.read(locationControllerProvider));
    _pushPin();
    if (widget.controller._mode != CameraMode.free) {
      await widget.controller._track(map);
      if (!mounted) return;
    }
    _sync();
    widget.onReady?.call();
  }

  /// A pan ends following; a style reload also drops MapLibre's tracking,
  /// but that is not the rider's doing and [_onStyle] restores it.
  void _onTrackingDismissed() {
    if (!_ready || widget.controller._own.underWay) return;
    widget.controller._mode = CameraMode.free;
    widget.onTrackingDismissed?.call();
  }

  // ----------------------------------------------------------------- data

  /// Uploads whatever changed since the last call. Serialized: one upload
  /// at a time, with a final pass for changes that came in meanwhile.
  Future<void> _sync() async {
    if (!_ready || !mounted) return;
    if (_syncing) {
      _dirty = true;
      return;
    }
    _syncing = true;
    try {
      do {
        _dirty = false;
        await _syncOnce();
      } while (_dirty && mounted && _ready);
    } catch (e) {
      debugPrint('HomeVectorMap: sync failed ($e)');
    } finally {
      _syncing = false;
    }
  }

  Future<void> _syncOnce() async {
    final map = _map;
    if (map == null || !mounted) return;
    final brightness = Theme.of(context).brightness;
    final cs = Theme.of(context).colorScheme;
    final layers = ref.read(mapLayersProvider);
    final net = ref.read(transitNetworkProvider).value;
    final liveTraffic = layers.traffic && liveTrafficAvailable;

    // Visibility of each group (the layers sheet toggles).
    final vis = (layers.lines, layers.stops, layers.reports, layers.traffic);
    if (vis != _visKey) {
      _visKey = vis;
      final on = {
        _Group.lines: layers.lines,
        _Group.stops: layers.stops,
        _Group.reports: layers.reports,
        _Group.traffic: layers.traffic && !liveTraffic,
        _Group.liveTraffic: liveTraffic,
      };
      for (final e in _ids.entries) {
        for (final id in e.value) {
          await map.setLayerVisibility(id, on[e.key]!);
        }
      }
    }

    // Street buses wait for street zoom while traffic is on.
    final busMin = layers.traffic ? 16.0 : 14.0;
    if (busMin != _busMinZoom) {
      if (_busMinZoom != null) await map.removeLayer('lines-bus');
      _busMinZoom = busMin;
      await map.addLineLayer(
        'lines',
        'lines-bus',
        const ml.LineLayerProperties(
          lineColor: ['get', 'color'],
          lineOpacity: ['get', 'a'],
          lineWidth: 1.5,
          lineCap: 'round',
          lineJoin: 'round',
        ),
        belowLayerId: 'lines-casing',
        minzoom: busMin,
        filter: ['get', 'bus'],
        enableInteraction: false,
      );
      await map.setLayerVisibility('lines-bus', layers.lines);
      _ids[_Group.lines] = {...?_ids[_Group.lines], 'lines-bus'}.toList();
    }

    if (net != null && layers.lines) {
      // Only with a real fix: the lines at your closest stop lead.
      final located = ref.read(locationControllerProvider).position != null;
      final near = located && !layers.traffic
          ? ref.read(nearbyStopsProvider)
          : null;
      final emphasized = <String>{
        if (near != null && near.isNotEmpty)
          for (final l in near.first.lines.take(4)) l.id,
      };
      final key = (net, brightness, emphasized.isNotEmpty);
      if (key != _linesKey) {
        _linesKey = key;
        await map.setGeoJsonSource(
          'lines',
          homeLines(
            net.lines,
            brightness: brightness,
            faded: emphasized.isNotEmpty,
          ),
        );
      }
      final nearKey = (
        net,
        brightness,
        (emphasized.toList()..sort()).join(','),
      );
      if (nearKey != _nearKey) {
        _nearKey = nearKey;
        await map.setGeoJsonSource(
          'near',
          nearLines(net.lines, emphasized, brightness: brightness),
        );
      }
    }

    if (net != null && layers.stops) {
      final key = (net, brightness);
      if (key != _stopsKey) {
        _stopsKey = key;
        await map.setGeoJsonSource(
          'stops',
          homeStops(net.stops, brightness: brightness, fallback: cs.primary),
        );
      }
    }

    if (layers.reports) {
      final live = ref.read(focusReportsProvider).value ?? const [];
      final pending = ref.read(reportsControllerProvider).pending;
      final all = [...pending.values, ...live];
      final key = Object.hashAll([for (final r in all) r.id]);
      if (key != _reportsKey) {
        _reportsKey = key;
        _reports = all;
        await map.setGeoJsonSource('reports-all', homeReports(all));
        await map.setGeoJsonSource(
          'reports',
          homeReports(all.take(40).toList()),
        );
      }
    }

    if (layers.traffic && !liveTraffic) {
      final snap = ref.read(trafficSnapshotProvider);
      final key = (snap, brightness);
      if (snap != null && key != _trafficKey) {
        _trafficKey = key;
        await map.setGeoJsonSource('traffic', trafficLines(snap, brightness));
      }
    }
  }

  void _pushPin() {
    final map = _map;
    if (map == null || !_ready) return;
    final p = widget.pin.value;
    map
        .setGeoJsonSource('pin', Geo.collection([if (p != null) Geo.point(p)]))
        .catchError((Object _) {});
  }

  /// Feeds the filtered fix to MapLibre's puck. The native component
  /// interpolates between fixes and moves the follow camera with it.
  void _pushLocation(LocationState s) {
    final map = _map;
    final p = s.position;
    if (map == null || !_ready || p == null) return;
    final heading = _appTurnsPuck ? _heading : s.heading;
    if (!_gate.admits(
      p,
      accuracy: s.accuracy,
      heading: heading,
      now: DateTime.now(),
    )) {
      return;
    }
    if (_appTurnsPuck) {
      map
          .setGeoJsonSource('accuracy', accuracyArea(p, s.accuracy))
          .catchError((Object e) => debugPrint('HomeVectorMap: area ($e)'));
    }
    map
        .updateManualLocation(
          ml.ManualLocationUpdate(
            target: toMl(p),
            horizontalAccuracy: s.accuracy,
            bearing: heading,
            timestamp: s.fixAt,
          ),
        )
        .catchError((Object e) => debugPrint('HomeVectorMap: puck ($e)'));
  }

  void _onFeatureTap(
    Point<double> _,
    ml.LatLng _,
    String id,
    String layerId,
    ml.Annotation? _,
  ) {
    if (layerId.startsWith('stops')) {
      final stop = ref.read(transitNetworkProvider).value?.stopById[id];
      if (stop != null) widget.onStopTap?.call(stop);
    } else if (layerId == 'reports-markers') {
      for (final r in _reports) {
        if (r.id == id) {
          widget.onReportTap?.call(r);
          return;
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final layers = ref.watch(mapLayersProvider);
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final style = homeStyle(
      layers.base,
      dark: dark,
      letters: VectorStyle.lettersOf(context),
    );
    if (style != _style) {
      // MapLibre reloads the style and calls [_onStyle] again.
      _style = style;
      _ready = false;
    }
    // Everything the layers draw: a change schedules an upload.
    ref
      ..watch(transitNetworkProvider)
      ..watch(locationControllerProvider.select((s) => s.position != null))
      ..watch(nearbyStopsProvider)
      ..watch(focusReportsProvider)
      ..watch(reportsControllerProvider.select((s) => s.pending));
    if (layers.traffic && !liveTrafficAvailable) {
      ref.watch(trafficSnapshotProvider);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => _sync());

    return ColoredBox(
      color: theme.colorScheme.surfaceContainer,
      child: CreditedMap(
        credits: homeCredits(
          layers.base,
          liveTraffic: layers.traffic && liveTrafficAvailable,
        ),
        margin: widget.creditsMargin,
        map: ml.MapLibreMap(
          androidView: androidMapView,
          styleString: style,
          initialCameraPosition: ml.CameraPosition(
            target: toMl(widget.initialCenter),
            zoom: widget.initialZoom,
          ),
          onMapCreated: _onMapCreated,
          onStyleLoadedCallback: _onStyle,
          trackCameraPosition: true,
          onCameraMoveStarted: (reason) {
            if (reason == ml.CameraMoveReason.gesture) widget.onGesture?.call();
          },
          onCameraMove: (cam) => widget.onRotation?.call(-cam.bearing),
          onCameraIdle: () {
            final c = widget.controller.center;
            if (c != null) widget.onIdle?.call(c);
          },
          onCameraTrackingDismissed: _onTrackingDismissed,
          onMapLongClick: (_, p) =>
              widget.onLongPress?.call(LatLng(p.latitude, p.longitude)),
          locationSource: const ml.ManualLocationSource(),
          myLocationEnabled: true,
          myLocationRenderMode: !_appTurnsPuck
              ? ml.MyLocationRenderMode.compass
              : _heading == null
              ? ml.MyLocationRenderMode.normal
              : ml.MyLocationRenderMode.gps,
          // A pulse redraws the whole map all the time, even standing still.
          myLocationStyle: _appTurnsPuck
              // Its colours are in android/app/src/main/res/drawable
              // (maplibre_user_*): a tint here would flood the arrow.
              ? const ml.MyLocationStyle(
                  accuracyCircleEnabled: false,
                  pulseEnabled: false,
                )
              : const ml.MyLocationStyle(
                  fillColor: Color(0xFF1A3E96),
                  bearingColor: Color(0xFF1A3E96),
                  accuracyColor: Color(0xFF1A3E96),
                  pulseEnabled: false,
                ),
          compassEnabled: false,
          attributionButtonMargins: noCreditsButton,
          cameraTargetBounds: cityBounds,
          minMaxZoomPreference: const ml.MinMaxZoomPreference(10, 19),
        ),
      ),
    );
  }
}
