import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';

import '../../../core/geo/geo.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/widgets.dart';
import '../../../data/providers.dart';
import '../../planner/application/recurring_trips.dart';
import '../../planner/application/saved_places.dart';
import '../../reports/application/reports_controller.dart';
import '../../reports/presentation/report_widgets.dart';
import '../../routing/application/places.dart';
import '../../routing/application/route_query.dart';
import '../application/compass.dart';
import '../application/location_controller.dart';
import '../application/map_layers.dart';
import '../application/map_state.dart';
import '../traffic/traffic_layer.dart';
import '../vector/vector_map.dart';
import '../traffic/traffic_model.dart';
import '../widgets/map_widgets.dart';
import '../../profile/application/settings_controller.dart';
import 'widgets/follow_camera.dart';
import 'widgets/home_vector_map.dart';
import 'widgets/layers_sheet.dart';
import 'widgets/location_prompt.dart';
import 'widgets/map_camera_animator.dart';
import 'widgets/map_layers.dart';
import 'widgets/stop_sheet.dart';
import 'widgets/traffic_legend.dart';

/// S1 · Map home.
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
  bool _mapReady = false;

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
      onShow: () => _compass.start(this),
    );
    ref.listenManual(riderHeadingProvider, (_, h) {
      // The vector map turns with MapLibre's own compass tracking.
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
          ref.read(locationControllerProvider).position == null) {
        _location.locate();
      }
      _location.startTracking(holder: this);
    });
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
        _follow(next, zoom: 16);
      } else if (!_vector && _mode.value != CameraMode.free && _mapReady) {
        // Glide, don't fly: fixes arrive every few metres, and an eased
        // flight restarted on each one makes the camera stutter.
        _followCam.follow(center: next, jump: AppMotion.reduced(context));
      }
    });
  }

  @override
  void dispose() {
    _location.stopTracking(holder: this);
    _compass.stop(this);
    _lifecycle.dispose();
    _mapEvents.cancel();
    _debounce?.cancel();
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

  /// A finger started moving the vector map. Following ends only when a
  /// pan dismisses MapLibre's tracking ([_onTrackingDismissed]): a pinch
  /// zoom keeps following, like Google Maps.
  void _onVectorGesture() {
    _userMoved = true;
    _gestureSinceIdle = true;
    _collapseSheet();
  }

  void _onTrackingDismissed() {
    _userMoved = true;
    if (_mode.value != CameraMode.free) _mode.value = CameraMode.free;
  }

  void _onVectorIdle(LatLng center) {
    if (!_gestureSinceIdle) return;
    _gestureSinceIdle = false;
    _collapsedThisGesture = false;
    if (mounted) ref.read(mapFocusProvider.notifier).set(center);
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
    if (_mode.value != CameraMode.free) _mode.value = CameraMode.free;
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

  void _toggleTraffic() {
    final on = ref.read(mapLayersProvider).traffic;
    ref.read(hapticsProvider).selection();
    ref.read(mapLayersProvider.notifier).setTraffic(!on);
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
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (sheetContext) => _PointSheet(point: p),
    ).whenComplete(() {
      if (mounted) _pin.value = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final layers = ref.watch(mapLayersProvider);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final live = layers.traffic && liveTrafficAvailable;
    final map = _vector
        ? HomeVectorMap(
            controller: _vec,
            initialCenter: ref.read(mapFocusProvider),
            pin: _pin,
            bottomInset: MediaQuery.sizeOf(context).height * AppSizes.sheetPeek,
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
            onReportTap: (r) => _showReport(context, r),
          )
        : AppMap(
            controller: _map,
            initialCenter: ref.read(mapFocusProvider),
            initialZoom: 14,
            allowRotation: true,
            onLongPress: _onLongPress,
            onPositionChanged: _onCamera,
            onMapReady: _onMapReady,
            overlayLayers: [if (live) liveTrafficTiles(dark: dark)],
            extraAttributions: [if (live) 'TomTom Traffic'],
            children: [
              if (layers.traffic && !live) const EstimatedTrafficLayer(),
              if (layers.lines) _LinesLayer(trafficOn: layers.traffic),
              if (layers.stops) const _StopsLayer(),
              if (layers.reports) const _ReportsLayer(),
              const UserLocationLayer(),
              ValueListenableBuilder<LatLng?>(
                valueListenable: _pin,
                builder: (context, p, _) =>
                    p == null ? const SizedBox.shrink() : PinLayer(point: p),
              ),
            ],
          );
    return Scaffold(
      body: MapSheetLayout(
        map: map,
        controller: _sheet,
        overlays: [
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: SafeArea(
              bottom: false,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      AppSpacing.gutter,
                      AppSpacing.lg,
                      AppSpacing.gutter,
                      AppSpacing.sm,
                    ),
                    child: _SearchPill(
                      onTap: () {
                        ref.read(hapticsProvider).tap();
                        context.push('/search');
                      },
                    ),
                  ),
                  _QuickChips(
                    trafficOn: layers.traffic,
                    onTraffic: _toggleTraffic,
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      AppSpacing.gutter,
                      AppSpacing.sm,
                      AppSpacing.gutter,
                      0,
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Align(
                            alignment: Alignment.topLeft,
                            child: AnimatedSwitcher(
                              duration: AppMotion.of(
                                context,
                                AppDurations.fast,
                              ),
                              child: layers.traffic
                                  ? const TrafficLegendPill()
                                  : const SizedBox.shrink(),
                            ),
                          ),
                        ),
                        const SizedBox(width: AppSpacing.sm),
                        Column(
                          children: [
                            _RoundMapButton(
                              icon: Icons.layers_outlined,
                              tooltip: 'Capas y tipo de mapa',
                              onPressed: () {
                                ref.read(hapticsProvider).tap();
                                showLayersSheet(context);
                              },
                            ),
                            ValueListenableBuilder<double>(
                              valueListenable: _rotation,
                              builder: (context, r, _) =>
                                  _Compass(rotation: r, onPressed: _resetNorth),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          Positioned.fill(
            child: ValueListenableBuilder<CameraMode>(
              valueListenable: _mode,
              builder: (context, mode, _) =>
                  _Fabs(mode: mode, onLocate: _locate, onReport: _report),
            ),
          ),
        ],
        sheetChildren: [
          const _NetworkStatus(),
          const _TripGreeting(),
          if (layers.traffic) ...[
            SectionHeader(
              'Tráfico ahora',
              first: true,
              trailing: IconButton(
                tooltip: '¿De dónde sale el tráfico?',
                icon: const Icon(Icons.info_outline),
                onPressed: () => showTrafficInfo(context),
              ),
            ),
            const TrafficNowCard(),
          ],
          SectionHeader('Cerca de ti', first: !layers.traffic),
          const _NearbyStops(),
          const SectionHeader('Reportes cerca'),
          const _NearbyReports(),
          const _MapHelp(),
        ],
      ),
    );
  }
}

/// 48 dp round map control (layers, compass), Google Maps style.
class _RoundMapButton extends StatelessWidget {
  const _RoundMapButton({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.child,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Tooltip(
      message: tooltip,
      child: Semantics(
        button: true,
        label: tooltip,
        excludeSemantics: true,
        onTap: onPressed,
        child: Material(
          color: cs.surfaceContainerLowest,
          elevation: AppElevation.level2,
          shadowColor: cs.shadow.withValues(alpha: 0.3),
          shape: const CircleBorder(),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onPressed,
            child: SizedBox.square(
              dimension: AppSizes.minTouchTarget,
              child: Center(child: child ?? Icon(icon, color: cs.onSurface)),
            ),
          ),
        ),
      ),
    );
  }
}

/// Compass shown only while the map is rotated; the red tip points north.
class _Compass extends StatelessWidget {
  const _Compass({required this.rotation, required this.onPressed});

  final double rotation;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final r = rotation % 360;
    final visible = r > 1.5 && r < 358.5;
    final cs = Theme.of(context).colorScheme;
    if (!visible) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.sm),
      child: _RoundMapButton(
        icon: Icons.explore,
        tooltip: 'Orientar el mapa al norte',
        onPressed: onPressed,
        child: Transform.rotate(
          angle: rotation * math.pi / 180,
          child: CustomPaint(
            size: const Size(14, 26),
            painter: _NeedlePainter(north: cs.secondary, south: cs.outline),
          ),
        ),
      ),
    );
  }
}

class _NeedlePainter extends CustomPainter {
  _NeedlePainter({required this.north, required this.south});

  final Color north;
  final Color south;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    canvas.drawPath(
      ui.Path()
        ..moveTo(w / 2, 0)
        ..lineTo(w, h / 2)
        ..lineTo(0, h / 2)
        ..close(),
      Paint()..color = north,
    );
    canvas.drawPath(
      ui.Path()
        ..moveTo(0, h / 2)
        ..lineTo(w, h / 2)
        ..lineTo(w / 2, h)
        ..close(),
      Paint()..color = south,
    );
  }

  @override
  bool shouldRepaint(_NeedlePainter old) =>
      old.north != north || old.south != south;
}

