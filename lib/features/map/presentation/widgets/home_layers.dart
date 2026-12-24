import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/app_tokens.dart';
import '../../../../core/widgets/widgets.dart';
import '../../../../data/providers.dart';
import '../../../profile/application/settings_controller.dart';
import '../../../reports/application/reports_controller.dart';
import '../../../reports/presentation/report_widgets.dart';
import '../../application/location_controller.dart';
import '../../application/map_state.dart';
import '../../widgets/map_widgets.dart';
import 'map_layers.dart';
import 'stop_sheet.dart';

class HomeLinesLayer extends ConsumerWidget {
  const HomeLinesLayer({super.key, this.trafficOn = false});

  /// With traffic on, street buses wait for street-level zoom so the
  /// traffic colors stay readable.
  final bool trafficOn;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lines = ref.watch(
      transitNetworkProvider.select((n) => n.value?.lines),
    );
    if (lines == null) return const SizedBox.shrink();
    // Only with a real fix: the (at most 4) lines at your closest stop are
    // the ones you can take now. With traffic on, the roads lead instead.
    final located = ref.watch(
      locationControllerProvider.select((s) => s.position != null),
    );
    final near = located && !trafficOn ? ref.watch(nearbyStopsProvider) : null;
    final emphasized = <String>{
      if (near != null && near.isNotEmpty)
        for (final l in near.first.lines.take(4)) l.id,
    };
    return ModeLinesLayer(
      lines: lines,
      dim: true,
      busMinZoom: trafficOn ? 16 : 14,
      emphasized: emphasized,
    );
  }
}

class HomeStopsLayer extends ConsumerWidget {
  const HomeStopsLayer({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final stops = ref.watch(
      transitNetworkProvider.select((n) => n.value?.stops),
    );
    if (stops == null) return const SizedBox.shrink();
    final cs = Theme.of(context).colorScheme;
    final brightness = Theme.of(context).brightness;
    // Stations first; the ~800 bus stops only at street level.
    final zoom = MapCamera.of(context).zoom;
    final shown = zoom >= 15.5
        ? stops
        : [
            for (final s in stops)
              if (s.modes.any(
                (m) =>
                    m != TransitMode.busUrbano &&
                    m != TransitMode.interparroquial,
              ))
                s,
          ];
    return StopMarkersLayer(
      stops: shown,
      color: cs.primary,
      borderColor: cs.surfaceContainerLowest,
      minZoom: 14,
      colorForStop: (s) => s.modes.isEmpty
          ? cs.primary
          : TransitModeStyle.of(
              s.modes.first.styleKey,
              brightness: brightness,
            ).color,
      onStopTap: (s) {
        ref.read(hapticsProvider).selection();
        showStopSheet(context, s);
      },
    );
  }
}

class HomeReportsLayer extends ConsumerWidget {
  const HomeReportsLayer({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final live = ref.watch(focusReportsProvider).value ?? const <UserReport>[];
    final pending = ref.watch(
      reportsControllerProvider.select((s) => s.pending),
    );
    final all = [...pending.values, ...live];
    if (all.isEmpty) return const SizedBox.shrink();
    return ReportsOverlay(reports: all, onTap: (r) => showReport(context, r));
  }
}

void showReport(BuildContext context, UserReport r) =>
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      builder: (_) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.only(bottom: AppSpacing.lg),
          child: Consumer(
            builder: (context, ref, _) {
              final network = ref.watch(transitNetworkProvider).value;
              return ReportTile(
                report: r,
                lineName: network?.lineById[r.lineId]?.badgeLabel,
              );
            },
          ),
        ),
      ),
    );
