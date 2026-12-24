import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';

import '../../../../core/clock.dart';
import '../../../../core/geo/geo.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/app_tokens.dart';
import '../../../../core/widgets/widgets.dart';
import '../../../../data/providers.dart';
import '../../../profile/application/settings_controller.dart';
import '../../application/compass.dart';
import '../../application/location_controller.dart';
import '../../application/map_layers.dart';
import '../../widgets/map_widgets.dart';

/// Basemap for the chosen map type and the theme brightness.
UioTileStyle tileStyleFor(BuildContext context, MapBaseType base) =>
    base.tileStyle(Theme.of(context).brightness);

/// flutter_map stroke pattern for a mode style.
StrokePattern patternFor(TransitModeStyle s) {
  if (s.dotted) return const StrokePattern.dotted();
  final dash = s.dashPattern;
  // flutter_map needs an even number of positive segments.
  if (dash != null &&
      dash.isNotEmpty &&
      dash.length.isEven &&
      dash.every((d) => d.isFinite && d > 0)) {
    return StrokePattern.dashed(segments: dash);
  }
  return const StrokePattern.solid();
}

/// Center and zoom that fit [points] into [size] minus [padding].
({LatLng center, double zoom}) fitPoints(
  List<LatLng> points,
  Size size, {
  EdgeInsets padding = const EdgeInsets.all(32),
  double maxZoom = 16,
}) {
  if (points.isEmpty) return (center: QuitoGeo.center, zoom: 13);
  var minLat = points.first.latitude, maxLat = minLat;
  var minLng = points.first.longitude, maxLng = minLng;
  for (final p in points) {
    minLat = math.min(minLat, p.latitude);
    maxLat = math.max(maxLat, p.latitude);
    minLng = math.min(minLng, p.longitude);
    maxLng = math.max(maxLng, p.longitude);
  }
  final w = math.max(64.0, size.width - padding.horizontal);
  final h = math.max(64.0, size.height - padding.vertical);
  double z(double span, double px) =>
      span <= 1e-6 ? maxZoom : math.log(px * 360 / (256 * span)) / math.ln2;
  final zoom = math
      .min(maxZoom, math.min(z(maxLng - minLng, w), z(maxLat - minLat, h)))
      .clamp(10.0, maxZoom);
  // Shift the center so the padded area (e.g. a bottom sheet) is respected.
  final scale = 256 * math.pow(2, zoom) / 360; // px per degree
  final dx = (padding.left - padding.right) / 2 / scale;
  final dy = (padding.bottom - padding.top) / 2 / scale;
  return (
    center: LatLng((minLat + maxLat) / 2 - dy, (minLng + maxLng) / 2 - dx),
    zoom: zoom,
  );
}

final Expando<List<LatLng>> _smoothCache = Expando('smooth');

/// Rounds the corners of a route so it reads as flowing instead of jagged.
///
/// Only the last [radius] metres before a corner bend: the line never leaves
/// the street, however long the blocks are. Results are cached per shape.
List<LatLng> smoothShape(List<LatLng> pts, {double radius = 12}) {
  if (pts.length < 3) return pts;
  final cached = _smoothCache[pts];
  if (cached != null) return cached;
  final out = [pts.first];
  for (var i = 1; i < pts.length - 1; i++) {
    final corner = pts[i];
    final before = GeoUtils.haversine(corner, pts[i - 1]);
    final after = GeoUtils.haversine(corner, pts[i + 1]);
    if (before == 0 || after == 0) continue;
    // Two corners share the block between them.
    final a = GeoUtils.lerp(corner, pts[i - 1], math.min(radius / before, 0.5));
    final b = GeoUtils.lerp(corner, pts[i + 1], math.min(radius / after, 0.5));
    // Almost straight: nobody would see the curve.
    final bend = GeoUtils.haversine(corner, GeoUtils.lerp(a, b, 0.5));
    if (bend < 1) {
      out.add(corner);
      continue;
    }
    out.add(a);
    for (final t in const [1 / 3, 2 / 3]) {
      out.add(
        GeoUtils.lerp(
          GeoUtils.lerp(a, corner, t),
          GeoUtils.lerp(corner, b, t),
          t,
        ),
      );
    }
    out.add(b);
  }
  out.add(pts.last);
  _smoothCache[pts] = out;
  return out;
}

