import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';

import '../../../data/models/models.dart';

/// Tappable stop markers. Hidden below [minZoom] and culled to the visible
/// bounds for performance with ~1500 stops.
class StopMarkersLayer extends StatelessWidget {
  /// Creates the layer.
  const StopMarkersLayer({
    super.key,
    required this.stops,
    required this.color,
    this.selectedStopId,
    this.selectedColor,
    this.borderColor = Colors.white,
    this.colorForStop,
    this.onStopTap,
    this.size = 14,
    this.minZoom = 13.5,
    this.tapTargetSize = 48,
  });

  /// Stops to draw.
  final List<Stop> stops;

  /// Default fill color.
  final Color color;

  /// Selected stop id.
  final String? selectedStopId;

  /// Fill color of the selected stop (defaults to [color]).
  final Color? selectedColor;

  /// Border color.
  final Color borderColor;

  /// Per-stop color override (e.g. by mode).
  final Color Function(Stop stop)? colorForStop;

  /// Tap callback.
  final ValueChanged<Stop>? onStopTap;

  /// Visual dot diameter.
  final double size;

  /// Minimum zoom at which stops are drawn (the selected one is always drawn).
  final double minZoom;

  /// Accessible tap target (≥ 48 dp per WCAG / Material).
  final double tapTargetSize;

  @override
  Widget build(BuildContext context) {
    final camera = MapCamera.of(context);
    final bounds = camera.visibleBounds;
    final showAll = camera.zoom >= minZoom;
    final visible = [
      for (final s in stops)
        if ((showAll && bounds.contains(s.position)) || s.id == selectedStopId)
          s,
    ];
    return MarkerLayer(
      markers: [
        for (final s in visible)
          Marker(
            point: s.position,
            width: tapTargetSize,
            height: tapTargetSize,
            child: _StopDot(
              stop: s,
              selected: s.id == selectedStopId,
              color: s.id == selectedStopId
                  ? (selectedColor ?? color)
                  : (colorForStop?.call(s) ?? color),
              borderColor: borderColor,
              size: s.id == selectedStopId ? size * 1.5 : size,
              onTap: onStopTap == null ? null : () => onStopTap!(s),
            ),
          ),
      ],
    );
  }
}

class _StopDot extends StatelessWidget {
  const _StopDot({
    required this.stop,
    required this.selected,
    required this.color,
    required this.borderColor,
    required this.size,
    this.onTap,
  });

  final Stop stop;
  final bool selected;
  final Color color;
  final Color borderColor;
  final double size;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: onTap != null,
      selected: selected,
      // Some OSM stops are already named "Parada en …".
      label: stop.name.toLowerCase().startsWith('parada')
          ? stop.name
          : 'Parada ${stop.name}',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Center(
          child: Container(
            width: size,
            height: size,
            decoration: BoxDecoration(
              color: color,
              shape: BoxShape.circle,
              border: Border.all(color: borderColor, width: selected ? 3 : 2),
              boxShadow: const [
                BoxShadow(blurRadius: 3, color: Color(0x55000000)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
