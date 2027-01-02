import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';
import 'package:maplibre_gl/maplibre_gl.dart' as ml;

import '../../../core/geo/geo.dart';
import '../../../core/theme/app_tokens.dart';
import '../widgets/map_credits.dart';
import 'label_spots.dart';
import 'map_style.dart';
import 'map_touch.dart';
import 'route_labels.dart';
import 'route_line.dart';
import 'route_marks.dart';
import 'transit_layers.dart';
import 'vector_map.dart';

export 'route_marks.dart' show RoutePart, RouteStop, RouteWay;

/// The parts of a route as they look when [drawn] (0-1) of its length has
/// been traced, start to end. [highlighted] keeps one part at full strength.
/// Pure, so it is tested without the map engine.
@visibleForTesting
Map<String, Object> routeFeatures(
  List<RoutePart> parts, {
  double drawn = 1,
  int? highlighted,
}) {
  final lengths = [for (final p in parts) GeoUtils.polylineLength(p.path)];
  var left = lengths.fold(0.0, (a, b) => a + b) * drawn;
  final out = <Map<String, Object>>[];
  for (var i = 0; i < parts.length; i++) {
    if (drawn < 1 && left <= 0) break;
    final p = parts[i];
    final path = drawn >= 1 || left >= lengths[i]
        ? p.path
        : splitAlong(p.path, left).done;
    left -= lengths[i];
    final f = Geo.line(path, {
      'color': cssHex(p.color.toARGB32()),
      'walk': p.walk,
      'a': highlighted == null || highlighted == i ? 1.0 : 0.35,
    });
    if (f != null) out.add(f);
  }
  return Geo.collection(out);
}

/// A route over our basemap, framed and traced from start to end: used by the
/// itinerary detail and the line page, so every map of the app is the same.
class RouteVectorMap extends StatefulWidget {
  const RouteVectorMap({
    super.key,
    required this.parts,
    this.stops = const [],
    this.onStopTap,
    this.onTap,
    this.rider,
    this.destination,
    this.ways = const [],
    this.onWayTap,
    this.highlighted,
    this.padding = const EdgeInsets.all(32),
    this.covered = EdgeInsets.zero,
    this.interactive = true,
    this.creditsMargin = const EdgeInsets.all(AppSpacing.md),
  });

  final List<RoutePart> parts;

  /// Drawn as clear dots ringed with their color, with their names.
  final List<RouteStop> stops;

  /// Called with the place in [stops] of the one touched.
  final ValueChanged<int>? onStopTap;

  /// Called when the map itself is touched.
  final VoidCallback? onTap;

  /// Where the person is, when that helps to place the route.
  final LatLng? rider;

  /// Pin at the end of the trip.
  final LatLng? destination;

  /// The rest of the ways to go. They step aside while a part is brought
  /// forward.
  final List<RouteWay> ways;

  /// Called with the place in [ways] of the one touched. Without it they are
  /// not drawn.
  final ValueChanged<int>? onWayTap;

  /// Part to bring forward; the others fade and the camera frames it.
  final ValueListenable<int?>? highlighted;

  /// The air around the route once it is seen whole.
  final EdgeInsets padding;

  /// What is under other widgets (sheet, status bar), where nothing can be
  /// read.
  final EdgeInsets covered;
  final bool interactive;

  /// Keeps the map credits clear of the buttons laid over the map.
  final EdgeInsets creditsMargin;

  @override
  State<RouteVectorMap> createState() => _RouteVectorMapState();
}

