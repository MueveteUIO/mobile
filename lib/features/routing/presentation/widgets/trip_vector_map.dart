import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';
import 'package:maplibre_gl/maplibre_gl.dart' as ml;

import '../../../../core/geo/geo.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/app_tokens.dart';
import '../../../../core/widgets/mode_ui.dart';
import '../../../map/application/puck_gate.dart';
import '../../../map/vector/map_style.dart';
import '../../../map/vector/map_touch.dart';
import '../../../map/vector/label_spots.dart';
import '../../../map/vector/own_moves.dart';
import '../../../map/vector/route_labels.dart';
import '../../../map/vector/route_line.dart';
import '../../../map/vector/route_marks.dart';
import '../../../map/vector/transit_layers.dart';
import '../../../map/vector/vector_map.dart';
import '../../../map/widgets/map_credits.dart';
import '../../domain/routing.dart';
import 'itinerary_stops.dart';

/// The color of the mode, the same as its badge: the dataset's own colors
/// clash with each other and with the alerts.
Color _legColor(Leg leg, Brightness b) => TransitModeStyle.of(
  leg.type == LegType.walk ? 'walk' : leg.line!.mode.styleKey,
  brightness: b,
).color;

/// What trip mode draws, split by the rider's position: legs already done
/// and the traveled part of the current leg in grey, the rest in each
/// line's color (walks dotted), plus the stops where the rider boards and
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
      'color': cssHex(_legColor(leg, brightness).toARGB32()),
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
/// map for a moment: it comes back to the rider on its own, or with the
/// button, which otherwise shows the whole trip.
class TripVectorMap extends StatefulWidget {
  const TripVectorMap({
    super.key,
    required this.itinerary,
    required this.legIndex,
    required this.position,
    required this.listenable,
    required this.step,
    required this.covered,
    this.along,
    this.course,
    this.whole = false,
  });

  final Itinerary itinerary;

  /// Leg of the current step; `null` once arrived.
  final int? legIndex;

  /// Rider's position (snapped GPS, raw GPS, or the simulated stop).
  final LatLng Function() position;

  /// Metres done of the current leg, when the tracker knows.
  final double? Function()? along;

  /// Where the rider is heading (degrees from north), when moving.
  final double? Function()? course;

  /// Nothing to follow yet: the trip is shown whole.
  final bool whole;

  /// Fires when [position] changes.
  final Listenable listenable;

  /// Current step; a new one moves the simulated rider without GPS.
  final int step;

  /// What other widgets cover of the map: the rider goes in the middle of
  /// the rest.
  final ValueListenable<EdgeInsets> covered;

  @override
  State<TripVectorMap> createState() => _TripVectorMapState();
}

enum _View {
  /// On the rider.
  follow,

  /// Where the rider dragged it, for a moment.
  free,

  /// The whole trip, until the button says otherwise. The rider may look at
  /// it closer.
  overview,
}

class _TripVectorMapState extends State<TripVectorMap> with RestingMap {
  ml.MapLibreMapController? _map;
  bool _ready = false;
  Size _room = Size.zero;
  final _signs = <String>{};
  late _View _view = widget.whole ? _View.overview : _View.follow;
  final _own = OwnMoves();
  double _lastBearing = 0;
  final _gate = PuckGate();

  /// Brings the map back to the rider after a look around.
  Timer? _return;
  static const _lookAround = Duration(seconds: 15);

  Timer? _settle;

  /// The whole trip is no longer as it was framed: a finger moved it.
  bool _moved = false;

  /// What the lines on the map were last cut at.
  ({Itinerary trip, int? leg, LatLng at})? _drawn;

  @override
  void initState() {
    super.initState();
    widget.listenable.addListener(_update);
    widget.covered.addListener(_onCovered);
  }

