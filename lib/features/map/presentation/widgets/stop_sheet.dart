import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/clock.dart';
import '../../../../core/theme/app_tokens.dart';
import '../../../../core/widgets/widgets.dart';
import '../../../../data/providers.dart';
import '../../../lines/presentation/lines_screen.dart';
import '../../../live/presentation/line_status_view.dart';
import '../../../reports/application/corrections.dart';
import '../../../reports/presentation/correction_widgets.dart';
import '../../../reports/presentation/report_widgets.dart';
import '../../../routing/application/places.dart';
import '../../../routing/application/route_query.dart';
import '../../../routing/domain/routing_providers.dart';
import '../../../tracking/application/live_trip.dart';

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

  /// Stations are where they are.
  static bool _onTheStreet(TransitMode m) =>
      m == TransitMode.busUrbano || m == TransitMode.interparroquial;

  Widget _question(
    BuildContext context,
    WidgetRef ref,
    List<TransitLine> lines,
  ) => StopQuestion(
    stop: stop,
    mapped: !stop.approx,
    line: lines.length == 1 ? lines.first : null,
    // The next search already knows. A trip keeps its plan to the end.
    onAnswer: () {
      if (ref.read(liveTripProvider) == null) {
        ref.invalidate(networkGraphProvider);
      }
    },
  );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final network = ref.watch(transitNetworkProvider).value;
    final reports = ref.watch(
      nearbyReportsProvider(NearbyQuery(stop.position, radiusM: 300)),
    );
    final tt = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final now = ref.watch(clockProvider)();
    final lines =
        network?.linesToCatchAt(stop.id, now) ?? const <TransitLine>[];
    ref.watch(correctionsProvider);
    final refused =
        ref
            .read(correctionsProvider.notifier)
            .stopsAt(stop.id, lines.length == 1 ? lines.first.id : null) ==
        false;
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
                  child: NumText(stop.name, style: tt.headlineSmall),
                ),
                if (stop.parish != null)
                  NumText(
                    stop.parish!,
                    style: tt.bodyMedium!.copyWith(color: cs.onSurfaceVariant),
                  ),
                if (stop.approx) ...[
                  const SizedBox(height: AppSpacing.sm),
                  Text(
                    refused
                        ? 'Nadie ha mapeado una parada aquí.'
                        : 'Nadie ha mapeado una parada aquí. El bus pasa por '
                              'esta esquina: hazle señas con tiempo.',
                    style: tt.bodyMedium,
                  ),
                  const SizedBox(height: AppSpacing.md),
                  _question(context, ref, lines),
                ],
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
          const SectionHeader('Líneas'),
          if (lines.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: AppSpacing.gutter),
              child: Text('No hay líneas registradas en esta parada.'),
            ),
          for (final l in lines)
            LineTile(
              line: l,
              network: network!,
              detail: l.isOperating(now)
                  ? 'Cada ~${l.headway.minutesAt(now).round()} min'
                  : offHoursText(l, now).title,
              onTap: () {
                Navigator.of(context).pop();
                router.go('/lines/${Uri.encodeComponent(l.id)}');
              },
            ),
          ...reports.when(
            // No news takes no room.
            data: (list) => list.isEmpty
                ? const []
                : [
                    const SectionHeader('Avisos'),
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
          if (!stop.approx && stop.modes.every(_onTheStreet))
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.gutter,
                AppSpacing.lg,
                AppSpacing.gutter,
                0,
              ),
              child: _question(context, ref, lines),
            ),
        ],
      ),
    );
  }
}
