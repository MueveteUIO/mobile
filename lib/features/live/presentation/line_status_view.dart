import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/geo/geo.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/widgets.dart';
import '../../../data/providers.dart';
import '../../map/application/location_controller.dart';
import '../../planner/application/recurring_trips.dart';
import '../../reports/presentation/report_widgets.dart';
import '../application/live.dart';

/// Why [line] does not run at [now], and when it does again.
({String title, String? detail}) offHoursText(TransitLine line, DateTime now) {
  final next = line.schedule.opensAfter(now);
  if (line.schedule.windowFor(now) == null) {
    final holiday = isHoliday(now) && now.weekday != DateTime.sunday;
    return (
      title: holiday ? 'Hoy no pasa por el feriado' : 'Hoy no pasa',
      detail: next == null ? null : 'Vuelve ${Fmt.when(next, now)}',
    );
  }
  if (next != null && DateUtils.isSameDay(next, now)) {
    return (title: 'Todavía no pasa', detail: 'Empieza ${Fmt.when(next, now)}');
  }
  return (
    title: 'Ya no pasa a esta hora',
    detail: next == null ? null : 'Vuelve ${Fmt.when(next, now)}',
  );
}

/// "¿Está pasando?" in words: what is known, and since when.
({String title, String? detail}) lineStatusText(
  LineStatus s,
  TransitLine line,
  DateTime now,
) {
  final seen = s.lastSeen == null ? null : 'Visto ${Fmt.ago(s.lastSeen!, now)}';
  return switch (s.state) {
    ServiceState.running => (title: 'Está pasando', detail: seen),
    ServiceState.suspected => (
      title: 'Parece que no está pasando',
      detail: '${s.witnesses} personas lo esperan y no llega',
    ),
    ServiceState.closed => offHoursText(line, now),
    ServiceState.unknown => (
      title: 'Nadie ha avisado aún',
      detail: s.witnesses > 0 ? 'Alguien lo espera y no llega' : seen,
    ),
  };
}

/// State of a line and, for who is at one of its stops, the way to tell
/// the others.
class LineStatusView extends ConsumerWidget {
  const LineStatusView({super.key, required this.line, required this.network});

  final TransitLine line;
  final TransitNetwork network;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status =
        ref.watch(lineStatusesProvider(line.id))[line.id] ??
        LineStatus(line.id, ServiceState.unknown);
    final now = ref.watch(clockProvider)();
    final text = lineStatusText(status, line, now);
    // Without the API nobody else can tell, so silence means nothing.
    final silent =
        status.state == ServiceState.unknown &&
        text.detail == null &&
        ref.watch(mueveteApiProvider) == null;
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final sem = AppSemanticColors.of(context);
    final (icon, color) = switch (status.state) {
      ServiceState.running => (Icons.check_circle, sem.success),
      ServiceState.suspected => (Icons.departure_board, cs.error),
      ServiceState.closed => (Icons.bedtime_outlined, cs.onSurfaceVariant),
      ServiceState.unknown => (Icons.help_outline, cs.onSurfaceVariant),
    };
    // Only who is at the stop knows; from the couch it would be a guess.
    final here = ref.watch(
      locationControllerProvider.select((s) => s.position),
    );
    Stop? stop;
    if (here != null && status.state != ServiceState.closed) {
      var best = 250.0;
      for (final s
          in network
              .stopsOf(line)
              .followedBy(network.stopsOf(line, back: true))) {
        final d = GeoUtils.haversine(here, s.position);
        if (d < best) (best, stop) = (d, s);
      }
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (!silent)
          MergeSemantics(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(icon, color: color, size: 24),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(text.title, style: tt.titleMedium),
                      if (text.detail case final d?)
                        NumText(
                          d,
                          style: tt.bodyMedium!.copyWith(
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        if (stop case final stop?) ...[
          const SizedBox(height: AppSpacing.sm),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: [
              FilledButton.tonal(
                onPressed: () => sendReportWithFeedback(
                  context,
                  ref,
                  type: ReportType.pasoBus,
                  position: stop.position,
                  lineId: line.id,
                  stopId: stop.id,
                ),
                child: const Text('Ya pasó'),
              ),
              OutlinedButton(
                onPressed: () =>
                    reportNoPasa(context, ref, line: line, stop: stop),
                child: const Text('No pasa'),
              ),
            ],
          ),
        ],
      ],
    );
  }
}

/// A notice; tapping opens where it comes from.
class AlertTile extends StatelessWidget {
  const AlertTile(this.alert, {super.key});

  final ServiceAlert alert;

  @override
  Widget build(BuildContext context) => ListTile(
    leading: Icon(
      Icons.info_outline,
      color: Theme.of(context).colorScheme.primary,
    ),
    title: NumText(alert.title),
    subtitle: NumText(alert.body, maxLines: 3, overflow: TextOverflow.ellipsis),
    trailing: const Icon(Icons.open_in_new, size: 20),
    onTap: switch (alert.source) {
      final uri? => () => launchUrl(uri, mode: LaunchMode.externalApplication),
      _ => null,
    },
  );
}
