import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/geo/geo.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/app_tokens.dart';
import '../../../../core/widgets/widgets.dart';
import '../../../map/presentation/widgets/map_layers.dart';
import '../../../map/widgets/map_widgets.dart';
import '../../domain/routing.dart';

/// Style for a leg (walk or the ridden line's mode).
TransitModeStyle legStyle(BuildContext context, Leg leg) =>
    leg.type == LegType.walk
    ? TransitModeStyle.resolve(context, 'walk')
    : leg.line!.mode.style(context);

/// Map of an itinerary with Strava-like sequential drawing per leg.
/// [highlighted] dims the other legs to 40 % and moves the camera.
class ItineraryMap extends ConsumerStatefulWidget {
  const ItineraryMap({
    super.key,
    required this.itinerary,
    this.highlighted,
    this.bottomPadding = 0,
    this.animate = true,
    this.extraLayers = const [],
    this.controller,
    this.creditsCorner = Alignment.topRight,
    this.creditsMargin = const EdgeInsets.all(AppSpacing.md),
  });

  final Itinerary itinerary;
  final ValueListenable<int?>? highlighted;
  final double bottomPadding;
  final bool animate;
  final List<Widget> extraLayers;
  final MapController? controller;
  final Alignment creditsCorner;
  final EdgeInsets creditsMargin;

  @override
  ConsumerState<ItineraryMap> createState() => _ItineraryMapState();
}

class _ItineraryMapState extends ConsumerState<ItineraryMap> {
  late final MapController _map = widget.controller ?? MapController();
  Size _size = const Size(360, 400);
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    widget.highlighted?.addListener(_focus);
    WidgetsBinding.instance.addPostFrameCallback((_) => _ready = true);
  }

  @override
  void dispose() {
    widget.highlighted?.removeListener(_focus);
    if (widget.controller == null) _map.dispose();
    super.dispose();
  }

  void _focus() {
    final i = widget.highlighted?.value;
    final pts = i == null
        ? widget.itinerary.fullPath
        : widget.itinerary.legs[i].path;
    if (!_ready || pts.isEmpty) return;
    final f = fitPoints(
      pts,
      _size,
      padding: EdgeInsets.fromLTRB(32, 48, 32, widget.bottomPadding + 32),
    );
    try {
      _map.move(f.center, f.zoom);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final it = widget.itinerary;
    final casing = AppSemanticColors.of(context).mapCasing;
    final total = GeoUtils.polylineLength(it.fullPath)
        .clamp(1, double.infinity);
    var delay = Duration.zero;
    final layers = <Widget>[];
    for (var i = 0; i < it.legs.length; i++) {
      final leg = it.legs[i];
      final s = legStyle(context, leg);
      final share = GeoUtils.polylineLength(leg.path) / total;
      final dur = Duration(
        milliseconds: (AppDurations.routeDraw.inMilliseconds * share)
            .round()
            .clamp(AppDurations.routeStagger.inMilliseconds, 1200),
      );
      layers.add(
        widget.highlighted == null
            ? _leg(leg, s, casing, dur, delay, 1)
            : ValueListenableBuilder<int?>(
                valueListenable: widget.highlighted!,
                builder: (context, h, _) => _leg(
                  leg,
                  s,
                  casing,
                  dur,
                  delay,
                  h == null || h == i ? 1 : 0.4,
                ),
              ),
      );
      delay += dur + AppDurations.routeStagger;
    }
    final first = it.legs.isEmpty ? null : it.legs.first.from.position;
    final last = it.legs.isEmpty ? null : it.legs.last.to.position;
    return LayoutBuilder(
      builder: (context, c) {
        _size = c.biggest;
        final fit = fitPoints(
          it.fullPath,
          c.biggest,
          padding: EdgeInsets.fromLTRB(32, 48, 32, widget.bottomPadding + 32),
        );
        return AppMap(
          controller: _map,
          initialCenter: fit.center,
          initialZoom: fit.zoom,
          creditsCorner: widget.creditsCorner,
          creditsMargin: widget.creditsMargin,
          onPositionChanged: (_, _) => _ready = true,
          children: [
            ...layers,
            if (first != null) PinLayer(point: first, origin: true),
            if (last != null) PinLayer(point: last),
            ...widget.extraLayers,
          ],
        );
      },
    );
  }

  Widget _leg(
    Leg leg,
    TransitModeStyle s,
    Color casing,
    Duration dur,
    Duration delay,
    double opacity,
  ) {
    if (leg.path.length < 2) return const SizedBox.shrink();
    if (!widget.animate) {
      return PolylineLayer(
        polylines: [
          Polyline(
            points: smoothShape(leg.path),
            color: s.color.withValues(alpha: opacity),
            strokeWidth: s.strokeWidth,
            borderStrokeWidth: s.dotted ? 0 : 2,
            borderColor: casing.withValues(alpha: opacity),
            pattern: patternFor(s),
          ),
        ],
      );
    }
    return AnimatedRoutePolyline(
      points: smoothShape(leg.path),
      color: s.color.withValues(alpha: opacity),
      outlineColor: casing.withValues(alpha: opacity),
      strokeWidth: s.strokeWidth,
      dotted: s.dotted,
      glow: !s.dotted && opacity == 1,
      duration: dur,
      delay: delay,
      curve: AppCurves.routeDraw,
    );
  }
}
