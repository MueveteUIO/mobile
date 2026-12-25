import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';
import 'package:maplibre_gl/maplibre_gl.dart' as ml;

import '../../../core/geo/geo.dart';
import '../../../core/theme/app_tokens.dart';
import '../../routing/domain/contours.dart';
import '../widgets/map_credits.dart';
import 'map_style.dart';
import 'vector_map.dart';

/// The first [shown] of [bands], the widest first: each one is drawn over the
/// ones around it, so the nearer the deeper.
List<Map<String, Object>> reachFeatures(List<List<Area>> bands, {int? shown}) =>
    [
      for (var i = (shown ?? bands.length) - 1; i >= 0; i--)
        if (bands[i].isNotEmpty) Geo.areas(bands[i], {'step': i}),
    ];

/// Where each of [bands] is named: on its edge, as far as it can be from
/// [from] and from the names of the others. Null when it has no area.
List<LatLng?> reachNames(LatLng from, List<List<Area>> bands) {
  final at = List<LatLng?>.filled(bands.length, null);
  for (var i = bands.length - 1; i >= 0; i--) {
    if (bands[i].isEmpty) continue;
    final edge = bands[i]
        .reduce((a, b) => a.edge.length >= b.edge.length ? a : b)
        .edge;
    final taken = [from, ...at.nonNulls];
    double room(LatLng p) =>
        taken.map((t) => GeoUtils.haversine(p, t)).reduce(math.min);
    var best = edge.first, most = room(best);
    for (final p in edge.skip(1)) {
      final r = room(p);
      if (r > most) (best, most) = (p, r);
    }
    at[i] = best;
  }
  return at;
}

/// What is reached from a place, step by step, on the vector map.
class ReachVectorMap extends StatefulWidget {
  const ReachVectorMap({
    super.key,
    required this.from,
    required this.bands,
    required this.labels,
    required this.onTap,
    this.picked,
    this.padding = const EdgeInsets.all(32),
  });

  final LatLng from;

  /// From the nearest to the farthest; empty until they are known.
  final List<List<Area>> bands;

  /// Name of each of [bands].
  final List<String> labels;

  final ValueChanged<LatLng> onTap;

  /// Point the rider asked about.
  final LatLng? picked;

  /// Space covered by other widgets (sheet, status bar).
  final EdgeInsets padding;

  @override
  State<ReachVectorMap> createState() => _ReachVectorMapState();
}

