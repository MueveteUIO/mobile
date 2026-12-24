import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show ValueListenable;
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
import '../../live/application/live.dart';
import '../../live/presentation/line_status_view.dart';
import '../../planner/application/habits.dart';
import '../../planner/application/recurring_trips.dart';
import '../../planner/application/saved_places.dart';
import '../../reports/application/reports_controller.dart';
import '../../reports/presentation/report_widgets.dart';
import '../../routing/application/places.dart';
import '../../routing/application/point_names.dart';
import '../../routing/application/route_query.dart';
import '../../routing/application/way_back.dart';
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
    _compass.stop(this);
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
    final map = _vector
        ? HomeVectorMap(
            controller: _vec,
            initialCenter: ref.read(mapFocusProvider),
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
            extraCredits: [if (live) MapSource.tomTom],
            creditsMargin: creditsMargin,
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
              child: _MapControls(
                mode: _mode,
                rotation: _rotation,
                onLocate: _locate,
                onNorth: _resetNorth,
                onReport: _report,
              ),
            ),
          ],
          sheetChildren: [
            _SearchPill(
              onTap: () {
                ref.read(hapticsProvider).tap();
                context.push('/search');
              },
            ),
            const _QuickPlaces(),
            const _NetworkStatus(),
            const _TripGreeting(),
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
            const _NearbyReports(),
            const _NearbyStops(),
          ],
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

