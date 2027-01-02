import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/clock.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/widgets.dart';
import '../../../data/providers.dart';
import '../../planner/application/saved_places.dart';
import '../../reports/presentation/correction_widgets.dart';

/// "Quitumbe – El Labrador" (both ways) or "Quitumbe → El Labrador".
///
/// Plain typographic dash: the ↔ glyph falls back to a color emoji.
String lineEnds(TransitLine line, TransitNetwork network) {
  if (line.stopIds.isEmpty) return line.name;
  final a = network.stopById[line.stopIds.first]?.name ?? '';
  final b = network.stopById[line.stopIds.last]?.name ?? '';
  return line.oneWay ? '$a → $b' : '$a – $b';
}

/// The service of [day]: "05:30–23:00, cada 4–8 min", with "~" when nobody
/// publishes it. Null when the line does not run that day.
String? lineServiceSummary(TransitLine line, DateTime day) {
  final w = line.schedule.windowFor(day);
  if (w == null) return null;
  final hours = '${w.startLabel}–${w.endLabel}';
  // Only working days have rush hours.
  final rush = dayKind(day) == DayKind.weekday;
  final off = line.headway.minutesAt(
    DateTime(day.year, day.month, day.day, 12),
  );
  final every = Fmt.headway(rush ? line.headway.peakMin : off, off);
  return '$hours, ${line.trust.hours == HoursSource.estimated ? every.replaceFirst('cada ', 'cada ~') : every}';
}

/// S7: Lines explorer.
class LinesScreen extends ConsumerStatefulWidget {
  const LinesScreen({super.key});

  @override
  ConsumerState<LinesScreen> createState() => _LinesScreenState();
}

class _LinesScreenState extends ConsumerState<LinesScreen> {
  final _search = TextEditingController();
  TransitMode? _mode;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  bool _isCalled(TransitLine l, TransitNetwork n, String q) =>
      normalizeForSearch(l.code).contains(q) ||
      normalizeForSearch(l.name).contains(q) ||
      normalizeForSearch(l.popularName ?? '').contains(q) ||
      normalizeForSearch(l.badge ?? '').contains(q) ||
      normalizeForSearch(l.sign ?? lineEnds(l, n)).contains(q);

