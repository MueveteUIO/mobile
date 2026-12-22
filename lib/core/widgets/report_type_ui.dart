import 'package:flutter/material.dart';

import '../../data/models/user_report.dart';
import '../theme/app_theme.dart';

/// Bridges the data enum [ReportType] with the design-system
/// [ReportTypeStyle] keys ('bus_lleno', 'demora', 'desvio', 'inseguridad',
/// 'bus_paso'). `otro` has no design token, so it gets a neutral style here.
extension ReportTypeUi on ReportType {
  /// Key understood by [ReportTypeStyle.resolve]; null for [ReportType.otro].
  String? get styleKey => switch (this) {
    ReportType.lleno => 'bus_lleno',
    ReportType.demora => 'demora',
    ReportType.desvio => 'desvio',
    ReportType.inseguridad => 'inseguridad',
    ReportType.pasoBus => 'bus_paso',
    ReportType.noPasa => 'no_pasa',
    ReportType.trafico => 'trafico',
    ReportType.accidente => 'accidente',
    ReportType.viaCerrada => 'via_cerrada',
    ReportType.otro => null,
  };

  /// Chip text (DESIGN.md › Colors › Reportes de la comunidad).
  String get chipLabel => switch (this) {
    ReportType.lleno => 'Bus lleno',
    ReportType.demora => 'Demora',
    ReportType.desvio => 'Desvío',
    ReportType.inseguridad => 'Inseguridad',
    ReportType.pasoBus => 'Ya pasó',
    ReportType.noPasa => 'No pasa',
    ReportType.trafico => 'Tráfico',
    ReportType.accidente => 'Accidente',
    ReportType.viaCerrada => 'Vía cerrada',
    ReportType.otro => 'Otro',
  };

  /// Visual style for the ambient theme. Every enum value maps to a style.
  ReportTypeStyle style(BuildContext context) {
    final key = styleKey;
    if (key != null) {
      final s = ReportTypeStyle.resolve(context, key);
      return ReportTypeStyle(
        type: s.type,
        label: chipLabel,
        icon: s.icon,
        color: s.color,
        container: s.container,
        onContainer: s.onContainer,
      );
    }
    final cs = Theme.of(context).colorScheme;
    return ReportTypeStyle(
      type: 'otro',
      label: chipLabel,
      icon: Icons.more_horiz,
      color: cs.onSurfaceVariant,
      container: cs.surfaceContainerHighest,
      onContainer: cs.onSurface,
    );
  }
}

/// Small non-interactive chip showing a report type (24 dp).
class ReportTypeTag extends StatelessWidget {
  const ReportTypeTag({super.key, required this.type, this.trailing});

  final ReportType type;
  final String? trailing;

  @override
  Widget build(BuildContext context) {
    final s = type.style(context);
    final text = Theme.of(context).textTheme.labelMedium!;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      constraints: const BoxConstraints(minHeight: 24),
      decoration: BoxDecoration(
        color: s.container,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(s.icon, size: 16, color: s.onContainer),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              trailing == null ? s.label : '${s.label} · $trailing',
              style: text.copyWith(color: s.onContainer),
            ),
          ),
        ],
      ),
    );
  }
}
