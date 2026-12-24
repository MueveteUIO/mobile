import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/clock.dart';
import '../../../../core/theme/app_tokens.dart';
import '../../../../core/widgets/widgets.dart';
import '../../application/map_state.dart';
import '../../traffic/traffic_model.dart';

/// "Rápido ▬▬▬▬ Lento" scale (Google Maps legend). Colors are paired with
/// the words at both ends so meaning never depends on color alone.
class TrafficScale extends StatelessWidget {
  const TrafficScale({super.key, this.compact = false});

  final bool compact;

  @override
  Widget build(BuildContext context) {
    final b = Theme.of(context).brightness;
    final tt = Theme.of(context).textTheme;
    final style = (compact ? tt.labelSmall : tt.labelMedium)!;
    return Semantics(
      label:
          'Escala de tráfico: verde fluido, amarillo moderado, '
          'naranja lento, rojo detenido',
      excludeSemantics: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: Text(
              'Rápido',
              style: style,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(width: 6),
          for (final l in TrafficLevel.values)
            Container(
              width: compact ? 14 : 22,
              height: compact ? 5 : 6,
              margin: const EdgeInsets.symmetric(horizontal: 1),
              decoration: BoxDecoration(
                color: l.color(b),
                borderRadius: BorderRadius.circular(3),
              ),
            ),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              'Lento',
              style: style,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}

/// Floating pill shown while the traffic layer is on: source, time and
/// scale. Tapping it explains how the data is obtained.
class TrafficLegendPill extends ConsumerWidget {
  const TrafficLegendPill({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final DateTime? time = ref.watch(screenTimeProvider);
    final peak = time == null ? null : TrafficEstimator.peakLabel(time);
    final source = liveTrafficAvailable
        ? 'Tráfico en vivo'
        : 'Tráfico estimado';
    final when = time == null ? '' : ' a las ${Fmt.time(time)}';
    return Semantics(
      button: true,
      label: '$source$when${peak == null ? '' : ', $peak'}. Ver detalles',
      excludeSemantics: true,
      onTap: () => showTrafficInfo(context),
      child: Material(
        color: cs.surfaceContainerLowest,
        elevation: AppElevation.level2,
        shadowColor: cs.shadow.withValues(alpha: 0.3),
        shape: const StadiumBorder(),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: () => showTrafficInfo(context),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 14, 8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      liveTrafficAvailable ? Icons.sensors : Icons.schedule,
                      size: 16,
                      color: cs.primary,
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: NumText(
                        '$source$when',
                        style: tt.labelMedium,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
                if (peak != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 1,
                      ),
                      decoration: BoxDecoration(
                        color: cs.secondaryContainer,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        peak,
                        style: tt.labelSmall!.copyWith(
                          color: cs.onSecondaryContainer,
                        ),
                      ),
                    ),
                  ),
                const SizedBox(height: 4),
                const TrafficScale(compact: true),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Explains the traffic data source honestly.
Future<void> showTrafficInfo(BuildContext context) {
  final tt = Theme.of(context).textTheme;
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    useSafeArea: true,
    isScrollControlled: true,
    builder: (context) => SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.gutter,
        0,
        AppSpacing.gutter,
        AppSpacing.xl,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            header: true,
            child: Text('¿De dónde sale el tráfico?', style: tt.headlineSmall),
          ),
          const SizedBox(height: AppSpacing.md),
          if (liveTrafficAvailable)
            Text(
              'Velocidad medida en tiempo real por TomTom Traffic, comparada '
              'con la velocidad normal de cada vía.',
              style: tt.bodyLarge,
            )
          else ...[
            Text(
              'Quito aún no publica datos abiertos de tráfico en tiempo real, '
              'así que te mostramos una estimación:',
              style: tt.bodyLarge,
            ),
            const SizedBox(height: AppSpacing.sm),
            for (final t in const [
              'Patrón de horas pico de Quito (06:30–09:00 y 17:00–19:30) y de fin de semana.',
              'Tipo de vía y corredores que se congestionan primero: Simón Bolívar, Av. Occidental, 10 de Agosto, Interoceánica, Ruta Viva…',
              'Reportes de la comunidad de los últimos 30 minutos: tráfico pesado, accidentes y vías cerradas.',
            ])
              Padding(
                padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Padding(
                      padding: EdgeInsets.only(top: 3, right: 8),
                      child: Icon(Icons.check, size: 18),
                    ),
                    Expanded(child: NumText(t, style: tt.bodyMedium)),
                  ],
                ),
              ),
            const SizedBox(height: AppSpacing.sm),
            NumText(
              'Vías: OpenStreetMap, actualizado al 17-nov-2026. '
              'Ayuda a mejorarlo: usa "Reportar" cuando veas un trancón.',
              style: tt.bodySmall,
            ),
          ],
          const SizedBox(height: AppSpacing.lg),
          const TrafficScale(),
        ],
      ),
    ),
  );
}

/// "Tráfico ahora" card for the home sheet: the slowest named avenues
/// around the map focus.
class TrafficNowCard extends ConsumerWidget {
  const TrafficNowCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final snap = ref.watch(trafficSnapshotProvider);
    if (snap == null) {
      return const SkeletonList(count: 1, label: 'Calculando tráfico');
    }
    final focus = ref.watch(mapFocusProvider);
    final worst = snap.worstNear(focus);
    final b = Theme.of(context).brightness;
    final tt = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    if (worst.isEmpty) {
      return ListTile(
        leading: Icon(Icons.check_circle, color: TrafficLevel.fluido.color(b)),
        title: const Text('Tráfico fluido cerca de ti'),
        subtitle: NumText(
          liveTrafficAvailable
              ? 'En vivo'
              : 'Estimado a las ${Fmt.time(snap.time)}',
        ),
      );
    }
    return Column(
      children: [
        for (final w in worst)
          ListTile(
            leading: Container(
              width: 8,
              height: 32,
              decoration: BoxDecoration(
                color: w.level.color(b),
                borderRadius: BorderRadius.circular(4),
              ),
            ),
            title: NumText(w.name),
            subtitle: Text(
              '${w.level.label}${liveTrafficAvailable ? '' : ' (estimado)'}',
              style: tt.bodyMedium!.copyWith(color: cs.onSurfaceVariant),
            ),
          ),
      ],
    );
  }
}
