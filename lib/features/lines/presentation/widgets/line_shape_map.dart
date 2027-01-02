import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';

import '../../../../core/theme/app_tokens.dart';
import '../../../../core/widgets/widgets.dart';
import '../../../../data/models/models.dart';
import '../../../map/presentation/widgets/map_layers.dart';
import '../../../map/vector/route_vector_map.dart';
import '../../../map/vector/vector_map.dart';

/// What a line is called on top of its page and of its map.
class LineTitle extends StatelessWidget {
  const LineTitle(this.line, {super.key});

  final TransitLine line;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      // A bus's badge is its name: once is enough.
      if (line.badge == null)
        ModeBadge.line(line)
      else
        ModeIconCircle(style: line.mode.style(context), size: 32),
      const SizedBox(width: AppSpacing.sm),
      Expanded(
        child: Text(
          line.shortName,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ),
    ],
  );
}

/// Whether the way back of [line] is its way out reversed, for lack of
/// anything better. The Metro does come back on its own track; a bus may not.
bool guessedReturn(TransitLine line) =>
    !line.hasOwnReturn && line.mode != TransitMode.metro;

/// Which way the line is shown.
class LineWaySwitch extends StatelessWidget {
  const LineWaySwitch({
    super.key,
    required this.line,
    required this.network,
    required this.back,
    required this.onTurn,
  });

  final TransitLine line;
  final TransitNetwork network;
  final bool back;
  final ValueChanged<bool> onTurn;

  @override
  Widget build(BuildContext context) => SegmentedButton<bool>(
    segments: [
      for (final way in const [false, true])
        ButtonSegment(
          value: way,
          label: Text(
            'Hacia ${network.headingOf(line, back: way)}',
            textAlign: TextAlign.center,
          ),
        ),
    ],
    selected: {back},
    showSelectedIcon: false,
    onSelectionChanged: (s) => onTurn(s.first),
  );
}

/// The way of a line and its stops. Still, it is the picture on top of its
/// page, with only the ends named; [interactive], the map to look around in.
class LineShapeMap extends ConsumerWidget {
  const LineShapeMap({
    super.key,
    required this.line,
    required this.network,
    required this.back,
    this.interactive = false,
    this.padding = const EdgeInsets.all(28),
    this.covered = EdgeInsets.zero,
    this.rider,
    this.onTap,
    this.onStopTap,
  });

  final TransitLine line;
  final TransitNetwork network;
  final bool back;
  final bool interactive;
  final EdgeInsets padding;

  /// What is under the buttons laid over the map.
  final EdgeInsets covered;
  final LatLng? rider;
  final VoidCallback? onTap;
  final ValueChanged<Stop>? onStopTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final stops = network.stopsOf(line, back: back);
    final style = line.mode.style(context);
    final cs = Theme.of(context).colorScheme;
    final shape = line.shapeOf(back: back);
    final pts = shape.isNotEmpty ? shape : [for (final s in stops) s.position];
    // Stations are few and everyone knows the city by them.
    bool main(int i) =>
        i == 0 || i == stops.length - 1 || interactive && line.mode.isRapid;
    return Semantics(
      label: 'Mapa del recorrido de ${line.displayName}',
      child: ref.watch(vectorMapsProvider)
          ? RouteVectorMap(
              // Joined stops are not a surveyed route: dotted, never solid.
              parts: [
                RoutePart(
                  pts,
                  style.color,
                  walk: !line.hasExplicitShape,
                  // The page says which line it is; the map to look around
                  // in is all map.
                  line: interactive ? line : null,
                ),
              ],
              stops: [
                for (final (i, s) in stops.indexed)
                  RouteStop(
                    s.position,
                    style.color,
                    name: s.hasName && (interactive || main(i)) ? s.name : null,
                    main: main(i),
                  ),
              ],
              padding: padding,
              covered: covered,
              interactive: interactive,
              rider: rider,
              onTap: onTap,
              onStopTap: onStopTap == null ? null : (i) => onStopTap!(stops[i]),
            )
          : LayoutBuilder(
              builder: (context, c) {
                final fit = fitPoints(pts, c.biggest, padding: padding);
                return RepaintBoundary(
                  child: AppMap(
                    initialCenter: fit.center,
                    initialZoom: fit.zoom,
                    interactive: interactive,
                    children: [
                      ModeLinesLayer(
                        lines: [line],
                        highlightedLineId: line.id,
                        back: back,
                      ),
                      MarkerLayer(
                        markers: [
                          for (final s in stops)
                            Marker(
                              point: s.position,
                              width: 14,
                              height: 14,
                              child: GestureDetector(
                                onTap: onStopTap == null
                                    ? null
                                    : () => onStopTap!(s),
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: cs.surface,
                                    border: Border.all(
                                      color: style.color,
                                      width: 3,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                );
              },
            ),
    );
  }
}