class _SearchPill extends StatelessWidget {
  const _SearchPill({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      label: 'Buscar destino. ¿A dónde vas?',
      excludeSemantics: true,
      onTap: onTap,
      child: Material(
        color: cs.surfaceContainerLowest,
        elevation: AppElevation.level3,
        shadowColor: cs.shadow.withValues(alpha: 0.35),
        shape: StadiumBorder(side: BorderSide(color: cs.outlineVariant)),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              minHeight: AppSizes.searchBarHeight,
            ),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
              child: Row(
                children: [
                  Icon(Icons.search, color: cs.onSurfaceVariant),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      '¿A dónde vas?',
                      style: Theme.of(context).textTheme.bodyLarge!
                          .copyWith(color: cs.onSurfaceVariant),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Prepares navigation to [destination]: straight to results when the user
/// position is known, otherwise to the search screen with the destination
/// pre-filled. Returns the location to push.
String prepareGoToPlace(WidgetRef ref, Place destination) {
  final pos = ref.read(locationControllerProvider).position;
  ref.read(recentPlacesProvider.notifier).add(destination);
  if (pos != null) {
    return RouteQuery(
      origin: Place.current(pos),
      destination: destination,
    ).location();
  }
  ref.read(tripDraftProvider.notifier).reset(destination: destination);
  return '/search';
}

/// Chip row under the search bar: one-tap traffic (Google Maps) followed
/// by the rider's saved places.
class _QuickChips extends ConsumerWidget {
  const _QuickChips({required this.trafficOn, required this.onTraffic});

  final bool trafficOn;
  final VoidCallback onTraffic;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final places = ref.watch(savedPlacesProvider);
    final cs = Theme.of(context).colorScheme;
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.gutter),
      child: Row(
        children: [
          Padding(
            padding: const EdgeInsets.only(right: AppSpacing.sm),
            child: FilterChip(
              avatar: Icon(
                Icons.traffic,
                color: trafficOn ? cs.onPrimaryContainer : cs.primary,
              ),
              showCheckmark: false,
              label: const Text('Tráfico'),
              selected: trafficOn,
              selectedColor: cs.primaryContainer,
              backgroundColor: cs.surfaceContainerLowest,
              elevation: AppElevation.level1,
              tooltip: trafficOn ? 'Ocultar tráfico' : 'Ver tráfico',
              onSelected: (_) => onTraffic(),
            ),
          ),
          for (final p in places)
            Padding(
              padding: const EdgeInsets.only(right: AppSpacing.sm),
              child: ActionChip(
                avatar: Icon(p.kind.icon, color: cs.primary),
                label: Text(p.label),
                backgroundColor: cs.surfaceContainerLowest,
                elevation: AppElevation.level1,
                tooltip: 'Ir a ${p.label}',
                onPressed: () {
                  ref.read(hapticsProvider).tap();
                  context.push(prepareGoToPlace(ref, p.asPlace));
                },
              ),
            ),
        ],
      ),
    );
  }
}

class _Fabs extends ConsumerWidget {
  const _Fabs({
    required this.mode,
    required this.onLocate,
    required this.onReport,
  });

  final CameraMode mode;
  final VoidCallback onLocate;
  final VoidCallback onReport;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sheet = MapSheetOverlay.heightOf(context);
    final loc = ref.watch(locationControllerProvider);
    final cs = Theme.of(context).colorScheme;
    // Google Maps states: gray crosshair = not centered, blue = following
    // you, compass = the map turns with you, slashed = no permission / GPS
    // off. Icon and tooltip change together (never color alone).
    final located = loc.position != null;
    final (icon, color, tip) = switch (loc.status) {
      LocationStatus.granted when mode == CameraMode.followHeading && located =>
        (Icons.explore, cs.primary, 'Siguiendo tu ubicación y rumbo'),
      LocationStatus.granted when mode == CameraMode.follow && located => (
        Icons.my_location,
        cs.primary,
        'Siguiendo tu ubicación',
      ),
      LocationStatus.granted || LocationStatus.unknown => (
        Icons.location_searching,
        cs.onSurfaceVariant,
        'Mostrar mi ubicación',
      ),
      _ => (
        Icons.location_disabled,
        cs.onSurfaceVariant,
        'Usar mi ubicación (permiso desactivado)',
      ),
    };
    return LayoutBuilder(
      builder: (context, c) {
        final hidden = sheet > c.maxHeight * 0.6;
        return Stack(
          children: [
            Positioned(
              right: AppSpacing.gutter,
              bottom: sheet + AppSpacing.lg,
              child: Offstage(
                offstage: hidden,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox.square(
                      dimension: AppSizes.fab,
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          FloatingActionButton(
                            heroTag: 'locate',
                            tooltip: tip,
                            elevation: AppElevation.level3,
                            backgroundColor: cs.surfaceContainerLowest,
                            foregroundColor: color,
                            shape: const CircleBorder(),
                            onPressed: onLocate,
                            child: AnimatedSwitcher(
                              duration: AppMotion.of(
                                context,
                                AppDurations.fast,
                              ),
                              transitionBuilder: (child, a) =>
                                  ScaleTransition(scale: a, child: child),
                              child: Icon(icon, key: ValueKey(icon), size: 26),
                            ),
                          ),
                          if (loc.busy)
                            IgnorePointer(
                              child: SizedBox.square(
                                dimension: AppSizes.fab - 4,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2.5,
                                  color: cs.primary,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: AppSpacing.md),
                    FloatingActionButton.extended(
                      heroTag: 'report',
                      tooltip: 'Reportar lo que pasa con tu bus',
                      onPressed: onReport,
                      // Tonal Quito red: findable, but search stays the
                      // primary action on the map.
                      backgroundColor: cs.secondaryContainer,
                      foregroundColor: cs.onSecondaryContainer,
                      icon: const Icon(Icons.campaign),
                      label: const Text('Reportar'),
                    ),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _LinesLayer extends ConsumerWidget {
  const _LinesLayer({this.trafficOn = false});

  /// With traffic on, street buses wait for street-level zoom so the
  /// traffic colors stay readable.
  final bool trafficOn;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lines = ref.watch(
      transitNetworkProvider.select((n) => n.value?.lines),
    );
    if (lines == null) return const SizedBox.shrink();
    // Only with a real fix: the (at most 4) lines at your closest stop are
    // the ones you can take now. With traffic on, the roads lead instead.
    final located = ref.watch(
      locationControllerProvider.select((s) => s.position != null),
    );
    final near = located && !trafficOn ? ref.watch(nearbyStopsProvider) : null;
    final emphasized = <String>{
      if (near != null && near.isNotEmpty)
        for (final l in near.first.lines.take(4)) l.id,
    };
    return ModeLinesLayer(
      lines: lines,
      dim: true,
      busMinZoom: trafficOn ? 16 : 14,
      emphasized: emphasized,
    );
  }
}

class _StopsLayer extends ConsumerWidget {
  const _StopsLayer();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final stops = ref.watch(
      transitNetworkProvider.select((n) => n.value?.stops),
    );
    if (stops == null) return const SizedBox.shrink();
    final cs = Theme.of(context).colorScheme;
    final brightness = Theme.of(context).brightness;
    // Stations first; the ~800 bus stops only at street level.
    final zoom = MapCamera.of(context).zoom;
    final shown = zoom >= 15.5
        ? stops
        : [
            for (final s in stops)
              if (s.modes.any(
                (m) =>
                    m != TransitMode.busUrbano &&
                    m != TransitMode.interparroquial,
              ))
                s,
          ];
    return StopMarkersLayer(
      stops: shown,
      color: cs.primary,
      borderColor: cs.surfaceContainerLowest,
      minZoom: 14,
      colorForStop: (s) => s.modes.isEmpty
          ? cs.primary
          : TransitModeStyle.of(
              s.modes.first.styleKey,
              brightness: brightness,
            ).color,
      onStopTap: (s) {
        ref.read(hapticsProvider).selection();
        showStopSheet(context, s);
      },
    );
  }
}

class _ReportsLayer extends ConsumerWidget {
  const _ReportsLayer();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final live = ref.watch(focusReportsProvider).value ?? const <UserReport>[];
    final pending = ref.watch(
      reportsControllerProvider.select((s) => s.pending),
    );
    final all = [...pending.values, ...live];
    if (all.isEmpty) return const SizedBox.shrink();
    return ReportsOverlay(reports: all, onTap: (r) => _showReport(context, r));
  }
}

void _showReport(BuildContext context, UserReport r) =>
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      builder: (_) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.only(bottom: AppSpacing.lg),
          child: Consumer(
            builder: (context, ref, _) {
              final network = ref.watch(transitNetworkProvider).value;
              return ReportTile(
                report: r,
                lineName: network?.lineById[r.lineId]?.badgeLabel,
              );
            },
          ),
        ),
      ),
    );

/// Dataset loading / error state inside the sheet.
class _NetworkStatus extends ConsumerWidget {
  const _NetworkStatus();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final net = ref.watch(transitNetworkProvider);
    if (net.hasError && !net.isLoading) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.gutter),
        child: InfoBanner(
          icon: Icons.error_outline,
          message:
              'No pudimos leer los datos de líneas. El mapa sigue '
              'disponible.',
          actionLabel: 'Reintentar',
          onAction: () => ref.invalidate(transitNetworkProvider),
        ),
      );
    }
    return const SizedBox.shrink();
  }
}

class _TripGreeting extends ConsumerWidget {
  const _TripGreeting();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final trips = ref.watch(recurringTripsProvider);
    final now = ref.watch(clockProvider)();
    RecurringTrip? soon;
    for (final t in trips) {
      final a = t.nextArrival(now);
      if (a != null && a.difference(now) < const Duration(hours: 3)) {
        soon = t;
        break;
      }
    }
    if (soon == null) return const SizedBox.shrink();
    final trip = soon;
    final s = ref.watch(departureSuggestionProvider(trip)).value;
    if (s == null) return const SizedBox.shrink();
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.gutter),
      child: Card(
        color: cs.primaryContainer,
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              NumText(
                'Para llegar a ${trip.to.name} a las ${Fmt.timeOfDay(trip.arriveBy)}, '
                'sal a las ${Fmt.time(s.leaveAt)}',
                style: Theme.of(context).textTheme.titleMedium!
                    .copyWith(color: cs.onPrimaryContainer),
              ),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: () => context.push(
                    RouteQuery(
                      origin: trip.from,
                      destination: trip.to,
                      departAt: s.leaveAt,
                      sort: trip.criterion,
                    ).location(),
                  ),
                  child: const Text('Ver ruta'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _NearbyStops extends ConsumerWidget {
  const _NearbyStops();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final net = ref.watch(transitNetworkProvider);
    if (net.isLoading && !net.hasValue) {
      return const SkeletonList(count: 3, label: 'Cargando paradas cercanas');
    }
    final stops = ref.watch(nearbyStopsProvider);
    if (stops == null) return const SizedBox.shrink();
    if (stops.isEmpty) {
      return const Padding(
        padding: EdgeInsets.symmetric(
          horizontal: AppSpacing.gutter,
          vertical: AppSpacing.sm,
        ),
        child: Text('No hay paradas cerca. Busca un destino o mueve el mapa.'),
      );
    }
    return Column(
      children: [
        for (final s in stops)
          ListTile(
            leading: const Icon(Icons.place_outlined),
            title: Text(s.stop.name),
            subtitle: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                NumText(
                  [
                    '${Fmt.walkMinutes(s.meters * 1.3)} min a pie',
                    if (s.lines.length > 3) '${s.lines.length} líneas',
                  ].join(' · '),
                ),
                if (s.lines.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Wrap(
                    spacing: 4,
                    runSpacing: 4,
                    children: [
                      for (final l in s.lines.take(3)) ModeBadge.line(l),
                    ],
                  ),
                ],
              ],
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => showStopSheet(context, s.stop),
          ),
      ],
    );
  }
}

class _NearbyReports extends ConsumerWidget {
  const _NearbyReports();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final reports = ref.watch(focusReportsProvider);
    final network = ref.watch(transitNetworkProvider).value;
    return reports.when(
      data: (list) => list.isEmpty
          ? const Padding(
              padding: EdgeInsets.symmetric(
                horizontal: AppSpacing.gutter,
                vertical: AppSpacing.sm,
              ),
              child: NumText('Sin reportes cerca en los últimos 30 minutos.'),
            )
          : Column(
              children: [
                for (final r in list.take(5))
                  ReportTile(
                    report: r,
                    lineName: network?.lineById[r.lineId]?.badgeLabel,
                  ),
              ],
            ),
      loading: () => const SkeletonList(count: 2),
      error: (_, _) => const Padding(
        padding: EdgeInsets.all(AppSpacing.gutter),
        child: Text('Reportes en vivo no disponibles.'),
      ),
    );
  }
}

