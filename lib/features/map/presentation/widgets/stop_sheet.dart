import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/theme/app_tokens.dart';
import '../../../../core/widgets/widgets.dart';
import '../../../../data/providers.dart';
import '../../../reports/presentation/report_widgets.dart';
import '../../../routing/application/places.dart';
import '../../../routing/application/route_query.dart';

/// Stop sheet: lines, estimated frequencies, recent reports, [Ir aquí].
Future<void> showStopSheet(BuildContext context, Stop stop) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    useSafeArea: true,
    builder: (_) => StopSheet(stop: stop),
  );
}

class StopSheet extends ConsumerWidget {
  const StopSheet({super.key, required this.stop});

  final Stop stop;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final network = ref.watch(transitNetworkProvider).value;
    final lines = network?.linesAt(stop.id) ?? const <TransitLine>[];
    final reports = ref.watch(
      nearbyReportsProvider(NearbyQuery(stop.position, radiusM: 300)),
    );
    final tt = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final now = DateTime.now();
    final router = GoRouter.of(context);
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.6,
      maxChildSize: 0.95,
      minChildSize: 0.3,
      builder: (context, scroll) => ListView(
        controller: scroll,
        padding: const EdgeInsets.only(bottom: AppSpacing.xl),
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.gutter),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Semantics(
                  header: true,
                  child: Text(stop.name, style: tt.headlineSmall),
                ),
                if (stop.parish != null)
                  Text(
                    stop.parish!,
                    style: tt.bodyMedium!.copyWith(color: cs.onSurfaceVariant),
                  ),
                const SizedBox(height: AppSpacing.md),
                Wrap(
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.sm,
                  children: [
                    FilledButton.icon(
                      onPressed: () {
                        ref
                            .read(tripDraftProvider.notifier)
                            .setDestination(Place.stop(stop));
                        Navigator.of(context).pop();
                        router.push('/search');
                      },
                      icon: const Icon(Icons.directions),
                      label: const Text('Ir aquí'),
                    ),
                    OutlinedButton.icon(
                      onPressed: () {
                        final nav = Navigator.of(context)..pop();
                        showReportSheet(
                          nav.context,
                          position: stop.position,
                          lineId: lines.length == 1 ? lines.first.id : null,
                        );
                      },
                      icon: const Icon(Icons.campaign_outlined),
                      label: const Text('Reportar'),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SectionHeader('Líneas y próximas pasadas (estimadas)'),
          if (lines.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: AppSpacing.gutter),
              child: Text('No hay líneas registradas en esta parada.'),
            ),
          for (final l in lines)
            ListTile(
              leading: BadgeSlot(child: ModeBadge.line(l)),
              title: Text(l.displayName),
              subtitle: NumText(
                l.isOperating(now)
                    ? 'Pasa cada ~${l.headway.minutesAt(now).round()} min (aprox.)'
                    : 'Fuera de servicio ahora',
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () {
                Navigator.of(context).pop();
                router.go('/lines/${Uri.encodeComponent(l.id)}');
              },
            ),
          const SectionHeader('Reportes recientes'),
          ...reports.when(
            data: (list) => list.isEmpty
                ? [
                    const Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: AppSpacing.gutter,
                      ),
                      child: NumText('Sin reportes en los últimos 30 minutos.'),
                    ),
                  ]
                : [
                    for (final r in list.take(6))
                      ReportTile(
                        report: r,
                        lineName: r.lineId == null
                            ? null
                            : network?.lineById[r.lineId]?.badgeLabel,
                      ),
                  ],
            loading: () => const [SkeletonList(count: 2)],
            error: (_, _) => const [
              Padding(
                padding: EdgeInsets.symmetric(horizontal: AppSpacing.gutter),
                child: Text('No pudimos cargar los reportes.'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