class _ReachVectorMapState extends State<ReachVectorMap>
    with SingleTickerProviderStateMixin, RestingMap {
  ml.MapLibreMapController? _map;
  bool _ready = false, _pushing = false;

  /// Place already framed and grown from.
  LatLng? _grown;

  /// What the map has: uploading it again would only cost battery.
  (List<List<Area>>, int)? _sent;

  late final AnimationController _grow = AnimationController(
    vsync: this,
    duration: AppDurations.routeDraw,
  )..addListener(_push);

  @override
  void didUpdateWidget(covariant ReachVectorMap old) {
    super.didUpdateWidget(old);
    if (old.from != widget.from || old.picked != widget.picked) _points();
    if (old.bands != widget.bands) _show();
  }

  @override
  void dispose() {
    _grow.dispose();
    super.dispose();
  }

  Future<void> _onStyle() async {
    final map = _map;
    if (map == null || !mounted) return;
    final cs = Theme.of(context).colorScheme;
    final name = Theme.of(context).textTheme.labelMedium!;
    final ink = cssHex(cs.primary.toARGB32());
    _ready = false;
    _sent = null;
    await map.addGeoJsonSource('reach', Geo.collection(const []));
    await map.addFillLayer(
      'reach',
      'reach-areas',
      ml.FillLayerProperties(fillColor: ink, fillOpacity: 0.14),
      belowLayerId: firstLabelLayer,
      // Taps are for the map: what matters is where, not on what.
      enableInteraction: false,
    );
    await map.addLineLayer(
      'reach',
      'reach-edges',
      ml.LineLayerProperties(
        lineColor: ink,
        lineWidth: const [
          'interpolate',
          ['linear'],
          ['zoom'],
          10,
          0.8,
          14,
          2,
        ],
        lineOpacity: const [
          'interpolate',
          ['linear'],
          ['zoom'],
          10,
          0.6,
          14,
          1,
        ],
        lineJoin: 'round',
      ),
      belowLayerId: firstLabelLayer,
      enableInteraction: false,
    );
    for (final (i, label) in widget.labels.indexed) {
      await map.addImage(
        'reach-$i',
        await tagPng(label, style: name, fill: cs.surfaceContainerLowest),
        false,
        imageScale,
      );
    }
    await map.addGeoJsonSource('reach-names', Geo.collection(const []));
    await map.addSymbolLayer(
      'reach-names',
      'reach-names',
      const ml.SymbolLayerProperties(
        iconImage: ['get', 'icon'],
        iconAllowOverlap: true,
      ),
      enableInteraction: false,
    );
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
    await map.addGeoJsonSource('reach-points', Geo.collection(const []));
    await map.addCircleLayer(
      'reach-points',
      'reach-from',
      ml.CircleLayerProperties(
        circleRadius: 6,
        circleColor: cssHex(cs.surfaceContainerLowest.toARGB32()),
        circleStrokeColor: ink,
        circleStrokeWidth: 4,
      ),
      filter: const [
        '!',
        ['get', 'picked'],
      ],
      enableInteraction: false,
    );
    await map.addSymbolLayer(
      'reach-points',
      'reach-picked',
      const ml.SymbolLayerProperties(
        iconImage: 'pin',
        iconAnchor: 'bottom',
        iconAllowOverlap: true,
      ),
      filter: const ['get', 'picked'],
      enableInteraction: false,
    );
    if (!mounted) return;
    _ready = true;
    await _points();
    await _show();
  }

  Future<void> _points() async {
    final map = _map;
    if (map == null || !_ready) return;
    await map.setGeoJsonSource(
      'reach-points',
      Geo.collection([
        Geo.point(widget.from, {'picked': false}),
        if (widget.picked case final p?) Geo.point(p, {'picked': true}),
      ]),
    );
  }

  /// A new place grows from it, step by step; a new time just changes.
  Future<void> _show() async {
    if (!_ready || widget.bands.isEmpty) return;
    if (_grown == widget.from) return _push();
    final first = _grown == null;
    _grown = widget.from;
    await _frame(animate: !first);
    if (!mounted) return;
    AppMotion.reduced(context) ? _grow.value = 1 : _grow.forward(from: 0);
    await _push();
  }

  /// Uploads the steps shown so far; changes that arrive while one is being
  /// uploaded are skipped, except the last.
  Future<void> _push() async {
    final map = _map;
    if (map == null || !_ready || _pushing) return;
    _pushing = true;
    try {
      while (mounted) {
        final bands = widget.bands;
        final next = (
          bands,
          (AppCurves.routeDraw.transform(_grow.value) * bands.length).ceil(),
        );
        if (next == _sent) break;
        _sent = next;
        await map.setGeoJsonSource(
          'reach',
          Geo.collection(reachFeatures(bands, shown: next.$2)),
        );
        final names = reachNames(widget.from, bands);
        await map.setGeoJsonSource(
          'reach-names',
          Geo.collection([
            for (final (i, at) in names.take(next.$2).indexed)
              if (at != null) Geo.point(at, {'icon': 'reach-$i'}),
          ]),
        );
      }
    } catch (e) {
      debugPrint('ReachVectorMap: update failed ($e)');
    } finally {
      _pushing = false;
    }
  }

  Future<void> _frame({required bool animate}) async {
    final map = _map;
    final b = boundsOf([
      widget.from,
      for (final a in widget.bands.last) ...a.edge,
    ]);
    if (map == null || b == null) return;
    final p = widget.padding;
    final update = ml.CameraUpdate.newLatLngBounds(
      b,
      left: p.left,
      top: p.top,
      right: p.right,
      bottom: p.bottom,
    );
    if (animate && mounted && !AppMotion.reduced(context)) {
      await map.animateCamera(
        update,
        duration: const Duration(milliseconds: 500),
      );
    } else {
      await map.moveCamera(update);
    }
  }

  @override
  Widget build(BuildContext context) {
    return CreditedMap(
      credits: MapSource.streets,
      margin: EdgeInsets.fromLTRB(
        AppSpacing.md,
        widget.padding.top + AppSpacing.sm,
        AppSpacing.md,
        AppSpacing.md,
      ),
      map: ml.MapLibreMap(
        androidView: androidMapView,
        annotationOrder: noAnnotations,
        styleString: VectorStyle.of(context),
        initialCameraPosition: ml.CameraPosition(
          target: toMl(widget.from),
          zoom: 12,
        ),
        onMapCreated: (c) {
          _map = c;
          restWhenCovered(c);
        },
        onStyleLoadedCallback: _onStyle,
        onMapClick: (_, p) => widget.onTap(LatLng(p.latitude, p.longitude)),
        compassEnabled: false,
        tiltGesturesEnabled: false,
        attributionButtonMargins: noCreditsButton,
        cameraTargetBounds: cityBounds,
        minMaxZoomPreference: const ml.MinMaxZoomPreference(9, 18),
      ),
    );
  }
}
