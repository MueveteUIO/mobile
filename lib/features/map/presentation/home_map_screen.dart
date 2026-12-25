import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';

import '../../../core/geo/geo.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/widgets.dart';
import '../../profile/application/settings_controller.dart';
import '../../reports/presentation/report_widgets.dart';
import '../../routing/application/places.dart';
import '../application/compass.dart';
import '../application/location_controller.dart';
import '../application/map_layers.dart';
import '../application/map_state.dart';
import '../traffic/traffic_layer.dart';
import '../traffic/traffic_model.dart';
import '../vector/vector_map.dart';
import '../widgets/map_widgets.dart';
import 'widgets/follow_camera.dart';
import 'widgets/home_controls.dart';
import 'widgets/home_layers.dart';
import 'widgets/home_sheet.dart';
import 'widgets/home_vector_map.dart';
import 'widgets/location_prompt.dart';
import 'widgets/map_camera_animator.dart';
import 'widgets/map_layers.dart';
import 'widgets/point_sheet.dart';
import 'widgets/stop_sheet.dart';
import 'widgets/traffic_legend.dart';

/// S1: Map home.
///
/// Interaction model taken from Google Maps and Waze:
/// * The location button cycles like Google Maps: a tap flies to you and
///   **follows** you (blue icon); a second tap turns the map with you
///   (**heading-up**, compass icon); a third goes back to north-up.
///   Dragging the map releases it (grey icon).
/// * Two-finger rotation; a compass appears and resets north on tap.
/// * Dragging the map tucks the sheet away so the map gets the screen.
/// * Long-press drops a pin with "Ir aquí / Salir desde aquí".
/// * "Capas" switches map type and details; "Tráfico" is one tap away.
/// * Every action answers with a short, consistent haptic.

class HomeMapScreen extends ConsumerStatefulWidget {
  const HomeMapScreen({super.key});

  @override
  ConsumerState<HomeMapScreen> createState() => _HomeMapScreenState();
}