  @override
  void didUpdateWidget(covariant TripVectorMap old) {
    super.didUpdateWidget(old);
    if (old.listenable != widget.listenable) {
      old.listenable.removeListener(_update);
      widget.listenable.addListener(_update);
    }
    if (old.covered != widget.covered) {
      old.covered.removeListener(_onCovered);
      widget.covered.addListener(_onCovered);
    }
    if (old.step != widget.step ||
        old.legIndex != widget.legIndex ||
        !identical(old.itinerary, widget.itinerary)) {
      _update();
    }
    // Unless the rider is looking at something else.
    final (before, now) = widget.whole
        ? (_View.follow, _View.overview)
        : (_View.overview, _View.follow);
    if (old.whole != widget.whole && _view == before) {
      _view = now;
      if (_ready) unawaited(_frame());
    }
  }

  @override
  void dispose() {
    widget.listenable.removeListener(_update);
    widget.covered.removeListener(_onCovered);
    _return?.cancel();
    _settle?.cancel();
    super.dispose();
  }

  /// Once the sheet stops: every frame of a drag would be too many. The whole
  /// trip fits again in what is left.
  void _onCovered() {
    _settle?.cancel();
    _settle = Timer(const Duration(milliseconds: 150), () async {
      final map = _map;
      if (map == null || !_ready || !mounted) return;
      await _own.run(
        () => map.updateContentInsets(widget.covered.value, true),
        follow: _track,
      );
      if (_view == _View.overview && !_moved) await _frame();
    });
  }

  Future<void> _onStyle() async {
    final map = _map;
    if (map == null || !mounted) return;
    final brightness = Theme.of(context).brightness;
    final dark = brightness == Brightness.dark;
    final casing = dark ? AppColorsDark.mapCasing : AppColorsLight.mapCasing;
    final ink = MapInk.of(context);
    final pin = Theme.of(context).colorScheme.secondary;
    _signs.clear();
    await addBuildings(map, dark: dark, belowLayerId: firstLabelLayer);
    _drawn = null;
    await map.addGeoJsonSource('trip-done', Geo.collection(const []));
    await map.addGeoJsonSource('trip-ahead', Geo.collection(const []));
    // The trip runs under the names, over the buildings.
    await map.addLineLayer(
      'trip-done',
      'trip-done',
      ml.LineLayerProperties(
        lineColor: dark ? '#6B7080' : '#A7ABB3',
        lineWidth: 7,
        lineCap: 'round',
        lineJoin: 'round',
      ),
      belowLayerId: firstLabelLayer,
    );
    await addRouteLine(
      map,
      'trip-ahead',
      'trip-ahead',
      casing: casing,
      brightness: brightness,
      extra: 1,
      belowLayerId: firstLabelLayer,
    );
    await addWalkDots(
      map,
      'trip-ahead',
      'trip-ahead-walk',
      color: TransitModeStyle.of('walk', brightness: brightness).color,
      casing: casing,
      belowLayerId: firstLabelLayer,
    );
    await addRouteMarks(
      map,
      'trip',
      ink: ink,
      casing: casing,
      pin: pin,
      along: _sources,
    );
    if (!mounted) return;
    _ready = true;
    _gate.reset();
    await map.updateContentInsets(widget.covered.value);
    await _update();
    await _frame(animate: false);
  }

  /// Points the camera at what the view is about.
  Future<void> _frame({bool? animate}) async {
    final map = _map;
    if (map == null || !mounted) return;
    animate ??= !MediaQuery.disableAnimationsOf(context);
    if (_view == _View.follow) {
      await Future.wait([_startFollow(animate: animate), _mark(map)]);
    } else if (_view == _View.overview) {
      _moved = false;
      await map.updateMyLocationTrackingMode(ml.MyLocationTrackingMode.none);
      await Future.wait([_overview(animate: animate), _mark(map)]);
    }
  }

  static const _sources = ['trip-ahead', 'trip-done'];

  /// The air around the whole trip, on top of what is covered.
  static const _air = EdgeInsets.symmetric(horizontal: 40, vertical: 32);