/// The one question of the map, at thumb height.
class _SearchPill extends StatelessWidget {
  const _SearchPill({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.gutter),
      child: Semantics(
        button: true,
        label: 'Buscar destino. ¿A dónde vas?',
        excludeSemantics: true,
        onTap: onTap,
        child: Material(
          color: cs.surfaceContainerLowest,
          shape: RoundedRectangleBorder(
            borderRadius: AppRadii.card,
            side: BorderSide(color: cs.outlineVariant),
          ),
          child: InkWell(
            borderRadius: AppRadii.card,
            onTap: onTap,
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                minHeight: AppSizes.searchBarHeight,
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.lg,
                  vertical: AppSpacing.sm,
                ),
                child: Row(
                  children: [
                    Icon(Icons.search, color: cs.primary),
                    const SizedBox(width: AppSpacing.md),
                    Expanded(
                      child: Text(
                        '¿A dónde vas?',
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Prepares navigation to [destination]: straight to results from where the
/// rider is when the app may know it, otherwise to the search screen with
/// the destination pre-filled. Returns the location to push.
String prepareGoToPlace(WidgetRef ref, Place destination) {
  final loc = ref.read(locationControllerProvider);
  ref.read(recentPlacesProvider.notifier).add(destination);
  ref.read(habitsProvider.notifier).goesTo(destination);
  if (loc.granted) {
    return RouteQuery(
      origin: Place.current(loc.position ?? QuitoGeo.center),
      destination: destination,
    ).location();
  }
  ref.read(tripDraftProvider.notifier).reset(destination: destination);
  return '/search';
}

/// Where the phone is, to the block: what depends on it is the same a few steps
/// away.
final _blockProvider = locationControllerProvider.select((s) {
  final p = s.position;
  return p == null
      ? null
      : LatLng(
          (p.latitude * 500).round() / 500,
          (p.longitude * 500).round() / 500,
        );
});

/// One tap to where this rider goes: saved places first, then the last
/// searches. Only the place they usually go to at this hour jumps ahead; the
/// rest stay where the thumb knows them. Nothing at all until there is
/// something to show.
class _QuickPlaces extends ConsumerWidget {
  const _QuickPlaces();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final saved = ref.watch(savedPlacesProvider);
    final recent = ref.watch(recentPlacesProvider);
    final cs = Theme.of(context).colorScheme;
    final shown = <(IconData, String, Place)>[
      for (final p in saved) (p.kind.icon, p.label, p.asPlace),
      for (final p in recent)
        if (!saved.any((s) => s.place.name == p.name))
          (Icons.history, p.name, p),
    ];
    final next = ref
        .watch(habitsProvider)
        .next(ref.watch(screenTimeProvider), here: ref.watch(_blockProvider));
    if (next != null) {
      final i = shown.indexWhere((s) => Habits.near(s.$3, next));
      shown.insert(
        0,
        i < 0 ? (Icons.history, next.name, next) : shown.removeAt(i),
      );
    }
    if (shown.isEmpty) return const SizedBox.shrink();
    // Wider with larger text, and still room to see that another follows.
    final widest = (180 * textGrowth(context, 15)).clamp(180, 240);
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.gutter,
        AppSpacing.sm,
        AppSpacing.gutter,
        0,
      ),
      child: Row(
        children: [
          for (final (icon, label, place) in shown.take(5))
            Padding(
              padding: const EdgeInsets.only(right: AppSpacing.sm),
              child: ActionChip(
                avatar: Icon(icon, color: cs.primary),
                label: ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: widest.toDouble()),
                  child: NumText(
                    label == place.name ? place.brief : label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                tooltip: 'Ir a $label',
                onPressed: () {
                  ref.read(hapticsProvider).tap();
                  context.push(prepareGoToPlace(ref, place));
                },
              ),
            ),
        ],
      ),
    );
  }
}

/// Everything that floats over the map: what is happening (left) and the map
/// itself (right, one piece). They ride on the sheet, at thumb height.
class _MapControls extends ConsumerWidget {
  const _MapControls({
    required this.mode,
    required this.rotation,
    required this.onLocate,
    required this.onNorth,
    required this.onReport,
  });

  final ValueListenable<CameraMode> mode;
  final ValueListenable<double> rotation;
  final VoidCallback onLocate;
  final VoidCallback onNorth;
  final VoidCallback onReport;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sheet = MapSheetOverlay.heightOf(context);
    final cs = Theme.of(context).colorScheme;
    // White over the day map; over the night map a lighter andesite, or the
    // buttons would sink into it.
    final face = cs.brightness == Brightness.dark
        ? cs.surfaceContainerHigh
        : cs.surfaceContainerLowest;
    return LayoutBuilder(
      builder: (context, c) => Offstage(
        offstage: sheet > c.maxHeight * 0.6,
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            AppSpacing.gutter,
            0,
            AppSpacing.gutter,
            sheet + AppSpacing.md,
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              // Shrinks before it would push the map controls off a small
              // phone with very large text.
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.bottomLeft,
                  child: FloatingActionButton.extended(
                    heroTag: 'report',
                    tooltip: 'Reportar lo que pasa con tu bus',
                    elevation: AppElevation.level2,
                    onPressed: onReport,
                    // Same white as the map controls; only the mark is red, so
                    // the search stays first.
                    backgroundColor: face,
                    foregroundColor: cs.onSurface,
                    icon: Icon(Icons.campaign, color: cs.secondary),
                    label: const Text('Reportar'),
                  ),
                ),
              ),
              const SizedBox(width: AppSpacing.md),
              Material(
                color: face,
                elevation: AppElevation.level2,
                shadowColor: cs.shadow.withValues(alpha: 0.3),
                borderRadius: AppRadii.card,
                clipBehavior: Clip.antiAlias,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ValueListenableBuilder(
                      valueListenable: rotation,
                      builder: (context, r, _) =>
                          _NorthButton(rotation: r, onPressed: onNorth),
                    ),
                    IconButton(
                      constraints: _control,
                      icon: const Icon(Icons.layers_outlined),
                      color: cs.onSurface,
                      tooltip: 'Capas y tipo de mapa',
                      onPressed: () {
                        ref.read(hapticsProvider).tap();
                        showLayersSheet(context);
                      },
                    ),
                    ValueListenableBuilder(
                      valueListenable: mode,
                      builder: (context, m, _) =>
                          _LocateButton(mode: m, onPressed: onLocate),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

const _control = BoxConstraints.tightFor(
  width: AppSizes.minTouchTarget + 4,
  height: AppSizes.minTouchTarget + 4,
);

/// Only while the map is turned; the red tip points north.
class _NorthButton extends StatelessWidget {
  const _NorthButton({required this.rotation, required this.onPressed});

  final double rotation;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final r = rotation % 360;
    if (r <= 1.5 || r >= 358.5) return const SizedBox.shrink();
    final cs = Theme.of(context).colorScheme;
    return IconButton(
      constraints: _control,
      tooltip: 'Orientar el mapa al norte',
      onPressed: onPressed,
      icon: Transform.rotate(
        angle: rotation * math.pi / 180,
        child: CustomPaint(
          size: const Size(12, 24),
          painter: _NeedlePainter(north: cs.secondary, south: cs.outline),
        ),
      ),
    );
  }
}

class _LocateButton extends ConsumerWidget {
  const _LocateButton({required this.mode, required this.onPressed});

  final CameraMode mode;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final loc = ref.watch(locationControllerProvider);
    final cs = Theme.of(context).colorScheme;
    // Gray crosshair = not centered, blue = following you, compass = the map
    // turns with you, slashed = no permission / GPS off. Icon and tooltip
    // change together (never color alone).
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
      LocationStatus.serviceDisabled => (
        Icons.location_disabled,
        cs.onSurfaceVariant,
        'Usar mi ubicación (está apagada)',
      ),
      _ => (
        Icons.location_disabled,
        cs.onSurfaceVariant,
        'Usar mi ubicación (permiso desactivado)',
      ),
    };
    return Stack(
      alignment: Alignment.center,
      children: [
        IconButton(
          constraints: _control,
          tooltip: tip,
          onPressed: onPressed,
          color: color,
          icon: AnimatedSwitcher(
            duration: AppMotion.of(context, AppDurations.fast),
            transitionBuilder: (child, a) =>
                ScaleTransition(scale: a, child: child),
            child: Icon(icon, key: ValueKey(icon)),
          ),
        ),
        if (loc.busy)
          IgnorePointer(
            child: SizedBox.square(
              dimension: 36,
              child: CircularProgressIndicator(
                strokeWidth: 2.5,
                color: cs.primary,
              ),
            ),
          ),
      ],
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
    final now = ref.watch(screenTimeProvider);
    RecurringTrip? soon;
    for (final t in trips) {
      final a = t.nextArrival(now);
      if (a != null && a.difference(now) < const Duration(hours: 3)) {
        soon = t;
        break;
      }
    }
    if (soon == null) return const _LastWayHome();
    final trip = soon;
    final s = ref.watch(departureSuggestionProvider(trip)).value;
    if (s == null) return const SizedBox.shrink();
    final late = !s.leaveAt.isAfter(now);
    return _LeaveCard(
      'Para llegar a ${trip.to.name} a las ${Fmt.timeOfDay(trip.arriveBy)}, '
      'sal ${late ? 'ya' : 'a las ${Fmt.time(s.leaveAt)}'}',
      RouteQuery(
        origin: trip.from,
        destination: trip.to,
        departAt: late ? null : s.leaveAt,
        sort: trip.criterion,
      ),
    );
  }
}

/// At night, away from home: until when there are buses back.
class _LastWayHome extends ConsumerWidget {
  const _LastWayHome();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = ref.watch(screenTimeProvider);
    final home = ref
        .watch(savedPlacesProvider)
        .where((p) => p.kind == SavedPlaceKind.home)
        .firstOrNull;
    final here = ref.watch(_blockProvider);
    if (home == null ||
        here == null ||
        (now.hour >= 4 && now.hour < 16) ||
        GeoUtils.haversine(here, home.place.position) < 1500) {
      return const SizedBox.shrink();
    }
    final last = ref
        .watch(
          lastDepartureProvider((
            from: here,
            to: home.place.position,
            day: serviceDay(now),
            maxTransfers: 2,
          )),
        )
        .value;
    if (last == null ||
        last.isBefore(now) ||
        last.difference(now) > const Duration(hours: 2)) {
      return const SizedBox.shrink();
    }
    return _LeaveCard(
      'Para volver a ${home.label}, sal antes de las ${Fmt.time(last)}',
      RouteQuery(origin: Place.current(here), destination: home.asPlace),
    );
  }
}

/// When to leave, and the way.
class _LeaveCard extends StatelessWidget {
  const _LeaveCard(this.message, this.route);

  final String message;
  final RouteQuery route;

  @override
  Widget build(BuildContext context) {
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
                message,
                style: Theme.of(context).textTheme.titleMedium!
                    .copyWith(color: cs.onPrimaryContainer),
              ),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: () => context.push(route.location()),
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
    final located = ref.watch(
      locationControllerProvider.select((s) => s.position != null),
    );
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
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(located ? 'Cerca de ti' : 'En esta zona'),
        for (final s in stops) _NearbyStop(s, walk: located),
      ],
    );
  }
}

class _NearbyStop extends StatelessWidget {
  const _NearbyStop(this.near, {required this.walk});

  final NearbyStop near;

  /// Whether the distance is from the rider and not from the map's center.
  final bool walk;

  /// Badges before "+N": two rows on a small phone.
  static const _shown = 4;

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final minutes = Fmt.minutes(near.walk.duration);
    final more = near.lines.length - _shown;
    return InkWell(
      onTap: () => showStopSheet(context, near.stop),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.gutter,
          vertical: AppSpacing.md,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: NumText(near.stop.name, style: tt.titleMedium)),
                if (walk) ...[
                  const SizedBox(width: AppSpacing.md),
                  Icon(
                    Icons.directions_walk,
                    size: 20,
                    color: cs.onSurfaceVariant,
                    semanticLabel: 'A pie',
                  ),
                  NumText('$minutes min', style: tt.titleMedium),
                ],
              ],
            ),
            if (near.lines.isNotEmpty) ...[
              const SizedBox(height: AppSpacing.sm),
              Wrap(
                spacing: AppSpacing.xs,
                runSpacing: AppSpacing.xs,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  for (final l in near.lines.take(_shown)) ModeBadge.line(l),
                  if (more > 0)
                    NumText(
                      '+$more',
                      style: tt.labelLarge!.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _NearbyReports extends ConsumerWidget {
  const _NearbyReports();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final reports = ref.watch(focusReportsProvider);
    final network = ref.watch(transitNetworkProvider).value;
    final list = reports.value ?? const <UserReport>[];
    final alerts = ref.watch(alertsProvider).value ?? const <ServiceAlert>[];
    if (list.isEmpty && alerts.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionHeader('Avisos'),
        for (final a in alerts.take(2)) AlertTile(a),
        for (final r in list.take(3))
          ReportTile(
            report: r,
            lineName: network?.lineById[r.lineId]?.badgeLabel,
          ),
      ],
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
    final place = ref.watch(pointNamesProvider)(point);
    final inside = QuitoGeo.contains(point);
    final me = ref.watch(locationControllerProvider.select((s) => s.position));
    final nearest = ref.watch(stopsOnFootProvider(point))?.firstOrNull;
    final coords =
        '${point.latitude.toStringAsFixed(5)}, ${point.longitude.toStringAsFixed(5)}';
    final facts = <(IconData, String, Stop?)>[
      // From another city it says nothing.
      if (me != null && QuitoGeo.contains(me))
        (
          Icons.near_me_outlined,
          'A ${Fmt.distance(GeoUtils.haversine(me, point))} de ti',
          null,
        ),
      if (nearest != null)
        (
          Icons.signpost_outlined,
          'Parada más cercana: ${nearest.stop.name} '
              '(${Fmt.minutes(nearest.walk.duration)} min a pie)',
          nearest.stop,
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
            NumText(place.name, style: tt.headlineSmall),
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
                    NumText(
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
            for (final (icon, text, stop) in facts)
              InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: stop == null
                    ? null
                    : () {
                        ref.read(hapticsProvider).tap();
                        Navigator.of(context).pop();
                        showStopSheet(context, stop);
                      },
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    minHeight: stop == null ? 0 : kMinInteractiveDimension,
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 3),
                    child: Row(
                      children: [
                        Icon(icon, size: 20, color: cs.primary),
                        const SizedBox(width: 8),
                        Expanded(child: NumText(text, style: tt.bodyMedium)),
                        if (stop != null)
                          Icon(
                            Icons.chevron_right,
                            size: 20,
                            color: cs.onSurfaceVariant,
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            if (!inside)
              Padding(
                padding: const EdgeInsets.only(top: AppSpacing.sm),
                child: Text(
                  'Este punto está fuera del área que cubre MuéveteUIO.',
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
                if (inside)
                  TextButton.icon(
                    icon: const Icon(Icons.travel_explore),
                    label: const Text('Hasta dónde llego'),
                    onPressed: () {
                      ref.read(hapticsProvider).tap();
                      final router = GoRouter.of(context);
                      Navigator.of(context).pop();
                      router.push(RouteQuery.reach(place));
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
