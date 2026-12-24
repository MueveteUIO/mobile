import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/theme/app_tokens.dart';
import '../../../../core/widgets/state_views.dart';
import '../../../profile/application/settings_controller.dart';
import '../../application/map_layers.dart';
import '../../traffic/traffic_model.dart';
import '../../widgets/uio_map.dart';

/// The "Capas" sheet: the two maps on top, map
/// details (traffic, transit lines, stops, reports) as toggle tiles below.
/// Every change applies immediately with a selection haptic.
Future<void> showLayersSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    useSafeArea: true,
    isScrollControlled: true,
    builder: (_) => const _LayersSheet(),
  );
}

class _LayersSheet extends ConsumerWidget {
  const _LayersSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final layers = ref.watch(mapLayersProvider);
    final ctl = ref.read(mapLayersProvider.notifier);
    final haptics = ref.read(hapticsProvider);
    void toggle(void Function(bool) set, bool v) {
      haptics.selection();
      set(v);
    }

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.gutter,
        0,
        AppSpacing.gutter,
        AppSpacing.xl,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SectionHeader('Tipo de mapa', inset: false),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: AppSpacing.sm,
            children: [
              for (final b in MapBaseType.values)
                Expanded(
                  child: _MapTypeTile(
                    type: b,
                    selected: layers.base == b,
                    onTap: () {
                      haptics.selection();
                      ctl.setBase(b);
                    },
                  ),
                ),
            ],
          ),
          const SizedBox(height: AppSpacing.xl),
          const SectionHeader('Detalles del mapa', inset: false),
          LayoutBuilder(
            builder: (context, c) {
              final w = (c.maxWidth - AppSpacing.sm) / 2;
              return Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.sm,
                children: [
                  _DetailTile(
                    width: w,
                    icon: Icons.traffic_outlined,
                    label: 'Tráfico',
                    caption: liveTrafficAvailable ? 'En vivo' : 'Estimado',
                    value: layers.traffic,
                    onChanged: (v) => toggle(ctl.setTraffic, v),
                  ),
                  _DetailTile(
                    width: w,
                    icon: Icons.route_outlined,
                    label: 'Líneas',
                    value: layers.lines,
                    onChanged: (v) => toggle(ctl.setLines, v),
                  ),
                  _DetailTile(
                    width: w,
                    icon: Icons.signpost_outlined,
                    label: 'Paradas',
                    value: layers.stops,
                    onChanged: (v) => toggle(ctl.setStops, v),
                  ),
                  _DetailTile(
                    width: w,
                    icon: Icons.campaign_outlined,
                    label: 'Reportes',
                    value: layers.reports,
                    onChanged: (v) => toggle(ctl.setReports, v),
                  ),
                ],
              );
            },
          ),
          const SizedBox(height: AppSpacing.sm),
          const _ReachTile(),
        ],
      ),
    );
  }
}

class _MapTypeTile extends StatelessWidget {
  const _MapTypeTile({
    required this.type,
    required this.selected,
    required this.onTap,
  });