class _HomeMapScreenState extends ConsumerState<HomeMapScreen>
    with TickerProviderStateMixin {
  final MapController _map = MapController();
  late final MapCameraAnimator _camera = MapCameraAnimator(this, _map);
  final DraggableScrollableController _sheet = DraggableScrollableController();
  final ValueNotifier<LatLng?> _pin = ValueNotifier(null);
  final ValueNotifier<CameraMode> _mode = ValueNotifier(CameraMode.free);

  /// GPU vector map (MapLibre) on phones; the raster map elsewhere and in
  /// tests. Fixed for the life of the screen.
  late final bool _vector = ref.read(vectorMapsProvider);
  final HomeVectorController _vec = HomeVectorController();
  bool _gestureSinceIdle = false;
  late final FollowCamera _followCam = FollowCamera(
    this,
    _map,
    paused: () => _camera.animating,
  );
  late final AppLifecycleListener _lifecycle;

  /// flutter_map reports rotations only as map events: `onPositionChanged`
  /// runs before a `moveAndRotate` turns the map, and not at all for a
  /// pure rotation, so the compass would lag a frame or stay up at north.
  late final StreamSubscription<MapEvent> _mapEvents;
  final ValueNotifier<double> _rotation = ValueNotifier(0);
  late final LocationController _location;
  late final CompassController _compass;
  Timer? _debounce;

  /// Following mode a pan interrupted, and the wait to go back to it.
  CameraMode? _interrupted;
  Timer? _return;
  static const _lookAround = Duration(seconds: 20);

  /// How close the map gets to the rider.
  static const _closeUp = 16.0;

  bool _mapReady = false;

  /// Not covered by another screen or tab.
  bool _seen = true;

  /// A flight asked for before the map was laid out (first GPS fix at
  /// launch): replayed from [_onMapReady].
  (LatLng, double?)? _pendingFly;
  bool _userMoved = false;
  bool _collapsedThisGesture = false;

  @override
  void initState() {
    super.initState();
    _location = ref.read(locationControllerProvider.notifier);
    _compass = ref.read(compassProvider.notifier)..start(this);
    // The compass is for the visible map only: no sensor in background.
    _mapEvents = _map.mapEventStream.listen(
      (e) => _rotation.value = e.camera.rotation,
    );
    _lifecycle = AppLifecycleListener(
      onHide: () => _compass.stop(this),
      onShow: () {
        if (_seen) _compass.start(this);
      },
    );
    ref.listenManual(riderHeadingProvider, (_, h) {
      // The vector map turns by itself (see HomeVectorMap).
      if (_vector) return;
      if (h == null || _mode.value != CameraMode.followHeading) return;
      _followCam.follow(rotation: -h, jump: AppMotion.reduced(context));
    });
    // Already-granted permission: locate silently (never prompt at start)
    // and keep the blue dot live while this screen exists.
    ref.listenManual(locationControllerProvider.select((s) => s.status), (
      prev,
      next,
    ) {
      if (next != LocationStatus.granted) return;
      if (prev != LocationStatus.granted &&
          ref.read(locationControllerProvider).fixAt == null) {
        _location.locate();
      }
      _location.startTracking(holder: this);
    });
    // The place it opens at is already on the map: only follow from there.
    if (ref.read(openingPlaceProvider) case final p?) {
      _mode.value = CameraMode.follow;
      _pendingFly = (p, _closeUp);
    }
    ref.listenManual(locationControllerProvider.select((s) => s.position), (
      prev,
      next,
    ) {
      if (next == null || next == prev) return;
      ref.read(mapFocusProvider.notifier).set(next);
      if (prev == null && !_userMoved) {
        // First fix: fly to the rider, like opening Google Maps. Outside
        // the area the map covers the camera stays on Quito.
        if (!QuitoGeo.contains(next)) return;
        _mode.value = CameraMode.follow;
        _follow(next, zoom: _closeUp);
      } else if (!_vector && _mode.value != CameraMode.free && _mapReady) {
        // Glide, don't fly: fixes arrive every few metres, and an eased
        // flight restarted on each one makes the camera stutter.
        _followCam.follow(center: next, jump: AppMotion.reduced(context));
      }
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final seen = TickerMode.valuesOf(context).enabled;
    if (seen == _seen) return;
    _seen = seen;
    // Covered by another screen: the sensor rests too. After the frame,
    // because the widgets that draw the heading hear about it.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _seen ? _compass.start(this) : _compass.stop(this);
    });
  }

  @override
  void dispose() {
    _location.stopTracking(holder: this);
    // After the frame here too: those widgets may be closing with this one.
    final compass = _compass;
    WidgetsBinding.instance.addPostFrameCallback((_) => compass.stop(this));
    _lifecycle.dispose();
    _mapEvents.cancel();
    _debounce?.cancel();
    _return?.cancel();
    _followCam.dispose();
    _camera.dispose();
    _sheet.dispose();
    _pin.dispose();
    _mode.dispose();
    _rotation.dispose();
    _map.dispose();
    super.dispose();
  }

  void _fly(LatLng p, {double? zoom, double? rotation, Duration? duration}) {
    ref.read(mapFocusProvider.notifier).set(p);
    if (!_mapReady) {
      _pendingFly = (p, zoom);
      return;
    }
    if (_vector) {
      _vec.flyTo(
        p,
        zoom: zoom,
        rotation: rotation,
        duration: duration ?? const Duration(milliseconds: 700),
        reduceMotion: AppMotion.reduced(context),
      );
      return;
    }
    _camera.animateTo(
      center: p,
      zoom: zoom,
      rotation: rotation,
      duration: duration ?? const Duration(milliseconds: 700),
      reduceMotion: AppMotion.reduced(context),
    );
  }

  /// Flies to [p] and hands the camera to the current follow [_mode]. On
  /// the vector map MapLibre then follows the puck at frame rate.
  void _follow(LatLng p, {double? zoom}) {
    if (!_vector) {
      _fly(p, zoom: zoom);
      return;
    }
    ref.read(mapFocusProvider.notifier).set(p);
    if (!_mapReady) {
      _pendingFly = (p, zoom);
      return;
    }
    _vec.setMode(
      _mode.value,
      at: p,
      zoom: zoom,
      reduceMotion: AppMotion.reduced(context),
    );
  }

  LatLng get _center {
    if (_vector) return _vec.center ?? ref.read(mapFocusProvider);
    try {
      return _map.camera.center;
    } catch (_) {
      return ref.read(mapFocusProvider);
    }
  }

  void _onMapReady() {
    _mapReady = true;
    final pending = _pendingFly;
    _pendingFly = null;
    if (pending == null || !mounted) return;
    if (_mode.value != CameraMode.free) {
      _follow(pending.$1, zoom: pending.$2);
    } else {
      _fly(pending.$1, zoom: pending.$2);
    }
  }

  /// The rider took the map: it is theirs to look around.
  void _free() {
    if (_mode.value == CameraMode.free) return;
    _interrupted = _mode.value;
    _mode.value = CameraMode.free;
  }

  /// Back to the rider once the map has been still for a while, unless the
  /// rider is reading something that opened from it.
  void _waitToReturn() {
    _return?.cancel();
    if (_interrupted == null) return;
    _return = Timer(_lookAround, () {
      if (!mounted) return;
      final before = _interrupted;
      final p = ref.read(locationControllerProvider).position;
      if (before == null || _mode.value != CameraMode.free) {
        _interrupted = null;
        return;
      }
      final reading =
          !_seen ||
          !(ModalRoute.of(context)?.isCurrent ?? true) ||
          (_sheet.isAttached && _sheet.size > AppSizes.sheetPeek + 0.05);
      if (reading || p == null || !QuitoGeo.contains(p)) {
        _waitToReturn();
        return;
      }
      _interrupted = null;
      _mode.value = before;
      _follow(p);
    });
  }

  /// A finger started moving the vector map. Following ends only when a
  /// pan dismisses MapLibre's tracking ([_onTrackingDismissed]): a pinch
  /// zoom keeps following, like Google Maps.
  void _onVectorGesture() {
    _userMoved = true;
    _gestureSinceIdle = true;
    _return?.cancel();
    _collapseSheet();
  }

  void _onTrackingDismissed() {
    _userMoved = true;
    _free();
  }

  void _onVectorIdle(LatLng center) {
    if (!_gestureSinceIdle) return;
    _gestureSinceIdle = false;
    _collapsedThisGesture = false;
    if (!mounted) return;
    ref.read(mapFocusProvider.notifier).set(center);
    _waitToReturn();
  }

  void _collapseSheet() {
    if (_collapsedThisGesture ||
        !_sheet.isAttached ||
        _sheet.size <= AppSizes.sheetPeek + 0.05) {
      return;
    }
    _collapsedThisGesture = true;
    final d = AppMotion.of(context, AppDurations.sheet);
    if (d == Duration.zero) {
      _sheet.jumpTo(AppSizes.sheetPeek);
    } else {
      _sheet.animateTo(
        AppSizes.sheetPeek,
        duration: d,
        curve: AppCurves.standard,
      );
    }
  }

  void _onCamera(MapCamera camera, bool hasGesture) {
    _mapReady = true;
    _rotation.value = camera.rotation;
    if (!hasGesture) return;
    // The rider took the map: stop following and give the map the screen.
    _userMoved = true;
    _camera.cancel();
    _followCam.stop();
    _free();
    _waitToReturn();
    _collapseSheet();
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 700), () {
      _collapsedThisGesture = false;
      if (mounted) ref.read(mapFocusProvider.notifier).set(camera.center);
    });
  }

  double get _closeZoom {
    if (_vector) {
      final z = _vec.zoom ?? 14;
      return z < 15.5 ? 16.5 : z;
    }
    try {
      return _map.camera.zoom < 15.5 ? 16.5 : _map.camera.zoom;
    } catch (_) {
      return 16.5;
    }
  }

  Future<void> _locate() async {
    final loc = ref.read(locationControllerProvider);
    // A fix is already on its way (spinner on the button).
    if (loc.busy) return;
    final haptics = ref.read(hapticsProvider);
    haptics.tap();
    if (loc.granted && loc.position != null) {
      switch (_mode.value) {
        case CameraMode.free:
          _goTo(loc.position!);
        case CameraMode.follow:
          _headingUp(loc.position!);
        case CameraMode.followHeading:
          _northUp(loc.position!);
      }
      _location.startTracking(holder: this, userInitiated: true);
      return;
    }
    final p = await ensureLocation(context, ref);
    if (p == null || !mounted) return;
    haptics.selection();
    _goTo(p);
    _location.startTracking(holder: this, userInitiated: true);
  }

  /// Second tap: the map turns with the rider, a little closer, like the
  /// compass mode of Google Maps. Without a heading yet (no compass and
  /// standing still) the map waits for one, north up.
  void _headingUp(LatLng p) {
    _mode.value = CameraMode.followHeading;
    if (_vector) {
      _follow(p, zoom: math.max(_closeZoom, 17));
      return;
    }
    final h = ref.read(riderHeadingProvider);
    _fly(p, zoom: math.max(_closeZoom, 17), rotation: h == null ? null : -h);
  }

  /// Third tap: back to following north-up.
  void _northUp(LatLng p) {
    _mode.value = CameraMode.follow;
    if (_vector) {
      final reduce = AppMotion.reduced(context);
      _vec
          .setMode(CameraMode.follow)
          .then((_) => _vec.northUp(reduceMotion: reduce));
      return;
    }
    _followCam.clearRotation();
    _fly(p, rotation: 0);
  }

  /// Centers on the rider and follows; outside Quito explains instead of
  /// pinning the camera to the edge of the map.
  void _goTo(LatLng p) {
    if (!QuitoGeo.contains(p)) {
      _mode.value = CameraMode.free;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            content: Text(
              'Estás fuera del área que cubre MuéveteUIO. El mapa se queda '
              'en Quito.',
            ),
          ),
        );
      return;
    }
    _mode.value = CameraMode.follow;
    _follow(p, zoom: _closeZoom);
  }

  void _resetNorth() {
    ref.read(hapticsProvider).selection();
    if (_vector) {
      final reduce = AppMotion.reduced(context);
      if (_mode.value == CameraMode.followHeading) {
        _mode.value = CameraMode.follow;
        _vec
            .setMode(CameraMode.follow)
            .then((_) => _vec.northUp(reduceMotion: reduce));
      } else {
        _vec.northUp(reduceMotion: reduce);
      }
      return;
    }
    // Heading-up keeps turning the map; north means "stop that".
    if (_mode.value == CameraMode.followHeading) {
      _mode.value = CameraMode.follow;
      _followCam.clearRotation();
    }
    _camera.animateTo(
      rotation: 0,
      duration: const Duration(milliseconds: 400),
      reduceMotion: AppMotion.reduced(context),
    );
  }

  void _report() {
    ref.read(hapticsProvider).tap();
    final pos = ref.read(locationControllerProvider).position ?? _center;
    showReportSheet(context, position: pos);
  }

  void _onLongPress(TapPosition _, LatLng p) => _dropPin(p);

  void _dropPin(LatLng p) {
    ref.read(hapticsProvider).press();
    _pin.value = p;
    _showPoint(p).whenComplete(() {
      if (mounted) _pin.value = null;
    });
  }

  Future<void> _showPoint(LatLng p, {Place? place}) =>
      showModalBottomSheet<void>(
        context: context,
        showDragHandle: true,
        useSafeArea: true,
        isScrollControlled: true,
        builder: (sheetContext) => PointSheet(point: p, place: place),
      );

  @override
  Widget build(BuildContext context) {
    final layers = ref.watch(mapLayersProvider);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final live = layers.traffic && liveTrafficAvailable;
    // The bottom belongs to the thumb, so the credits go on top: under the
    // traffic legend when it is there.
    final creditsMargin = EdgeInsets.fromLTRB(
      AppSpacing.gutter,
      MediaQuery.paddingOf(context).top +
          AppSpacing.sm +
          (layers.traffic ? 34 + 48 * textGrowth(context, 12) : 0),
      AppSpacing.gutter,
      0,
    );
    final openZoom = ref.read(openingPlaceProvider) == null ? 14.0 : _closeUp;
    final map = _vector
        ? HomeVectorMap(
            controller: _vec,
            initialCenter: ref.read(mapFocusProvider),
            initialZoom: openZoom,
            pin: _pin,
            bottomInset: MediaQuery.sizeOf(context).height * AppSizes.sheetPeek,
            creditsMargin: creditsMargin,
            onReady: _onMapReady,
            onGesture: _onVectorGesture,
            onIdle: _onVectorIdle,
            onRotation: (r) => _rotation.value = r,
            onTrackingDismissed: _onTrackingDismissed,
            onLongPress: _dropPin,
            onStopTap: (s) {
              ref.read(hapticsProvider).selection();
              showStopSheet(context, s);
            },
            onLineTap: (l) {
              ref.read(hapticsProvider).selection();
              context.go('/lines/${Uri.encodeComponent(l.id)}');
            },
            onPlaceTap: (p) {
              ref.read(hapticsProvider).selection();
              _showPoint(p.place.position, place: p.place);
            },
            onReportTap: (r) => showReport(context, r),
          )
        : AppMap(
            controller: _map,
            initialCenter: ref.read(mapFocusProvider),
            initialZoom: openZoom,
            allowRotation: true,
            onLongPress: _onLongPress,
            onPositionChanged: _onCamera,
            onMapReady: _onMapReady,
            overlayLayers: [if (live) liveTrafficTiles(dark: dark)],
            extraCredits: [if (live) MapSource.tomTom],
            creditsMargin: creditsMargin,
            children: [
              if (layers.traffic && !live) const EstimatedTrafficLayer(),
              if (layers.lines) HomeLinesLayer(trafficOn: layers.traffic),
              if (layers.stops) const HomeStopsLayer(),
              if (layers.reports) const HomeReportsLayer(),
              const UserLocationLayer(),
              ValueListenableBuilder<LatLng?>(
                valueListenable: _pin,
                builder: (context, p, _) =>
                    p == null ? const SizedBox.shrink() : PinLayer(point: p),
              ),
            ],
          );
    final darkMap =
        layers.base == MapBaseType.satelite ||
        Theme.of(context).brightness == Brightness.dark;
    return StatusBarIcons(
      light: darkMap,
      child: Scaffold(
        body: MapSheetLayout(
          map: map,
          darkMap: darkMap,
          controller: _sheet,
          overlays: [
            if (layers.traffic)
              const Positioned(
                top: 0,
                left: AppSpacing.gutter,
                right: AppSpacing.gutter,
                child: SafeArea(
                  child: Padding(
                    padding: EdgeInsets.only(top: AppSpacing.sm),
                    child: Align(
                      alignment: Alignment.topLeft,
                      child: TrafficLegendPill(),
                    ),
                  ),
                ),
              ),
            Positioned.fill(
              child: HomeControls(
                mode: _mode,
                rotation: _rotation,
                onLocate: _locate,
                onNorth: _resetNorth,
                onReport: _report,
              ),
            ),
          ],
          sheetChildren: [
            SearchPill(
              onTap: () {
                ref.read(hapticsProvider).tap();
                context.push('/search');
              },
            ),
            const QuickPlaces(),
            const NetworkStatus(),
            const TripGreeting(),
            if (layers.traffic) ...[
              SectionHeader(
                'Tráfico ahora',
                trailing: IconButton(
                  tooltip: '¿De dónde sale el tráfico?',
                  icon: const Icon(Icons.info_outline),
                  onPressed: () => showTrafficInfo(context),
                ),
              ),
              const TrafficNowCard(),
            ],
            const NearbyReports(),
            const NearbyStops(),
          ],
        ),
      ),
    );
  }
}
