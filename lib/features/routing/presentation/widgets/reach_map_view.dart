import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';

import '../../../../core/theme/app_tokens.dart';
import '../../../../core/widgets/num_text.dart';
import '../../../map/presentation/widgets/map_layers.dart';
import '../../../map/vector/reach_vector_map.dart';
import '../../../map/vector/vector_map.dart';
import '../../application/reach_map.dart';
import '../../domain/routing.dart';

/// Map of how far one gets from [from]. A tap asks about a point.
class ReachMapView extends ConsumerWidget {
  const ReachMapView({
    super.key,
    required this.from,
    required this.reach,
    required this.onTap,
    this.picked,
    this.padding = EdgeInsets.zero,
  });

  final LatLng from;

  /// Null until it is known.
  final ReachMap? reach;
  final ValueChanged<LatLng> onTap;

  /// Point the rider asked about.
  final LatLng? picked;

  /// Space covered by other widgets.
  final EdgeInsets padding;

  static final _labels = [for (final s in ReachMap.steps) '${s.inMinutes} min'];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bands = reach?.bands ?? const <List<Area>>[];
    return Semantics(
      container: true,
      label:
          'Mapa de hasta dónde llegas en 15, 30, 45 y 60 minutos. '
          'La lista de abajo dice cuánto tardas a cada lugar.',
      child: ref.watch(vectorMapsProvider)
          ? ReachVectorMap(
              from: from,
              bands: bands,
              labels: _labels,
              picked: picked,
              padding: padding,
              onTap: onTap,
            )
          : _RasterReach(
              from: from,
              bands: bands,
              labels: _labels,
              picked: picked,
              padding: padding,
              onTap: onTap,
            ),
    );
  }
}

class _RasterReach extends StatefulWidget {
  const _RasterReach({
    required this.from,
    required this.bands,
    required this.labels,
    required this.picked,
    required this.padding,
    required this.onTap,
  });

  final LatLng from;
  final List<List<Area>> bands;
  final List<String> labels;
  final LatLng? picked;
  final EdgeInsets padding;
  final ValueChanged<LatLng> onTap;

  @override
  State<_RasterReach> createState() => _RasterReachState();
}

class _RasterReachState extends State<_RasterReach> {
  final _map = MapController();
  Size _size = Size.zero;
  bool _ready = false;
  LatLng? _framed;

  @override
  void didUpdateWidget(covariant _RasterReach old) {
    super.didUpdateWidget(old);
    // The camera belongs to the layout: it moves when this one is over.
    WidgetsBinding.instance.addPostFrameCallback((_) => _frame());
  }

  @override
  void dispose() {
    _map.dispose();
    super.dispose();
  }

  void _frame() {
    if (!mounted || !_ready) return;
    if (widget.bands.isEmpty || _framed == widget.from) return;
    _framed = widget.from;
    final f = fitPoints(
      [widget.from, for (final a in widget.bands.last) ...a.edge],
      _size,
      padding: widget.padding,
    );
    _map.move(f.center, f.zoom);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final style = Theme.of(context).textTheme.labelMedium!;
    return LayoutBuilder(
      builder: (context, c) {
        _size = c.biggest;
        return AppMap(
          controller: _map,
          initialCenter: widget.from,
          initialZoom: 12,
          creditsMargin: EdgeInsets.fromLTRB(
            AppSpacing.md,
            widget.padding.top + AppSpacing.sm,
            AppSpacing.md,
            0,
          ),
          onTap: (_, p) => widget.onTap(p),
          onMapReady: () {
            _ready = true;
            _frame();
          },
          children: [
            PolygonLayer(
              polygons: [
                for (final areas in widget.bands.reversed)
                  for (final a in areas)
                    Polygon(
                      points: a.edge,
                      holePointsList: a.holes,
                      color: cs.primary.withValues(alpha: 0.14),
                      borderColor: cs.primary,
                      borderStrokeWidth: 1.5,
                    ),
              ],
            ),
            MarkerLayer(
              markers: [
                for (final (i, at) in reachNames(
                  widget.from,
                  widget.bands,
                ).indexed)
                  if (at != null)
                    Marker(
                      point: at,
                      width: 80,
                      height: 24,
                      child: ExcludeSemantics(
                        child: Center(
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: cs.surfaceContainerLowest,
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                              ),
                              child: Text.rich(
                                Numerals.span(widget.labels[i], style),
                                maxLines: 1,
                                textScaler: TextScaler.noScaling,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
              ],
            ),
            PinLayer(point: widget.from, origin: true),
            if (widget.picked case final p?) PinLayer(point: p),
          ],
        );
      },
    );
  }
}
