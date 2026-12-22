import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/widgets.dart';
import '../../../data/providers.dart';
import '../../map/application/location_controller.dart';
import '../../map/presentation/widgets/location_prompt.dart';
import '../../profile/application/settings_controller.dart';
import '../application/route_query.dart';
import '../domain/routing.dart';
import 'widgets/itinerary_map.dart';
import 'widgets/leg_timeline.dart';
import 'widgets/route_card.dart';

/// Resolves `/routes/:index` to an itinerary (shared by detail & trip mode).
class ItineraryLoader extends ConsumerWidget {
  const ItineraryLoader({
    super.key,
    required this.query,
    required this.index,
    required this.builder,
  });

  final RouteQuery? query;
  final int index;
  final Widget Function(BuildContext, RouteQuery, Itinerary) builder;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final q = query;
    Widget missing() => Scaffold(
      appBar: AppBar(),
      body: Center(
        child: ErrorState(
          message: 'Esta ruta ya no está disponible.',
          retryLabel: 'Buscar de nuevo',
          onRetry: () => context.go('/'),
        ),
      ),
    );
    if (q == null) return missing();
    final options = ref.watch(routeOptionsProvider(q.base));
    return options.when(
      data: (list) => index >= 0 && index < list.length
          ? builder(context, q, list[index])
          : missing(),
      loading: () => Scaffold(
        appBar: AppBar(),
        body: const SkeletonList(count: 5, label: 'Cargando la ruta'),
      ),
      error: (_, _) => missing(),
    );
  }
}

/// S4 · Itinerary detail.
class ItineraryDetailScreen extends StatelessWidget {
  const ItineraryDetailScreen({
    super.key,
    required this.query,
    required this.index,
  });

  final RouteQuery? query;
  final int index;

  @override
  Widget build(BuildContext context) => ItineraryLoader(
    query: query,
    index: index,
    builder: (context, q, it) => _Detail(query: q, index: index, itinerary: it),
  );
}

class _Detail extends ConsumerStatefulWidget {
  const _Detail({
    required this.query,
    required this.index,
    required this.itinerary,
  });

  final RouteQuery query;
  final int index;
  final Itinerary itinerary;

  @override
  ConsumerState<_Detail> createState() => _DetailState();
}

class _DetailState extends ConsumerState<_Detail> {
  final ValueNotifier<int?> _highlight = ValueNotifier(null);

  @override
  void dispose() {
    _highlight.dispose();
    super.dispose();
  }

  Future<void> _start() async {
    final router = GoRouter.of(context);
    final target = widget.query.location('/${widget.index}/trip');
    if (!ref.read(locationControllerProvider).granted) {
      final choice = await showAdaptiveDialog<bool>(
        context: context,
        builder: (context) => AlertDialog.adaptive(
          title: const Text('Viaje sin ubicación'),
          content: const Text(
            'Sin ubicación no podremos avisarte cuándo bajarte. Puedes '
            'avanzar los pasos a mano.',
          ),
          actions: [
            AdaptiveDialogAction(
              label: 'Seguir sin GPS',
              onPressed: () => Navigator.of(context).pop(false),
            ),
            AdaptiveDialogAction(
              label: 'Permitir',
              kind: DialogActionKind.primary,
              onPressed: () => Navigator.of(context).pop(true),
            ),
          ],
        ),
      );
      if (choice == null || !mounted) return;
      if (choice) await ensureLocation(context, ref);
    }
    router.push(target);
  }