  /// Stops, signs and the end of what is left of the trip. Seen whole, each
  /// one has its place; while the map turns with the rider, the engine finds
  /// it.
  Future<void> _mark(ml.MapLibreMapController map) async {
    if (!_ready || !mounted) return;
    final brightness = Theme.of(context).brightness;
    final trip = widget.itinerary;
    final from = widget.legIndex ?? trip.legs.length;
    final stops = itineraryStops(
      trip,
      (l) => _legColor(l, brightness),
      from: from,
    );
    final end = trip.legs.lastOrNull?.to.position;
    final whole = _view == _View.overview && !_room.isEmpty;
    final view = widget.covered.value.deflateRect(Offset.zero & _room);
    final labels = whole && trip.legs.isNotEmpty
        ? layOutRoute(
            frame: MapFrame(_air.deflateRect(view), trip.fullPath),
            view: view.deflate(6),
            parts: [
              for (final (i, l) in trip.legs.indexed)
                RoutePart(
                  l.path,
                  _legColor(l, brightness),
                  line: i < from ? null : l.line,
                ),
            ],
            stops: stops,
            destination: end,
            letters: VectorStyle.lettersOf(context),
          )
        : null;
    final rides = [
      for (final (i, l) in trip.legs.indexed)
        if (l.line case final line? when i >= from)
          RouteRide(line, l.path, part: i),
    ];
    final lines = [for (final r in rides) r.line];
    try {
      await addSignImages(map, lines, brightness, _signs);
      await addSignImages(map, lines, brightness, _signs, short: true);
      await Future.wait([
        clearOfWalks(map, 'trip', along: _sources, on: labels == null),
        map.setGeoJsonSource(
          'trip-stops',
          routeStopFeatures(stops, labels: labels),
        ),
        map.setGeoJsonSource(
          'trip-signs',
          routeSignFeatures(rides, labels: labels),
        ),
        map.setGeoJsonSource(
          'trip-end',
          Geo.collection([if (end != null) Geo.point(end)]),
        ),
      ]);
    } catch (e) {
      debugPrint('TripVectorMap: marks failed ($e)');
    }
  }

  Future<void> _update() async {
    final map = _map;
    if (map == null || !_ready || !mounted) return;
    final trip = widget.itinerary;
    final leg = widget.legIndex;
    final at = widget.position();
    final along = widget.along?.call();
    final brightness = Theme.of(context).brightness;
    final last = _drawn;
    final newTrip = !identical(last?.trip, trip);
    // The lines go to the map again only when the cut would be seen to move:
    // sending them with every fix is most of what a trip costs the phone.
    final cut =
        newTrip ||
        last!.leg != leg ||
        GeoUtils.haversine(last.at, at) >= _cutEvery;
    final g = cut
        ? tripGeometry(
            trip,
            legIndex: leg,
            at: at,
            along: along,
            brightness: brightness,
          )
        : null;
    if (cut) _drawn = (trip: trip, leg: leg, at: at);
    // On a bus the arrow follows the street, not the noisy GPS course. On
    // foot it turns with the person, who may go against the line.
    final riding = leg != null && trip.legs[leg].type == LegType.ride;
    _lastBearing =
        (riding && along != null
            ? bearingAlong(trip.legs[leg].path, along)
            : widget.course?.call() ?? (newTrip ? g?.bearing : null)) ??
        _lastBearing;
    final now = DateTime.now();
    try {
      await Future.wait([
        if (g != null) ...[
          map.setGeoJsonSource('trip-done', g.done),
          map.setGeoJsonSource('trip-ahead', g.ahead),
        ],
        // The first time, they come with the view.
        if (last != null)
          if (newTrip && _view == _View.overview && !_moved)
            _frame()
          else if (newTrip || last.leg != leg)
            _mark(map),
        if (_gate.admits(at, heading: _lastBearing, now: now))
          map.updateManualLocation(
            ml.ManualLocationUpdate(
              target: toMl(at),
              bearing: _lastBearing,
              timestamp: now,
            ),
          ),
      ]);
    } catch (e) {
      debugPrint('TripVectorMap: update failed ($e)');
    }
  }