/// All lines drawn with **mode** colors and patterns (DESIGN.md › Shapes, map casing and patterns),
/// with casing. Highlighted line drawn on top; others dimmed.
///
/// Strava-style emphasis: the highlighted line gets a wide translucent halo
/// under a cased stroke, while context lines recede to thin, faded strokes.
class ModeLinesLayer extends StatelessWidget {
  const ModeLinesLayer({
    super.key,
    required this.lines,
    this.highlightedLineId,
    this.dim = false,
    this.busMinZoom,
    this.emphasized = const {},
    this.back = false,
  });

  final List<TransitLine> lines;
  final String? highlightedLineId;

  /// The highlighted line is seen on its way back.
  final bool back;

  /// Lines drawn at full color and weight over a faint network (home map:
  /// the lines that stop near you). Everything else recedes.
  final Set<String> emphasized;

  /// Draw everything at reduced opacity (home map context lines).
  final bool dim;

  /// When set, ordinary buses (urbano, interparroquial) are hidden below
  /// this zoom and drawn as thin, faded strokes above it. Quito has ~90 bus
  /// routes: the overview shows the rapid-transit skeleton (Metro, Trole,
  /// Ecovía, corridors) and the street-level detail appears on zoom-in.
  final double? busMinZoom;

  static bool _isBus(TransitLine l) =>
      l.mode == TransitMode.busUrbano || l.mode == TransitMode.interparroquial;

  @override
  Widget build(BuildContext context) {
    final casing = AppSemanticColors.of(context).mapCasing;
    final brightness = Theme.of(context).brightness;
    final polylines = <Polyline>[];
    Polyline build(TransitLine l, {required bool strong, bool back = false}) {
      final s = TransitModeStyle.of(l.mode.styleKey, brightness: brightness);
      final alpha = strong
          ? 1.0
          : (highlightedLineId != null
                ? 0.3
                : (emphasized.isNotEmpty ? 0.45 : 0.75));
      return Polyline(
        points: smoothShape(l.shapeOf(back: back)),
        color: s.color.withValues(alpha: alpha),
        strokeWidth: strong ? s.strokeWidth : math.max(3, s.strokeWidth - 2),
        borderStrokeWidth: strong ? 2 : 1,
        borderColor: casing.withValues(alpha: alpha),
        pattern: patternFor(s),
      );
    }

    Polyline halo(TransitLine l) {
      final s = TransitModeStyle.of(l.mode.styleKey, brightness: brightness);
      return Polyline(
        points: smoothShape(l.shapeOf(back: back)),
        color: s.color.withValues(alpha: 0.22),
        strokeWidth: s.strokeWidth + 12,
      );
    }

    final zoom = busMinZoom == null ? null : MapCamera.of(context).zoom;
    TransitLine? top;
    final strongOnes = <TransitLine>[];
    for (final l in lines) {
      if (l.shape.length < 2) continue;
      if (emphasized.contains(l.id) && l.id != highlightedLineId) {
        strongOnes.add(l);
        continue;
      }
      if (zoom != null && l.id != highlightedLineId && _isBus(l)) {
        if (zoom < busMinZoom!) continue;
        // Street buses are context: a hairline the eye can ignore.
        final st = TransitModeStyle.of(l.mode.styleKey, brightness: brightness);
        polylines.add(
          Polyline(
            points: smoothShape(l.shape),
            color: st.color.withValues(alpha: emphasized.isEmpty ? 0.35 : 0.25),
            strokeWidth: 1.5,
          ),
        );
        continue;
      }
      if (l.id == highlightedLineId) {
        top = l;
        continue;
      }
      polylines.add(build(l, strong: !dim && highlightedLineId == null));
    }
    for (final l in strongOnes) {
      polylines.add(build(l, strong: true));
      // The stop near the rider may be on the way back only.
      if (l.hasOwnReturn) polylines.add(build(l, strong: true, back: true));
    }
    if (top != null) {
      polylines
        ..add(halo(top))
        ..add(build(top, strong: true, back: back));
    }
    return PolylineLayer(polylines: polylines);
  }
}

