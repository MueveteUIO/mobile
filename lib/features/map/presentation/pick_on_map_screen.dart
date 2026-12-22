import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';

import '../../../core/theme/app_tokens.dart';
import '../../../data/providers.dart';
import '../application/location_controller.dart';
import '../application/map_state.dart';
import 'widgets/map_layers.dart';

/// "Elegir en mapa": fixed center pin; pops with the chosen [LatLng].
/// Text search remains the alternative to dragging (WCAG 2.5.7).
class PickOnMapScreen extends ConsumerStatefulWidget {
  const PickOnMapScreen({super.key, this.title = 'Elegir en mapa'});

  final String title;

  @override
  ConsumerState<PickOnMapScreen> createState() => _PickOnMapScreenState();
}

class _PickOnMapScreenState extends ConsumerState<PickOnMapScreen> {
  final MapController _map = MapController();
  late LatLng _center =
      ref.read(locationControllerProvider).position ??
      ref.read(mapFocusProvider);

  @override
  void dispose() {
    _map.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: Text(widget.title)),
      body: Stack(
        children: [
          Positioned.fill(
            child: AppMap(
              controller: _map,
              initialCenter: _center,
              initialZoom: 15,
              onPositionChanged: (camera, _) => _center = camera.center,
              children: const [_PickLines()],
            ),
          ),
          IgnorePointer(
            child: Center(
              child: Padding(
                padding: const EdgeInsets.only(bottom: 40),
                child: Icon(
                  Icons.location_on,
                  size: 48,
                  color: cs.secondary,
                  semanticLabel: 'Punto elegido (centro del mapa)',
                ),
              ),
            ),
          ),
          Positioned(
            left: AppSpacing.gutter,
            right: AppSpacing.gutter,
            top: AppSpacing.md,
            child: Material(
              color: cs.surfaceContainerLowest,
              borderRadius: AppRadii.field,
              elevation: AppElevation.level2,
              child: const Padding(
                padding: EdgeInsets.all(AppSpacing.md),
                child: Text('Mueve el mapa para ubicar el punto'),
              ),
            ),
          ),
          Positioned(
            left: AppSpacing.gutter,
            right: AppSpacing.gutter,
            bottom: AppSpacing.xxxl,
            child: SafeArea(
              top: false,
              child: FilledButton.icon(
                onPressed: () => context.pop(_center),
                icon: const Icon(Icons.check),
                label: const Text('Confirmar este punto'),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _PickLines extends ConsumerWidget {
  const _PickLines();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lines = ref.watch(
      transitNetworkProvider.select((n) => n.value?.lines),
    );
    if (lines == null) return const SizedBox.shrink();
    return ModeLinesLayer(lines: lines, dim: true, busMinZoom: 14);
  }
}
