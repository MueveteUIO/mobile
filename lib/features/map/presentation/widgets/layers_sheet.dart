import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/theme/app_tokens.dart';
import '../../../../core/widgets/state_views.dart';
import '../../../profile/application/settings_controller.dart';
import '../../application/map_layers.dart';
import '../../traffic/traffic_model.dart';
import '../../widgets/uio_map.dart';
import 'traffic_legend.dart';

/// Google-Maps-style "Capas" sheet: map type thumbnails on top, map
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
    final tt = Theme.of(context).textTheme;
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
          LayoutBuilder(
            builder: (context, c) {
              final w = (c.maxWidth - AppSpacing.sm * 3) / 4;
              // In fours while the names fit, in twos with larger text.
              final fours = _MapTypeTile.widest(context) <= w;
              return Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.md,
                children: [
                  for (final b in MapBaseType.values)
                    _MapTypeTile(
                      type: b,
                      width: fours ? w : (c.maxWidth - AppSpacing.sm) / 2,
                      selected: layers.base == b,
                      onTap: () {
                        haptics.selection();
                        ctl.setBase(b);
                      },
                    ),
                ],
              );
            },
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
          if (layers.traffic) ...[
            const SizedBox(height: AppSpacing.lg),
            const TrafficScale(),
            const SizedBox(height: AppSpacing.sm),
            Text(
              liveTrafficAvailable
                  ? 'Velocidad real de TomTom Traffic, actualizada cada pocos minutos.'
                  : 'Estimación por hora y día sobre las vías principales de '
                        'Quito, corregida con los reportes de la comunidad.',
              style: tt.bodySmall!.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Tile at z14 over Quito centro, used as a real preview of each type.
String _previewUrl(UioTileStyle s) => s.urlTemplate
    .replaceAll('{z}', '14')
    .replaceAll('{x}', '4619')
    .replaceAll('{y}', '8201');

class _MapTypeTile extends ConsumerWidget {
  const _MapTypeTile({
    required this.type,
    required this.width,
    required this.selected,
    required this.onTap,
  });

  final MapBaseType type;
  final double width;
  final bool selected;
  final VoidCallback onTap;

  static const _inset = 2.0;

  /// The width the longest name needs, selected.
  static double widest(BuildContext context) {
    final painter = TextPainter(
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
    );
    var width = 0.0;
    for (final type in MapBaseType.values) {
      painter
        ..text = TextSpan(text: type.label, style: _labelStyle(context, true))
        ..layout();
      width = math.max(width, painter.width);
    }
    painter.dispose();
    return width + _inset * 2;
  }

  static TextStyle _labelStyle(BuildContext context, bool selected) =>
      Theme.of(context).textTheme.labelMedium!
          .copyWith(fontWeight: selected ? FontWeight.w700 : FontWeight.w500);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cs = Theme.of(context).colorScheme;
    final online = ref.watch(mapTilesEnabledProvider);
    final style = type.tileStyle(Theme.of(context).brightness);
    final placeholder = ColoredBox(
      color: cs.surfaceContainerHighest,
      child: Center(child: Icon(type.icon, color: cs.onSurfaceVariant)),
    );
    return Semantics(
      button: true,
      selected: selected,
      label: 'Mapa ${type.label}',
      excludeSemantics: true,
      onTap: onTap,
      child: SizedBox(
        width: width,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(14),
          child: Padding(
            padding: const EdgeInsets.all(_inset),
            child: Column(
              children: [
                AnimatedContainer(
                  duration: AppMotion.of(context, AppDurations.fast),
                  height: 64,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: selected ? cs.primary : cs.outlineVariant,
                      width: selected ? 3 : 1,
                    ),
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(selected ? 9 : 11),
                    child: SizedBox.expand(
                      child: online
                          ? Image.network(
                              _previewUrl(style),
                              fit: BoxFit.cover,
                              headers: const {
                                'User-Agent': UioMap.userAgentPackageName,
                              },
                              errorBuilder: (_, _, _) => placeholder,
                              frameBuilder: (context, child, frame, sync) =>
                                  frame == null && !sync ? placeholder : child,
                            )
                          : placeholder,
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  type.label,
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  softWrap: false,
                  overflow: TextOverflow.ellipsis,
                  style: _labelStyle(
                    context,
                    selected,
                  ).copyWith(color: selected ? cs.primary : cs.onSurface),
                ),
              ],
            ),
          ),
        ),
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