  /// The stop of [l] called like [q].
  String? _stopCalled(TransitLine l, TransitNetwork n, String q) {
    for (final id in l.stopIds.followedBy(l.returnStopIds)) {
      final s = n.stopById[id];
      if (s != null && normalizeForSearch(s.name).contains(q)) return s.name;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final net = ref.watch(transitNetworkProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Líneas')),
      body: ReadableWidth(
        child: net.when(
          loading: () => const SingleChildScrollView(
            child: SkeletonList(count: 8, height: 72, label: 'Cargando líneas'),
          ),
          error: (_, _) => Center(
            child: ErrorState(
              message: 'No pudimos leer los datos de líneas.',
              onRetry: () => ref.invalidate(transitNetworkProvider),
            ),
          ),
          data: (network) => _list(context, network),
        ),
      ),
    );
  }

  Widget _list(BuildContext context, TransitNetwork network) {
    final q = normalizeForSearch(_search.text);
    final favorites = ref.watch(favoriteLinesProvider);
    final modes = [
      for (final m in TransitMode.values)
        if (network.lines.any((l) => l.mode == m)) m,
    ];
    final filtered = <TransitLine>[];
    // Lines found only by a stop, which goes with them. They come last: who
    // types "Simón Bolívar" wants the buses with that name first.
    final byStop = <(TransitLine, String)>[];
    for (final l in network.lines) {
      if (_mode != null && l.mode != _mode) continue;
      if (_isCalled(l, network, q)) {
        filtered.add(l);
      } else if (_stopCalled(l, network, q) case final stop?) {
        byStop.add((l, stop));
      }
    }
    final favs = [
      for (final l in filtered)
        if (favorites.contains(l.id)) l,
    ];
    final children = <Widget>[
      Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.gutter,
          AppSpacing.sm,
          AppSpacing.gutter,
          AppSpacing.sm,
        ),
        child: TextField(
          controller: _search,
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(
            labelText: 'Busca línea, código o parada',
            prefixIcon: const Icon(Icons.search),
            suffixIcon: _search.text.isEmpty
                ? null
                : IconButton(
                    tooltip: 'Borrar búsqueda',
                    icon: const Icon(Icons.close),
                    onPressed: () => setState(_search.clear),
                  ),
          ),
        ),
      ),
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.gutter),
        child: Row(
          children: [
            Padding(
              padding: const EdgeInsets.only(right: AppSpacing.sm),
              child: FilterChip(
                label: const Text('Todas'),
                selected: _mode == null,
                onSelected: (_) => setState(() => _mode = null),
              ),
            ),
            for (final m in modes)
              Padding(
                padding: const EdgeInsets.only(right: AppSpacing.sm),
                child: Builder(
                  builder: (context) {
                    final s = m.style(context);
                    return FilterChip(
                      avatar: _mode == m ? null : Icon(s.icon, color: s.color),
                      label: Text(m.label),
                      selected: _mode == m,
                      onSelected: (v) => setState(() => _mode = v ? m : null),
                    );
                  },
                ),
              ),
          ],
        ),
      ),
    ];
    if (filtered.isEmpty && byStop.isEmpty) {
      children.add(
        EmptyState(
          message: _mode == null
              ? 'No hay líneas que coincidan con «${_search.text}».'
              : 'No hay líneas de ${_mode!.label} que coincidan con «${_search.text}».',
          actionLabel: 'Quitar filtros',
          onAction: () => setState(() {
            _mode = null;
            _search.clear();
          }),
          otherLabel: 'Avisar que falta',
          onOther: () => showMissingRouteSheet(context, name: _search.text),
        ),
      );
    } else {
      if (favs.isNotEmpty) {
        children.add(const SectionHeader('Favoritas'));
        children.addAll([
          for (final l in favs) LineTile(line: l, network: network),
        ]);
      }
      for (final m in modes) {
        final group = [
          for (final l in filtered)
            if (l.mode == m) l,
        ];
        if (group.isEmpty) continue;
        children.add(SectionHeader(m.label));
        children.addAll([
          for (final l in group) LineTile(line: l, network: network),
        ]);
      }
      if (byStop.isNotEmpty) {
        children.add(const SectionHeader('Por sus paradas'));
        children.addAll([
          for (final (l, stop) in byStop)
            LineTile(line: l, network: network, detail: 'Para en $stop'),
        ]);
      }
    }
    // Builder: the tiles (100+ lines) are only built when scrolled into view.
    return ListView.builder(
      padding: const EdgeInsets.only(bottom: AppSpacing.xl),
      itemCount: children.length,
      itemBuilder: (context, i) => children[i],
    );
  }
}

/// A line in a list. The systems go by their code (L1, C4); the street buses
/// by the company painted on them, too long for a badge at the side.
class LineTile extends ConsumerWidget {
  const LineTile({
    super.key,
    required this.line,
    required this.network,
    this.detail,
    this.onTap,
  });

  final TransitLine line;
  final TransitNetwork network;

  /// Instead of hours and frequency.
  final String? detail;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final route = line.sign ?? lineEnds(line, network);
    final named = line.badge != null;
    final info =
        detail ??
        lineServiceSummary(line, ref.watch(screenTimeProvider)) ??
        'Hoy no pasa';
    return ListTile(
      leading: BadgeSlot(
        child: named
            ? ModeIconCircle(style: line.mode.style(context), size: 36)
            : ModeBadge.line(line),
      ),
      title: Text(named ? line.shortName : route),
      subtitle: named
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [Text(route), NumText(info)],
            )
          : NumText(info),
      isThreeLine: named,
      onTap:
          onTap ?? () => context.go('/lines/${Uri.encodeComponent(line.id)}'),
    );
  }
}