class _MapHelp extends StatelessWidget {
  const _MapHelp();

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.gutter,
        AppSpacing.lg,
        AppSpacing.gutter,
        0,
      ),
      child: Text(
        'Toca el botón de ubicación para centrarte y seguirte; arrastra el '
        'mapa para soltarlo. Gira con dos dedos y toca la brújula para '
        'volver al norte. Mantén presionado para elegir un punto.',
        style: Theme.of(context).textTheme.bodySmall!
            .copyWith(color: cs.onSurfaceVariant),
      ),
    );
  }
}

/// Long-press point actions (Google Maps "dropped pin"): distance from
/// you, nearest stop, and the two trip actions; coordinates can be copied.
class _PointSheet extends ConsumerWidget {
  const _PointSheet({required this.point});

  final LatLng point;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tt = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final place = Place.point(point);
    final inside = QuitoGeo.contains(point);
    final me = ref.watch(locationControllerProvider.select((s) => s.position));
    final index = ref.watch(stopIndexProvider);
    final nearest = index?.nearest(point, k: 1, maxRadiusMeters: 800);
    final stop = nearest == null || nearest.isEmpty ? null : nearest.first;
    final coords =
        '${point.latitude.toStringAsFixed(5)}, ${point.longitude.toStringAsFixed(5)}';
    final facts = <(IconData, String)>[
      if (me != null)
        (
          Icons.near_me_outlined,
          'A ${Fmt.distance(GeoUtils.haversine(me, point))} de ti',
        ),
      if (stop != null)
        (
          Icons.signpost_outlined,
          'Parada más cercana: ${stop.item.name} '
              '(${Fmt.walkMinutes(stop.distance * 1.3)} min a pie)',
        ),
    ];
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.gutter,
          0,
          AppSpacing.gutter,
          AppSpacing.lg,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Punto en el mapa', style: tt.headlineSmall),
            InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: () {
                Clipboard.setData(ClipboardData(text: coords));
                ref.read(hapticsProvider).selection();
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Coordenadas copiadas')),
                );
              },
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      coords,
                      style: tt.bodyMedium!.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Icon(
                      Icons.copy,
                      size: 16,
                      color: cs.onSurfaceVariant,
                      semanticLabel: 'Copiar coordenadas',
                    ),
                  ],
                ),
              ),
            ),
            for (final (icon, text) in facts)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(icon, size: 20, color: cs.primary),
                    const SizedBox(width: 8),
                    Expanded(child: NumText(text, style: tt.bodyMedium)),
                  ],
                ),
              ),
            if (!inside)
              Padding(
                padding: const EdgeInsets.only(top: AppSpacing.sm),
                child: Text(
                  'Este punto está fuera de la zona cubierta (Calderón – Guamaní).',
                  style: tt.bodyMedium,
                ),
              ),
            const SizedBox(height: AppSpacing.lg),
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.sm,
              children: [
                FilledButton.icon(
                  icon: const Icon(Icons.directions),
                  label: const Text('Ir aquí'),
                  onPressed: () {
                    ref.read(hapticsProvider).tap();
                    final router = GoRouter.of(context);
                    final target = prepareGoToPlace(ref, place);
                    Navigator.of(context).pop();
                    router.push(target);
                  },
                ),
                OutlinedButton.icon(
                  icon: const Icon(Icons.trip_origin),
                  label: const Text('Salir desde aquí'),
                  onPressed: () {
                    ref.read(hapticsProvider).tap();
                    final router = GoRouter.of(context);
                    final draft = ref.read(tripDraftProvider.notifier);
                    draft.reset(origin: place);
                    Navigator.of(context).pop();
                    router.push('/search');
                  },
                ),
                if (stop != null)
                  TextButton.icon(
                    icon: const Icon(Icons.signpost_outlined),
                    label: const Text('Ver parada'),
                    onPressed: () {
                      ref.read(hapticsProvider).tap();
                      Navigator.of(context).pop();
                      showStopSheet(context, stop.item);
                    },
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
