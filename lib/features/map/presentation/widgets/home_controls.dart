import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/app_tokens.dart';
import '../../../../core/widgets/widgets.dart';
import '../../../profile/application/settings_controller.dart';
import '../../application/location_controller.dart';
import '../../application/map_state.dart';
import 'layers_sheet.dart';

/// Everything that floats over the map: what is happening (left) and the map
/// itself (right, one piece). They ride on the sheet, at thumb height.
class HomeControls extends ConsumerWidget {
  const HomeControls({
    super.key,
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