class _RouteVectorMapState extends State<RouteVectorMap>
    with SingleTickerProviderStateMixin, RestingMap {
  ml.MapLibreMapController? _map;
  bool _ready = false, _pushing = false, _stale = false;
  final _signs = <String>{};
  final _tags = <String>{};
  Set<String> _touchable = const {};
  Size _room = Size.zero;

  /// Where everything that is written goes, and the ways it speaks of.
  ({RouteLabels labels, List<RouteWay> ways})? _laid;
  late final AnimationController _draw = AnimationController(
    vsync: this,
    duration: AppDurations.routeDraw,
  )..addListener(_push);

  List<LatLng> get _all => [for (final p in widget.parts) ...p.path];

  /// The other ways, unless one part has been brought forward.
  List<RouteWay> get _ways =>
      widget.onWayTap == null || widget.highlighted?.value != null
      ? const []
      : widget.ways;

  /// What the camera frames: the part brought forward, or all of them and
  /// what is written of the other ways.
  List<LatLng> get _framed {
    final i = widget.highlighted?.value;
    return i == null || i >= widget.parts.length
        ? [..._all, for (final w in _ways) w.at]
        : widget.parts[i].path;
  }

  @override
  void initState() {
    super.initState();
    widget.highlighted?.addListener(_focus);
  }

  @override
  void didUpdateWidget(covariant RouteVectorMap old) {
    super.didUpdateWidget(old);
    if (old.highlighted != widget.highlighted) {
      old.highlighted?.removeListener(_focus);
      widget.highlighted?.addListener(_focus);
    }
    if (!_sameRoute(old, widget)) {
      _redraw();
    } else if (!_sameWays(old, widget)) {
      _showWays();
    }
    if (old.rider != widget.rider && _ready) _place();
  }

  static bool _sameRoute(RouteVectorMap a, RouteVectorMap b) =>
      a.destination == b.destination &&
      listEquals(a.stops, b.stops) &&
      a.parts.length == b.parts.length &&
      a.parts.indexed.every((p) {
        final other = b.parts[p.$1];
        return p.$2.color == other.color &&
            p.$2.walk == other.walk &&
            p.$2.line?.id == other.line?.id &&
            listEquals(p.$2.path, other.path);
      });

  static bool _sameWays(RouteVectorMap a, RouteVectorMap b) =>
      a.ways.length == b.ways.length &&
      a.ways.indexed.every((w) => w.$2.sameAs(b.ways[w.$1]));

  @override
  void dispose() {
    widget.highlighted?.removeListener(_focus);
    _map?.onFeatureTapped.remove(_onTap);
    _draw.dispose();
    super.dispose();
  }

  void _onTap(Object _, Object _, String id, String layer, Object? _) {
    final i = int.tryParse(id);
    if (i == null) return;
    if (_wayLayers.contains(layer)) {
      if (i < _ways.length) widget.onWayTap?.call(i);
    } else if (_touchable.contains(layer) && i < widget.stops.length) {
      widget.onStopTap?.call(i);
    }
  }

  static const _wayLayers = {'route-ways-touch', 'route-ways-tags'};

  /// The other ways run under the route, thinner: where they share an avenue
  /// only the route is seen.
  Future<void> _addWays(ml.MapLibreMapController map, Color casing) async {
    const solid = [
      '!',
      ['get', 'walk'],
    ];
    await map.addGeoJsonSource('route-ways', Geo.collection(const []));
    for (final (name, color, width) in [
      ('route-ways-casing', casing, 6.0),
      ('route-ways', AppModeColors.notChosen, 3.5),
    ]) {
      await map.addLineLayer(
        'route-ways',
        name,
        ml.LineLayerProperties(
          lineColor: cssHex(color.toARGB32()),
          lineWidth: width,
          lineCap: 'round',
          lineJoin: 'round',
        ),
        filter: solid,
        belowLayerId: firstLabelLayer,
        enableInteraction: false,
      );
    }
    await addWalkDots(
      map,
      'route-ways',
      'route-ways-walk',
      color: AppModeColors.notChosen,
      casing: casing,
      belowLayerId: firstLabelLayer,
    );
    // A finger is wider than the line. What is not drawn at all cannot be
    // touched.
    await map.addLineLayer(
      'route-ways',
      'route-ways-touch',
      ml.LineLayerProperties(
        lineColor: cssHex(casing.toARGB32()),
        lineOpacity: 0.01,
        lineWidth: 28,
      ),
      belowLayerId: firstLabelLayer,
    );
  }

  TextStyle get _tagStyle {
    final theme = Theme.of(context);
    return theme.textTheme.labelLarge!.copyWith(
      color: theme.colorScheme.onSurface,
    );
  }

  /// The images of what is written of the other ways, those still missing.
  Future<void> _addTags(ml.MapLibreMapController map) async {
    if (!mounted) return;
    final fill = Theme.of(context).colorScheme.surfaceContainerLowest;
    final style = _tagStyle;
    await addImages(map, {
      for (final w in widget.ways)
        if (_tags.add(w.label))
          'way ${w.label}': tagPng(
            w.label,
            style: style,
            fill: fill,
            border: AppModeColors.notChosen,
          ),
    });
  }

  /// The same route with other ways around it: a bus stopped running, or
  /// they were not known yet.
  Future<void> _showWays() async {
    final map = _map;
    if (map == null || !_ready) return;
    await _addTags(map);
    await _nameStops(map);
    await _push();
    await _frame(_framed, animate: true);
  }

  /// Uploads the stops, each with its name on the side with room for it.
  Future<void> _nameStops(ml.MapLibreMapController map) async {
    if (!mounted) return;
    final points = _framed, ways = _ways;
    if (_room.isEmpty || points.isEmpty) return;
    final screen = Offset.zero & _room;
    final labels = layOutRoute(
      frame: MapFrame(widget.padding.deflateRect(screen), points),
      view: widget.covered.deflateRect(screen).deflate(6),
      parts: widget.parts,
      stops: widget.stops,
      ways: ways,
      destination: widget.destination,
      letters: VectorStyle.lettersOf(context),
      tags: _tagStyle,
    );
    _laid = (labels: labels, ways: ways);
    await map.setGeoJsonSource(
      'route-stops',
      routeStopFeatures(widget.stops, labels: labels),
    );
  }

  Future<void> _onStyle() async {
    final map = _map;
    if (map == null || !mounted) return;
    _ready = false;
    _signs.clear();
    _tags.clear();
    final dark = Theme.of(context).brightness == Brightness.dark;
    final cs = Theme.of(context).colorScheme;
    final ink = MapInk.of(context);
    final casing = dark ? AppColorsDark.mapCasing : AppColorsLight.mapCasing;
    if (widget.onWayTap != null) await _addWays(map, casing);
    await map.addGeoJsonSource('route', Geo.collection(const []));
    // The route runs under the street names, like ink on the paper map.
    await addRouteLine(
      map,
      'route',
      'route-line',
      casing: casing,
      brightness: dark ? Brightness.dark : Brightness.light,
      opacity: const ['get', 'a'],
      belowLayerId: firstLabelLayer,
    );
    if (widget.parts.where((p) => p.walk).firstOrNull case final walk?) {
      await addWalkDots(
        map,
        'route',
        'route-walk',
        color: walk.color,
        casing: casing,
        opacity: const ['get', 'a'],
        belowLayerId: firstLabelLayer,
      );
    }
    _touchable = await addRouteMarks(
      map,
      'route',
      ink: ink,
      casing: casing,
      pin: cs.secondary,
      along: const ['route'],
      placed: true,
      tappable: widget.onStopTap != null,
    );
    if (widget.onWayTap != null) {
      await map.addGeoJsonSource('route-ways-tags', Geo.collection(const []));
      await map.addSymbolLayer(
        'route-ways-tags',
        'route-ways-tags',
        imageBeside(padding: 4),
        filter: hasPlace,
        belowLayerId: routeMarks('route'),
      );
    }
    await addRider(map, at: widget.rider);
    if (!mounted) return;
    _ready = true;
    await _frame(_framed);
    await _trace();
  }

  Future<void> _place() async {
    try {
      await moveRider(_map!, widget.rider);
    } catch (e) {
      debugPrint('RouteVectorMap: rider failed ($e)');
    }
  }

  /// Another route on the same map: the way back of a line, or another line.
  Future<void> _redraw() async {
    // If the style is still loading, it draws whatever route there is then.
    if (!_ready) return;
    await Future.wait([_frame(_framed, animate: true), _trace()]);
  }

  /// Draws the stops and the pin, and traces the route from its start.
  Future<void> _trace() async {
    final map = _map;
    if (map == null || !mounted) return;
    AppMotion.reduced(context) ? _draw.value = 1 : _draw.forward(from: 0);
    final brightness = Theme.of(context).brightness;
    try {
      await _nameStops(map);
      // They come back once the stroke of the new route is whole.
      await map.setGeoJsonSource('route-signs', Geo.collection(const []));
      if (widget.onWayTap != null) {
        await _uploadWays(map, null);
        await _addTags(map);
      }
      await map.setGeoJsonSource(
        'route-end',
        Geo.collection([if (widget.destination case final p?) Geo.point(p)]),
      );
      final lines = [for (final p in widget.parts) ?p.line];
      await addSignImages(map, lines, brightness, _signs);
      await addSignImages(map, lines, brightness, _signs, short: true);
    } catch (e) {
      debugPrint('RouteVectorMap: stops failed ($e)');
    }
    await _push();
  }

  /// Uploads the route as traced so far; frames that arrive while one is
  /// being uploaded are skipped, except the last.
  Future<void> _push() async {
    final map = _map;
    _stale = true;
    if (map == null || !_ready || _pushing) return;
    _pushing = true;
    try {
      while (mounted && _stale) {
        _stale = false;
        final highlighted = widget.highlighted?.value;
        final whole = _draw.value == 1;
        await map.setGeoJsonSource(
          'route',
          routeFeatures(
            widget.parts,
            drawn: AppCurves.routeDraw.transform(_draw.value),
            highlighted: highlighted,
          ),
        );
        if (!whole) continue;
        final laid = _laid;
        await map.setGeoJsonSource(
          'route-signs',
          routeSignFeatures([
            for (final (i, p) in widget.parts.indexed)
              if (p.line case final line?)
                RouteRide(
                  line,
                  p.path,
                  dimmed: highlighted != null && highlighted != i,
                  part: i,
                ),
          ], labels: laid?.labels),
        );
        if (widget.onWayTap != null) await _uploadWays(map, laid);
      }
    } catch (e) {
      debugPrint('RouteVectorMap: update failed ($e)');
    } finally {
      _pushing = false;
    }
  }

  Future<void> _uploadWays(
    ml.MapLibreMapController map,
    ({RouteLabels labels, List<RouteWay> ways})? laid,
  ) async {
    final ways = laid?.ways ?? const <RouteWay>[];
    await map.setGeoJsonSource(
      'route-ways',
      Geo.collection([
        for (final (i, w) in ways.indexed)
          for (final leg in w.legs)
            ?Geo.line(leg.path, {'walk': leg.walk}, '$i'),
      ]),
    );
    await map.setGeoJsonSource(
      'route-ways-tags',
      laid == null ? Geo.collection(const []) : routeWayTags(ways, laid.labels),
    );
  }

  Future<void> _focus() async {
    _draw.value = 1;
    if (_map case final map? when _ready) await _nameStops(map);
    await _push();
    await _frame(_framed, animate: true);
  }

  Future<void> _frame(List<LatLng> points, {bool animate = false}) async {
    final map = _map;
    final b = boundsOf(points);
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
    final pts = _all;
    final on = widget.interactive;
    return CreditedMap(
      credits: MapSource.streets,
      margin: widget.creditsMargin,
      map: LayoutBuilder(
        builder: (context, room) {
          _room = room.biggest;
          return MapTouch(
            child: ml.MapLibreMap(
              androidView: androidMapView,
              annotationOrder: noAnnotations,
              styleString: VectorStyle.of(context, streetsFirst: true),
              initialCameraPosition: ml.CameraPosition(
                target: toMl(
                  pts.isEmpty ? const LatLng(-0.2, -78.49) : pts.first,
                ),
                zoom: 12,
              ),
              onMapCreated: (c) {
                _map = c;
                restWhenCovered(c);
                if (widget.onStopTap != null || widget.onWayTap != null) {
                  c.onFeatureTapped.add(_onTap);
                }
                _frame(_framed);
              },
              onStyleLoadedCallback: _onStyle,
              onMapClick: widget.onTap == null
                  ? null
                  : (_, _) => widget.onTap!(),
              compassEnabled: false,
              scrollGesturesEnabled: on,
              zoomGesturesEnabled: on,
              rotateGesturesEnabled: on,
              doubleClickZoomEnabled: on,
              tiltGesturesEnabled: false,
              attributionButtonMargins: noCreditsButton,
              cameraTargetBounds: cityBounds,
              minMaxZoomPreference: const ml.MinMaxZoomPreference(9, 18),
            ),
          );
        },
      ),
    );
  }
}
