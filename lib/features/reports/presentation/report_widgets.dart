import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/widgets.dart';
import '../../../data/providers.dart';
import '../../map/application/map_state.dart';
import '../../profile/application/settings_controller.dart';
import '../application/reports_controller.dart';

/// Report types offered as 1-tap chips, in DESIGN.md order (+ "Otro").
const List<ReportType> kReportChipOrder = [
  ReportType.lleno,
  ReportType.demora,
  ReportType.desvio,
  ReportType.trafico,
  ReportType.accidente,
  ReportType.inseguridad,
  ReportType.pasoBus,
  ReportType.otro,
];

/// Report sheet groups (Waze-style big buttons): the bus, the road, safety.
const List<(String, List<ReportType>)> kReportGroups = [
  (
    'Tu bus',
    [
      ReportType.lleno,
      ReportType.demora,
      ReportType.pasoBus,
      ReportType.desvio,
    ],
  ),
  (
    'En la vía',
    [ReportType.trafico, ReportType.accidente, ReportType.viaCerrada],
  ),
  ('Seguridad y otros', [ReportType.inseguridad, ReportType.otro]),
];

/// Sends a report and shows the confirmation snackbar with "Deshacer".
void sendReportWithFeedback(
  BuildContext context,
  WidgetRef ref, {
  required ReportType type,
  required LatLng position,
  String? lineId,
  String? stopId,
}) {
  final controller = ref.read(reportsControllerProvider.notifier);
  if (controller.recentlyReported(type, lineId)) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        const SnackBar(content: Text('Ya reportaste esto hace un momento.')),
      );
    return;
  }
  ref.read(hapticsProvider).success();
  final id = controller.submit(
    type: type,
    position: position,
    lineId: lineId,
    stopId: stopId,
  );
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: const Text(
          '¡Gracias, pana! Avisamos a quienes van por tu ruta.',
        ),
        duration: AppDurations.undoWindow,
        persist: false,
        action: SnackBarAction(
          label: 'Deshacer',
          onPressed: () => controller.undo(id),
        ),
      ),
    );
}

/// 1-tap report chip (48 dp, container color of the type, DESIGN.md › Components › Report button).
class ReportChip extends ConsumerWidget {
  const ReportChip({
    super.key,
    required this.type,
    required this.onPressed,
    this.lineId,
    this.width,
  });

  final ReportType type;
  final String? lineId;
  final VoidCallback onPressed;
  final double? width;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = type.style(context);
    // Rebuild when my local report history changes.
    ref.watch(reportsControllerProvider.select((st) => st.lastReported));
    final done = ref
        .read(reportsControllerProvider.notifier)
        .recentlyReported(type, lineId);
    final tt = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final fg = done ? cs.onSurfaceVariant : cs.onSurface;
    return Semantics(
      button: true,
      enabled: !done,
      label: done ? '${s.label}. Ya reportaste' : 'Reportar ${s.label}',
      excludeSemantics: true,
      onTap: done ? null : onPressed,
      child: SizedBox(
        width: width,
        child: Material(
          // A row of tinted blocks shouts; the icon carries the type.
          color: done ? cs.surfaceContainerHigh : cs.surfaceContainerLowest,
          shape: RoundedRectangleBorder(
            borderRadius: AppRadii.chip,
            side: BorderSide(color: cs.outlineVariant),
          ),
          child: InkWell(
            borderRadius: AppRadii.chip,
            onTap: done ? null : onPressed,
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                minHeight: AppSizes.reportChipHeight,
                minWidth: 104,
              ),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 16, 8),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      done ? Icons.check : s.icon,
                      size: 24,
                      color: done ? fg : s.color,
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            s.label,
                            style: tt.labelLarge!.copyWith(color: fg),
                          ),
                          if (done)
                            Text(
                              'Ya reportaste',
                              style: tt.bodySmall!.copyWith(color: fg),
                            ),
                        ],
                      ),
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
}

/// Big round report button (Waze): 56 dp colored disc + label below.
/// Pressing scales the disc down slightly without moving the layout.
class ReportGridButton extends ConsumerStatefulWidget {
  const ReportGridButton({
    super.key,
    required this.type,
    required this.onPressed,
    required this.width,
    this.lineId,
  });

  final ReportType type;
  final String? lineId;
  final double width;
  final VoidCallback onPressed;

  @override
  ConsumerState<ReportGridButton> createState() => _ReportGridButtonState();
}