  /// Metres between two cuts of the line.
  static const _cutEvery = 8.0;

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
    await _own.run(
      () => animate
          ? map.animateCamera(cam, duration: const Duration(milliseconds: 700))
          : map.moveCamera(cam),
      follow: _track,
    );
  }

  Future<void> _track() async {
    if (!mounted || _view != _View.follow) return;
    await _map?.updateMyLocationTrackingMode(
      ml.MyLocationTrackingMode.trackingGps,
    );
  }

  Future<void> _overview({bool animate = true}) async {
    final map = _map;
    final b = boundsOf(widget.itinerary.fullPath);
    if (map == null || b == null) return;
    // Flat and north-up first, so the bounds fit the screen.
    await map.moveCamera(ml.CameraUpdate.tiltTo(0));
    await map.moveCamera(ml.CameraUpdate.bearingTo(0));
    final cam = ml.CameraUpdate.newLatLngBounds(
      b,
      left: _air.left,
      top: _air.top,
      right: _air.right,
      bottom: _air.bottom,
    );
    await (animate
        ? map.animateCamera(cam, duration: const Duration(milliseconds: 600))
        : map.moveCamera(cam));
  }

  Future<void> _show(_View view) async {
    _return?.cancel();
    setState(() => _view = view);
    await _frame();
  }

  void _waitToReturn() {
    _return?.cancel();
    if (_view != _View.free) return;
    _return = Timer(_lookAround, () {
      if (mounted && _view == _View.free) _show(_View.follow);
    });
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final cs = Theme.of(context).colorScheme;
    final start = widget.position();
    final following = _view == _View.follow;
    return Stack(
      children: [
        ValueListenableBuilder(
          valueListenable: widget.covered,
          builder: (context, covered, map) => CreditedMap(
            credits: MapSource.streets,
            // Clear of the sheet, across from the view button.
            corner: Alignment.bottomLeft,
            margin: EdgeInsets.fromLTRB(
              AppSpacing.gutter,
              0,
              72,
              covered.bottom + AppSpacing.gutter,
            ),
            map: map!,
          ),
          child: LayoutBuilder(
            builder: (context, room) {
              _room = room.biggest;
              return MapTouch(
                child: ml.MapLibreMap(
                  androidView: androidMapView,
                  annotationOrder: noAnnotations,
                  styleString: VectorStyle.of(context, streetsFirst: true),
                  initialCameraPosition: ml.CameraPosition(
                    target: toMl(start),
                    zoom: 16,
                  ),
                  onMapCreated: (c) {
                    _map = c;
                    restWhenCovered(c);
                  },
                  onStyleLoadedCallback: _onStyle,
                  // A pan ends GPS tracking; a pinch zoom keeps following.
                  onCameraTrackingDismissed: () {
                    if (_view != _View.follow || _own.underWay || !mounted) {
                      return;
                    }
                    setState(() => _view = _View.free);
                    _waitToReturn();
                  },
                  // Not while the finger is still on it.
                  onCameraMoveStarted: (reason) {
                    _return?.cancel();
                    if (reason == ml.CameraMoveReason.gesture) _moved = true;
                  },
                  onCameraIdle: _waitToReturn,
                  locationSource: const ml.ManualLocationSource(),
                  myLocationEnabled: true,
                  myLocationRenderMode: ml.MyLocationRenderMode.gps,
                  // No fill tint: on Android it floods the whole navigation icon
                  // and the arrow disappears into a solid disc.
                  myLocationStyle: const ml.MyLocationStyle(
                    accuracyCircleEnabled: false,
                  ),
                  tiltGesturesEnabled: false,
                  compassEnabled: false,
                  attributionButtonMargins: noCreditsButton,
                  cameraTargetBounds: cityBounds,
                  minMaxZoomPreference: const ml.MinMaxZoomPreference(10, 19),
                ),
              );
            },
          ),
        ),
        ValueListenableBuilder(
          valueListenable: widget.covered,
          builder: (context, covered, button) => Positioned(
            right: 16,
            bottom: covered.bottom + 16,
            child: button!,
          ),
          child: FloatingActionButton.small(
            heroTag: null,
            tooltip: following ? 'Ver todo el viaje' : 'Volver a donde estoy',
            backgroundColor: dark
                ? cs.surfaceContainerHigh
                : cs.surfaceContainerLowest,
            foregroundColor: following ? cs.onSurfaceVariant : cs.primary,
            onPressed: () => _show(following ? _View.overview : _View.follow),
            child: Icon(following ? Icons.route_outlined : Icons.navigation),
          ),
        ),
      ],
    );
  }
}