/// Google-Maps-style blue dot: accuracy circle in meters, a soft pulse
/// (static with reduced motion), and a heading cone (GPS course while
/// moving, compass otherwise).
///
/// Between fixes the dot **glides** to the new position instead of
/// teleporting, and a position with no live fix for 30 s turns grey: the
/// map never pretends to know where the rider is.
class UserLocationLayer extends ConsumerWidget {
  const UserLocationLayer({super.key, this.simulated, this.snapped});

  /// Simulated position (trip mode without GPS).
  final LatLng? simulated;

  /// Live position snapped onto the route (trip mode). Keeps accuracy,
  /// heading and staleness of the real fix.
  final LatLng? snapped;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final loc = ref.watch(locationControllerProvider);
    final live = simulated == null;
    final pos = simulated ?? snapped ?? loc.position;
    if (pos == null) return const SizedBox.shrink();
    return _AnimatedUserDot(
      target: pos,
      accuracy: live && snapped == null ? loc.accuracy : null,
      heading: live ? ref.watch(riderHeadingProvider) : null,
      moving: live && loc.heading != null,
      fixAt: live ? loc.fixAt : null,
    );
  }
}

class _AnimatedUserDot extends ConsumerStatefulWidget {
  const _AnimatedUserDot({
    required this.target,
    this.accuracy,
    this.heading,
    this.moving = false,
    this.fixAt,
  });

  final LatLng target;
  final double? accuracy;
  final double? heading;
  final bool moving;
  final DateTime? fixAt;

  @override
  ConsumerState<_AnimatedUserDot> createState() => _AnimatedUserDotState();
}