class _ReportGridButtonState extends ConsumerState<ReportGridButton> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final s = widget.type.style(context);
    ref.watch(reportsControllerProvider.select((st) => st.lastReported));
    final done = ref
        .read(reportsControllerProvider.notifier)
        .recentlyReported(widget.type, widget.lineId);
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    return Semantics(
      button: true,
      enabled: !done,
      label: done ? '${s.label}. Ya reportaste' : 'Reportar ${s.label}',
      excludeSemantics: true,
      onTap: done ? null : widget.onPressed,
      child: SizedBox(
        width: widget.width,
        child: InkWell(
          borderRadius: AppRadii.card,
          onHighlightChanged: (v) => setState(() => _down = v),
          onTap: done ? null : widget.onPressed,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Column(
              children: [
                AnimatedScale(
                  scale: _down ? 0.9 : 1,
                  duration: AppMotion.of(context, AppDurations.tap),
                  child: Container(
                    width: 56,
                    height: 56,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: done ? cs.surfaceContainerHigh : s.container,
                      border: Border.all(
                        color: done ? cs.outlineVariant : s.color,
                        width: 2,
                      ),
                    ),
                    child: Icon(
                      done ? Icons.check : s.icon,
                      size: 28,
                      color: done ? cs.onSurfaceVariant : s.onContainer,
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  done ? 'Enviado' : s.label,
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  style: tt.labelMedium!.copyWith(
                    color: done ? cs.onSurfaceVariant : cs.onSurface,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Opens the "¿Qué está pasando?" sheet (S6) at [position].
Future<void> showReportSheet(
  BuildContext context, {
  required LatLng position,
  String? lineId,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    useSafeArea: true,
    builder: (_) => _ReportSheet(position: position, initialLineId: lineId),
  );
}

class _ReportSheet extends ConsumerStatefulWidget {
  const _ReportSheet({required this.position, this.initialLineId});

  final LatLng position;
  final String? initialLineId;

  @override
  ConsumerState<_ReportSheet> createState() => _ReportSheetState();
}

class _ReportSheetState extends ConsumerState<_ReportSheet> {
  String? _lineId;
  bool _touched = false;

  @override
  Widget build(BuildContext context) {
    final network = ref.watch(transitNetworkProvider).value;
    final index = ref.watch(stopIndexProvider);
    final ctx = resolveReportContext(network, index, widget.position);
    final candidates = ctx.lines.isNotEmpty
        ? ctx.lines
        : (network?.lines ?? const []);
    if (!_touched) {
      _lineId =
          widget.initialLineId ??
          (ctx.lines.length == 1 ? ctx.lines.first.id : null);
    }
    final tt = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final messenger = ScaffoldMessenger.of(context);
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.9,
      maxChildSize: 0.95,
      minChildSize: 0.4,
      builder: (context, scroll) => ListView(
        controller: scroll,
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.gutter,
          0,
          AppSpacing.gutter,
          AppSpacing.xl,
        ),
        children: [
          Semantics(
            header: true,
            child: Text('¿Qué está pasando?', style: tt.headlineSmall),
          ),
          const SizedBox(height: AppSpacing.md),
          if (ctx.lines.isEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.sm),
              child: Text('¿En qué línea vas o esperas?', style: tt.titleSmall),
            ),
          DropdownButtonFormField<String?>(
            initialValue: _lineId,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Línea'),
            items: [
              const DropdownMenuItem<String?>(
                value: null,
                child: Text('Sin línea específica'),
              ),
              for (final l in candidates)
                DropdownMenuItem<String?>(
                  value: l.id,
                  child: Row(
                    children: [
                      ModeBadge.line(l),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(l.name, overflow: TextOverflow.ellipsis),
                      ),
                    ],
                  ),
                ),
            ],
            onChanged: (v) => setState(() {
              _touched = true;
              _lineId = v;
            }),
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            ctx.stop == null
                ? 'No hay una parada cerca: se usará tu punto en el mapa.'
                : 'Reportas desde ${ctx.stop!.name}',
            style: tt.bodyMedium!.copyWith(color: cs.onSurfaceVariant),
          ),
          const SizedBox(height: AppSpacing.lg),
          for (final (title, types) in kReportGroups) ...[
            SectionHeader(title, inset: false),
            LayoutBuilder(
              builder: (context, c) {
                // 4 per row on phones, 3 when text is large.
                final cols = MediaQuery.textScalerOf(context).scale(1) > 1.4
                    ? 3
                    : 4;
                final w = (c.maxWidth - AppSpacing.sm * (cols - 1)) / cols;
                return Wrap(
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.md,
                  children: [
                    for (final t in types)
                      ReportGridButton(
                        type: t,
                        lineId: _lineId,
                        width: w,
                        onPressed: () {
                          final nav = Navigator.of(context);
                          sendReportWithFeedback(
                            context,
                            ref,
                            type: t,
                            position: ctx.stop?.position ?? widget.position,
                            lineId: _lineId,
                            stopId: ctx.stop?.id,
                          );
                          if (t == ReportType.inseguridad) {
                            messenger.showMaterialBanner(
                              _emergencyBanner(messenger),
                            );
                          }
                          nav.pop();
                        },
                      ),
                  ],
                );
              },
            ),
            const SizedBox(height: AppSpacing.lg),
          ],
          const EmergencyCallCard(),
          const SizedBox(height: AppSpacing.md),
          Row(
            children: [
              Icon(Icons.lock_outline, size: 16, color: cs.onSurfaceVariant),
              const SizedBox(width: 6),
              Expanded(
                child: NumText(
                  'Tu reporte es anónimo y desaparece en 30 minutos.',
                  style: tt.bodySmall!.copyWith(color: cs.onSurfaceVariant),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  MaterialBanner _emergencyBanner(ScaffoldMessengerState messenger) =>
      MaterialBanner(
        content: const NumText('Si estás en peligro, llama al 911.'),
        leading: const Icon(Icons.shield_outlined),
        actions: [
          TextButton(
            onPressed: () {
              messenger.hideCurrentMaterialBanner();
              launchUrl(Uri.parse('tel:911'));
            },
            child: const Text('Llamar 911'),
          ),
          TextButton(
            onPressed: messenger.hideCurrentMaterialBanner,
            child: const Text('Cerrar'),
          ),
        ],
      );
}

/// "Si estás en peligro, llama al 911." + [Llamar 911].
class EmergencyCallCard extends StatelessWidget {
  const EmergencyCallCard({super.key});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: cs.errorContainer,
        borderRadius: AppRadii.field,
      ),
      child: Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: AppSpacing.sm,
        runSpacing: AppSpacing.sm,
        children: [
          Icon(Icons.shield_outlined, color: cs.onErrorContainer),
          Text(
            'Si estás en peligro, llama al 911.',
            style: Theme.of(context).textTheme.bodyMedium!
                .copyWith(color: cs.onErrorContainer),
          ),
          TextButton.icon(
            onPressed: () => launchUrl(Uri.parse('tel:911')),
            icon: const Icon(Icons.call),
            label: const Text('Llamar 911'),
            style: TextButton.styleFrom(foregroundColor: cs.onErrorContainer),
          ),
        ],
      ),
    );
  }
}

/// Net vote at or below which a report is shown faded (likely outdated).
const int kFadedReportVotes = -2;

/// Copy for a report's net community votes: "2 confirmaciones",
/// "Sin votos", or "Puntaje −2 · quizá ya no aplica" when negative.
String reportVotesLabel(int votes) {
  if (votes > 0) {
    return '$votes ${votes == 1 ? 'confirmación' : 'confirmaciones'}';
  }
  if (votes == 0) return 'Sin votos';
  final score = 'Puntaje −${-votes}';
  return votes <= kFadedReportVotes ? '$score · quizá ya no aplica' : score;
}

/// A live report row with confirm / deny votes.
class ReportTile extends ConsumerWidget {
  const ReportTile({super.key, required this.report, this.lineName});

  final UserReport report;
  final String? lineName;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = report.type.style(context);
    final my = ref.watch(
      reportsControllerProvider.select((st) => st.myVotes[report.id] ?? 0),
    );
    final controller = ref.read(reportsControllerProvider.notifier);
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final subtitle = [
      ?lineName,
      Fmt.ago(report.createdAt),
      reportVotesLabel(report.votes),
    ].join(' · ');
    // Faded = icon at reduced opacity and title in the secondary color, so
    // text keeps AA contrast while reading as "probably outdated".
    final faded = report.votes <= kFadedReportVotes;
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.gutter,
        vertical: AppSpacing.xs,
      ),
      child: Row(
        children: [
          Opacity(
            opacity: faded ? 0.4 : 1,
            child: Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: s.container,
                shape: BoxShape.circle,
              ),
              child: Icon(s.icon, color: s.onContainer, size: 22),
            ),
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  s.label,
                  style: faded
                      ? tt.titleSmall!.copyWith(color: cs.onSurfaceVariant)
                      : tt.titleSmall,
                ),
                NumText(
                  subtitle,
                  style: tt.bodyMedium!.copyWith(color: cs.onSurfaceVariant),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: my == 1 ? 'Quitar confirmación' : 'Sigue pasando',
            isSelected: my == 1,
            icon: const Icon(Icons.thumb_up_outlined),
            selectedIcon: const Icon(Icons.thumb_up),
            onPressed: () => controller.vote(report.id, 1),
          ),
          IconButton(
            tooltip: my == -1 ? 'Quitar voto' : 'Ya no aplica',
            isSelected: my == -1,
            icon: const Icon(Icons.thumb_down_outlined),
            selectedIcon: const Icon(Icons.thumb_down),
            onPressed: () => controller.vote(report.id, -1),
          ),
        ],
      ),
    );
  }
}