  @override
  Widget build(BuildContext context) {
    final it = widget.itinerary;
    final q = widget.query;
    final tt = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final reduced = ref.watch(settingsProvider.select((s) => s.reducedFare));
    final network = ref.watch(transitNetworkProvider).value;
    final reports =
        ref.watch(nearbyReportsProvider(routeReportsQuery(q))).value ??
        const <UserReport>[];
    final byLine = <String, List<UserReport>>{};
    for (final r in reports) {
      if (r.lineId != null) (byLine[r.lineId!] ??= []).add(r);
    }
    final height = MediaQuery.sizeOf(context).height;
    return Scaffold(
      body: MapSheetLayout(
        initialSize: AppSizes.sheetHalf,
        map: ItineraryMap(
          itinerary: it,
          highlighted: _highlight,
          bottomPadding: height * AppSizes.sheetHalf,
        ),
        overlays: [
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: SafeArea(
              bottom: false,
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.sm),
                child: Row(
                  children: [
                    IconButton.filledTonal(
                      tooltip: 'Volver',
                      onPressed: () => context.pop(),
                      icon: const Icon(Icons.arrow_back),
                    ),
                    const Spacer(),
                    IconButton.filledTonal(
                      tooltip: 'Leyenda de modos',
                      onPressed: () => showModeLegend(context),
                      icon: const Icon(Icons.layers_outlined),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
        sheetChildren: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.gutter),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.end,
                  spacing: AppSpacing.md,
                  children: [
                    NumText(
                      Fmt.duration(it.duration),
                      style: tt.displaySmall!.copyWith(
                        fontFeatures: AppTypography.tabular,
                      ),
                    ),
                    NumText(
                      'Llegas a las ${Fmt.time(it.arriveAt)}',
                      style: tt.titleMedium!.copyWith(
                        fontFeatures: AppTypography.tabular,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.xs),
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: AppSpacing.xs,
                  children: [
                    if (reduced)
                      Icon(Icons.school, size: 18, color: cs.tertiary),
                    NumText(
                      '${reduced ? 'Tarifa reducida' : 'Total'} ${Fmt.money(it.cost)} · '
                      '${it.transfers == 0 ? 'sin transbordos' : Fmt.plural(it.transfers, 'transbordo', 'transbordos')} · '
                      '${Fmt.distance(it.walkMeters)} a pie',
                      style: tt.bodyLarge!.copyWith(
                        color: reduced ? cs.tertiary : null,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.sm),
                ItineraryBadges(itinerary: it),
                if (it.usesUnverifiedData) ...[
                  const SizedBox(height: AppSpacing.sm),
                  const ApproxDataChip(text: 'Incluye datos aproximados'),
                ],
              ],
            ),
          ),
          const SectionHeader('Pasos'),
          LegTimeline(
            itinerary: it,
            originName: q.origin.name,
            destinationName: q.destination.name,
            network: network,
            reportsByLine: byLine,
            onLegTap: (i) =>
                _highlight.value = _highlight.value == i ? null : i,
          ),
          Padding(
            padding: const EdgeInsets.all(AppSpacing.gutter),
            child: Text(
              'Toca un paso para verlo en el mapa. Tiempos estimados según '
              'la frecuencia de cada línea.',
              style: tt.bodySmall,
            ),
          ),
        ],
        bottomBar: SizedBox(
          width: double.infinity,
          child: FilledButton.icon(
            onPressed: _start,
            icon: const Icon(Icons.play_arrow),
            label: const Text('Iniciar viaje'),
          ),
        ),
      ),
    );
  }
}

/// Legend: icon + pattern + name for each mode (DESIGN.md S4).
Future<void> showModeLegend(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    useSafeArea: true,
    isScrollControlled: true,
    builder: (context) {
      final tt = Theme.of(context).textTheme;
      return SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.only(bottom: AppSpacing.lg),
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.gutter,
              ),
              child: Text('Leyenda', style: tt.headlineSmall),
            ),
            for (final m in TransitModeStyle.modes)
              Builder(
                builder: (context) {
                  final s = TransitModeStyle.resolve(context, m);
                  return ListTile(
                    leading: ModeIconCircle(style: s),
                    title: Text(s.label),
                    trailing: SizedBox(
                      width: 64,
                      height: 12,
                      child: CustomPaint(painter: _PatternSample(s)),
                    ),
                  );
                },
              ),
          ],
        ),
      );
    },
  );
}

/// Drawn `[start, end]` segments of a dash [pattern] over [width].
///
/// A null / empty pattern, or one whose lengths are not all positive and
/// finite, draws a solid line (avoids an endless loop on 0-length dashes).
/// A non-positive or non-finite [width] draws nothing.
List<(double, double)> dashSegments(List<double>? pattern, double width) {
  if (!width.isFinite || width <= 0) return const [];
  if (pattern == null ||
      pattern.isEmpty ||
      pattern.any((d) => !d.isFinite || d <= 0)) {
    return [(0, width)];
  }
  final out = <(double, double)>[];
  var x = 0.0;
  for (var i = 0; x < width; i++) {
    final len = pattern[i % pattern.length];
    if (i.isEven) out.add((x, math.min(x + len, width)));
    x += len;
  }
  return out;
}

class _PatternSample extends CustomPainter {
  _PatternSample(this.style);

  final TransitModeStyle style;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = style.color
      ..strokeWidth = style.strokeWidth
      ..strokeCap = StrokeCap.butt;
    final y = size.height / 2;
    if (style.dotted) {
      for (double x = 2; x < size.width; x += 8) {
        canvas.drawCircle(Offset(x, y), style.strokeWidth / 2, p);
      }
      return;
    }
    for (final (a, b) in dashSegments(style.dashPattern, size.width)) {
      canvas.drawLine(Offset(a, y), Offset(b, y), p);
    }
  }

  @override
  bool shouldRepaint(_PatternSample old) => old.style.mode != style.mode;
}