class _AnimatedUserDotState extends ConsumerState<_AnimatedUserDot>
    with SingleTickerProviderStateMixin {
  // A bit shorter than the ~1 s between fixes, so the dot rests a moment
  // instead of arriving late to every fix.
  late final AnimationController _glide = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 850),
  );
  late LatLng _from = widget.target;
  late LatLng _to = widget.target;
  Timer? _staleTimer;

  DateTime get _now => ref.read(clockProvider)();

  LatLng get _shown =>
      GeoUtils.lerp(_from, _to, Curves.easeOut.transform(_glide.value));

  @override
  void initState() {
    super.initState();
    _scheduleStale();
  }

  @override
  void didUpdateWidget(covariant _AnimatedUserDot old) {
    super.didUpdateWidget(old);
    if (widget.fixAt != old.fixAt) _scheduleStale();
    if (widget.target == _to) return;
    final from = _shown;
    _to = widget.target;
    // A long jump (first fix after a tunnel) or reduced motion: no glide
    // across the city.
    if (AppMotion.reduced(context) || GeoUtils.haversine(from, _to) > 300) {
      _from = _to;
      _glide.value = 1;
      return;
    }
    _from = from;
    _glide.forward(from: 0);
  }

  /// Rebuilds once when the fix goes stale (nothing else would).
  void _scheduleStale() {
    _staleTimer?.cancel();
    final at = widget.fixAt;
    if (at == null) return;
    final left = at.add(LocationState.staleAfter).difference(_now);
    if (left.isNegative) return;
    _staleTimer = Timer(left + const Duration(milliseconds: 50), () {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _staleTimer?.cancel();
    _glide.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final at = widget.fixAt;
    final stale = at != null && _now.difference(at) > LocationState.staleAfter;
    final color = stale ? cs.outline : cs.primary;
    final accuracy = widget.accuracy;
    final heading = stale ? null : widget.heading;
    return AnimatedBuilder(
      animation: _glide,
      builder: (context, _) {
        final pos = _shown;
        return Stack(
          children: [
            if (accuracy != null && accuracy > 12 && accuracy < 800)
              CircleLayer(
                circles: [
                  CircleMarker(
                    point: pos,
                    radius: accuracy,
                    useRadiusInMeter: true,
                    color: color.withValues(alpha: 0.10),
                    borderColor: color.withValues(alpha: 0.35),
                    borderStrokeWidth: 1,
                  ),
                ],
              ),
            MarkerLayer(
              markers: [
                Marker(
                  point: pos,
                  width: 72,
                  height: 72,
                  child: Semantics(
                    label: stale
                        ? 'Tu última ubicación conocida'
                        : widget.moving
                        ? 'Tu ubicación, en movimiento'
                        : 'Tu ubicación',
                    child: _BlueDot(
                      color: color,
                      ring: cs.surfaceContainerLowest,
                      // Markers rotate with the map (rotate: false), so
                      // the heading from north is drawn as-is.
                      heading: heading,
                      pulse: !stale,
                    ),
                  ),
                ),
              ],
            ),
          ],
        );
      },
    );
  }
}

class _BlueDot extends StatefulWidget {
  const _BlueDot({
    required this.color,
    required this.ring,
    this.heading,
    this.pulse = true,
  });

  final Color color;
  final Color ring;
  final double? heading;

  /// Off for a stale dot: a pulse says "live".
  final bool pulse;

  @override
  State<_BlueDot> createState() => _BlueDotState();
}

class _BlueDotState extends State<_BlueDot>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2200),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncPulse();
  }

  @override
  void didUpdateWidget(covariant _BlueDot old) {
    super.didUpdateWidget(old);
    if (old.pulse != widget.pulse) _syncPulse();
  }

  void _syncPulse() {
    if (AppMotion.reduced(context) || !widget.pulse) {
      _pulse.stop();
    } else if (!_pulse.isAnimating) {
      _pulse.repeat();
    }
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _pulse,
      builder: (context, _) => CustomPaint(
        painter: _BlueDotPainter(
          t: !widget.pulse
              ? 1
              : AppMotion.reduced(context)
              ? 0.35
              : _pulse.value,
          color: widget.color,
          ring: widget.ring,
          heading: widget.heading,
        ),
      ),
    );
  }
}

class _BlueDotPainter extends CustomPainter {
  _BlueDotPainter({
    required this.t,
    required this.color,
    required this.ring,
    this.heading,
  });

  final double t;
  final Color color;
  final Color ring;
  final double? heading;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    if (heading != null) {
      final a = (heading! - 90) * math.pi / 180;
      const spread = 0.55;
      final beam = ui.Path()
        ..moveTo(c.dx, c.dy)
        ..arcTo(
          Rect.fromCircle(center: c, radius: 34),
          a - spread,
          spread * 2,
          false,
        )
        ..close();
      canvas.drawPath(
        beam,
        Paint()
          ..shader = RadialGradient(
            colors: [color.withValues(alpha: 0.45), color.withValues(alpha: 0)],
          ).createShader(Rect.fromCircle(center: c, radius: 34)),
      );
    }
    // Pulse: grows from the dot and fades out.
    final pr = 11 + 22 * t;
    canvas.drawCircle(
      c,
      pr,
      Paint()..color = color.withValues(alpha: 0.28 * (1 - t)),
    );
    canvas.drawCircle(
      c,
      11,
      Paint()
        ..color = Colors.black.withValues(alpha: 0.18)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2.5),
    );
    canvas.drawCircle(c, 10.5, Paint()..color = ring);
    canvas.drawCircle(c, 7.5, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_BlueDotPainter old) =>
      old.t != t || old.heading != heading || old.color != color;
}

/// A destination / origin pin.
class PinLayer extends StatelessWidget {
  const PinLayer({super.key, required this.point, this.origin = false});