  final MapBaseType type;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      selected: selected,
      label: 'Mapa ${type.label}',
      excludeSemantics: true,
      onTap: onTap,
      child: InkWell(
        onTap: onTap,
        borderRadius: AppRadii.card,
        child: Column(
          children: [
            AnimatedContainer(
              duration: AppMotion.of(context, AppDurations.fast),
              height: 84,
              // Over the picture: the edge of a photo never shows by the line.
              foregroundDecoration: BoxDecoration(
                borderRadius: AppRadii.field,
                border: Border.all(
                  color: selected ? cs.primary : cs.outlineVariant,
                  width: selected ? 3 : 1,
                ),
              ),
              child: ClipRRect(
                borderRadius: AppRadii.field,
                child: SizedBox.expand(child: _MapTypePicture(type)),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              type.label,
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.labelMedium!.copyWith(
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                color: selected ? cs.primary : cs.onSurface,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The centre of Quito, around El Ejido, as each map shows it: ours is a
/// picture that comes with the app; the photo, two tiles of the real one.
class _MapTypePicture extends ConsumerWidget {
  const _MapTypePicture(this.type);

  final MapBaseType type;

  static const _zoom = 15, _y = 16403, _xs = [9238, 9239];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (type == MapBaseType.predeterminado) {
      final dark = Theme.of(context).brightness == Brightness.dark;
      return Image.asset(
        'assets/muestras/mapa-${dark ? 'noche' : 'dia'}.webp',
        fit: BoxFit.cover,
      );
    }
    final cs = Theme.of(context).colorScheme;
    final placeholder = ColoredBox(
      color: cs.surfaceContainerHighest,
      child: Center(child: Icon(type.icon, color: cs.onSurfaceVariant)),
    );
    if (!ref.watch(mapTilesEnabledProvider)) return placeholder;
    String url(int x) => UioTileStyle.satellite.urlTemplate
        .replaceAll('{z}', '$_zoom')
        .replaceAll('{x}', '$x')
        .replaceAll('{y}', '$_y');
    return FittedBox(
      fit: BoxFit.cover,
      clipBehavior: Clip.hardEdge,
      child: Row(
        children: [
          for (final x in _xs)
            SizedBox.square(
              dimension: 128,
              child: Image.network(
                url(x),
                headers: const {'User-Agent': UioMap.userAgentPackageName},
                errorBuilder: (_, _, _) => placeholder,
                frameBuilder: (context, child, frame, sync) =>
                    frame == null && !sync ? placeholder : child,
              ),
            ),
        ],
      ),
    );
  }
}

/// Opens the map of how far one gets from where the rider is.
class _ReachTile extends ConsumerWidget {
  const _ReachTile();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cs = Theme.of(context).colorScheme;
    return ListTile(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      tileColor: cs.surfaceContainerHigh,
      minTileHeight: 64,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12),
      horizontalTitleGap: 10,
      leading: Icon(Icons.travel_explore, color: cs.onSurface),
      title: const Text('Hasta dónde llego'),
      subtitle: const Text('En bus y a pie, en una hora'),
      trailing: const Icon(Icons.chevron_right),
      onTap: () {
        ref.read(hapticsProvider).tap();
        final router = GoRouter.of(context);
        Navigator.of(context).pop();
        router.push('/reach');
      },
    );
  }
}

class _DetailTile extends StatelessWidget {
  const _DetailTile({
    required this.width,
    required this.icon,
    required this.label,
    this.caption,
    required this.value,
    required this.onChanged,
  });

  final double width;
  final IconData icon;
  final String label;
  final String? caption;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final fg = value ? cs.onPrimaryContainer : cs.onSurface;
    return Semantics(
      toggled: value,
      button: true,
      label: [label, ?caption].join(', '),
      excludeSemantics: true,
      onTap: () => onChanged(!value),
      child: SizedBox(
        width: width,
        child: Material(
          color: value ? cs.primaryContainer : cs.surfaceContainerHigh,
          borderRadius: BorderRadius.circular(16),
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: () => onChanged(!value),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 64),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                child: Row(
                  children: [
                    Icon(value ? _filled(icon) : icon, color: fg),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            label,
                            style: tt.labelLarge!.copyWith(color: fg),
                          ),
                          if (caption case final caption?)
                            Text(
                              caption,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: tt.bodySmall!.copyWith(
                                color: value ? fg : cs.onSurfaceVariant,
                              ),
                            ),
                        ],
                      ),
                    ),
                    AnimatedSwitcher(
                      duration: AppMotion.of(context, AppDurations.fast),
                      child: value
                          ? Icon(
                              Icons.check_circle,
                              key: const ValueKey(1),
                              color: cs.primary,
                              size: 20,
                            )
                          : const SizedBox(key: ValueKey(0), width: 20),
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

  static IconData _filled(IconData i) => switch (i) {
    Icons.traffic_outlined => Icons.traffic,
    Icons.route_outlined => Icons.route,
    Icons.signpost_outlined => Icons.signpost,
    Icons.campaign_outlined => Icons.campaign,
    _ => i,
  };
}