  final LatLng point;
  final bool origin;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return MarkerLayer(
      markers: [
        Marker(
          point: point,
          width: 48,
          height: 48,
          alignment: origin ? Alignment.center : Alignment.topCenter,
          child: Semantics(
            label: origin ? 'Punto de partida' : 'Destino',
            child: origin
                ? Center(
                    child: Container(
                      width: 16,
                      height: 16,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: cs.surfaceContainerLowest,
                        border: Border.all(color: cs.primary, width: 4),
                      ),
                    ),
                  )
                : Icon(Icons.location_on, size: 40, color: cs.secondary),
          ),
        ),
      ],
    );
  }
}

/// Heat halos + individual 32 dp markers for live reports.
class ReportsOverlay extends ConsumerWidget {
  const ReportsOverlay({
    super.key,
    required this.reports,
    this.onTap,
    this.showMarkers = true,
  });

  final List<UserReport> reports;
  final ValueChanged<UserReport>? onTap;
  final bool showMarkers;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = ref.watch(clockProvider)();
    final cs = Theme.of(context).colorScheme;
    final heat = AppSemanticColors.of(context).heat;
    final camera = MapCamera.of(context);
    return Stack(
      children: [
        ReportHeatLayer(reports: reports, now: now, colorForType: (_) => heat),
        if (showMarkers && camera.zoom >= 13)
          MarkerLayer(
            markers: [
              for (final r in reports.take(40))
                Marker(
                  point: r.position,
                  width: 48,
                  height: 48,
                  child: Builder(
                    builder: (context) {
                      final s = r.type.style(context);
                      return Semantics(
                        button: onTap != null,
                        label:
                            'Reporte: ${s.label}, ${Fmt.ago(r.createdAt, now)}',
                        excludeSemantics: true,
                        onTap: onTap == null ? null : () => onTap!(r),
                        child: GestureDetector(
                          onTap: onTap == null ? null : () => onTap!(r),
                          child: Center(
                            child: Container(
                              width: 32,
                              height: 32,
                              decoration: BoxDecoration(
                                color: cs.surfaceContainerLowest,
                                shape: BoxShape.circle,
                                border: Border.all(color: s.color, width: 2),
                              ),
                              child: Icon(s.icon, size: 18, color: s.color),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
            ],
          ),
      ],
    );
  }
}

/// [UioMap] honoring the tiles flag (tests) and theme.
class AppMap extends ConsumerWidget {
  const AppMap({
    super.key,
    this.controller,
    this.initialCenter = QuitoGeo.center,
    this.initialZoom = 13,
    this.children = const [],
    this.onLongPress,
    this.onTap,
    this.onPositionChanged,
    this.onMapReady,
    this.interactive = true,
    this.allowRotation = false,
    this.overlayLayers = const [],
    this.extraCredits = const [],
    this.creditsCorner = Alignment.topRight,
    this.creditsMargin = const EdgeInsets.all(AppSpacing.md),
  });

  final MapController? controller;
  final LatLng initialCenter;
  final double initialZoom;
  final List<Widget> children;
  final void Function(TapPosition, LatLng)? onLongPress;
  final void Function(TapPosition, LatLng)? onTap;
  final void Function(MapCamera camera, bool hasGesture)? onPositionChanged;
  final VoidCallback? onMapReady;
  final bool interactive;
  final bool allowRotation;
  final List<Widget> overlayLayers;
  final List<MapCredit> extraCredits;
  final Alignment creditsCorner;
  final EdgeInsets creditsMargin;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tiles = ref.watch(mapTilesEnabledProvider);
    final base = ref.watch(mapLayersProvider.select((l) => l.base));
    final cs = Theme.of(context).colorScheme;
    return ColoredBox(
      color: cs.surfaceContainer,
      child: UioMap(
        mapController: controller,
        initialCenter: initialCenter,
        initialZoom: initialZoom,
        tileStyle: tileStyleFor(context, base),
        allowRotation: allowRotation,
        overlayLayers: overlayLayers,
        extraCredits: extraCredits,
        creditsCorner: creditsCorner,
        creditsMargin: creditsMargin,
        showTiles: tiles,
        onLongPress: onLongPress,
        onTap: onTap,
        onPositionChanged: onPositionChanged,
        onMapReady: onMapReady,
        interactive: interactive,
        children: children,
      ),
    );
  }
}
