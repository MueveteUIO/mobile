import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/clock.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/widgets.dart';
import '../../../data/providers.dart';
import '../../live/application/live.dart';
import '../../live/presentation/line_status_view.dart';
import '../../map/vector/route_vector_map.dart';
import '../../map/vector/vector_map.dart';
import '../../map/presentation/widgets/map_layers.dart';
import '../../map/presentation/widgets/stop_sheet.dart';
import '../../planner/application/saved_places.dart';
import 'lines_screen.dart';

/// S8: Line detail: map of the shape + Paradas / Horarios / Tarifas.
class LineDetailScreen extends ConsumerWidget {
  const LineDetailScreen({super.key, required this.lineId});

  final String lineId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final net = ref.watch(transitNetworkProvider);
    return net.when(
      loading: () => Scaffold(
        appBar: AppBar(),
        body: const SkeletonList(count: 6, label: 'Cargando la línea'),
      ),
      error: (_, _) => Scaffold(
        appBar: AppBar(),
        body: Center(
          child: ErrorState(
            message: 'No pudimos leer los datos de líneas.',
            onRetry: () => ref.invalidate(transitNetworkProvider),
          ),
        ),
      ),
      data: (network) {
        final line = network.lineById[lineId];
        if (line == null) {
          return Scaffold(
            appBar: AppBar(),
            body: Center(
              child: ErrorState(
                message: 'Esta línea no existe en los datos.',
                retryLabel: 'Volver',
                onRetry: () =>
                    context.canPop() ? context.pop() : context.go('/lines'),
              ),
            ),
          );
        }
        // From a stop you can open another line: it starts from the top.
        return _LineDetail(
          key: ValueKey(line.id),
          line: line,
          network: network,
        );
      },
    );
  }
}

class _LineDetail extends ConsumerStatefulWidget {
  const _LineDetail({super.key, required this.line, required this.network});

  final TransitLine line;
  final TransitNetwork network;

  @override
  ConsumerState<_LineDetail> createState() => _LineDetailState();
}

class _LineDetailState extends ConsumerState<_LineDetail> {
  /// Which way the map and the stops show.
  bool _back = false;

  @override
  Widget build(BuildContext context) {
    final line = widget.line;
    final network = widget.network;
    final fav = ref.watch(
      favoriteLinesProvider.select((s) => s.contains(line.id)),
    );
    final style = line.mode.style(context);
    final tt = Theme.of(context).textTheme;
    final largeText = textGrowth(context, tt.titleSmall!.fontSize!) > 1.3;
    final mapHeight = (MediaQuery.sizeOf(context).height * 0.28).clamp(
      160.0,
      260.0,
    );
    return DefaultTabController(
      length: 3,
      child: Scaffold(
        appBar: AppBar(
          titleSpacing: 0,
          title: Row(
            children: [
              // A bus's badge is its name: once is enough.
              if (line.badge == null)
                ModeBadge.line(line)
              else
                ModeIconCircle(style: style, size: 32),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text(
                  line.shortName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          actions: [
            IconButton(
              tooltip: fav ? 'Quitar de favoritas' : 'Guardar como favorita',
              isSelected: fav,
              icon: const Icon(Icons.star_border),
              selectedIcon: Icon(Icons.star, color: style.color),
              onPressed: () =>
                  ref.read(favoriteLinesProvider.notifier).toggle(line.id),
            ),
          ],
        ),
        body: NestedScrollView(
          headerSliverBuilder: (context, _) => [
            SliverToBoxAdapter(
              child: SizedBox(
                height: mapHeight,
                child: _ShapeMap(line: line, network: network, back: _back),
              ),
            ),
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.gutter,
                  AppSpacing.sm,
                  AppSpacing.gutter,
                  0,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Letrero(
                      company:
                          line.badge ??
                          line.popularName ??
                          '${line.mode.label} ${line.code}',
                      route: line.sign ?? lineEnds(line, network),
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    if (line.sign == null)
                      Text(lineEnds(line, network), style: tt.titleMedium),
                    if (lineServiceSummary(line, ref.watch(clockProvider)())
                        case final service?)
                      NumText(
                        service,
                        style: tt.bodyMedium!.copyWith(
                          fontFeatures: AppTypography.tabular,
                        ),
                      ),
                    if (!line.hasExplicitShape || line.shapeInferred) ...[
                      const SizedBox(height: 4),
                      const ApproxDataChip(text: 'Recorrido estimado'),
                    ],
                    const SizedBox(height: AppSpacing.md),
                    LineStatusView(line: line, network: network),
                    const SizedBox(height: AppSpacing.sm),
                  ],
                ),
              ),
            ),
            for (final a
                in ref.watch(alertsProvider).value ?? const <ServiceAlert>[])
              if (a.lineIds.contains(line.id) ||
                  a.modes.contains(line.mode.key))
                SliverToBoxAdapter(child: AlertTile(a)),
            SliverToBoxAdapter(
              child: TabBar(
                // A third of the screen cuts the names when they are large.
                isScrollable: largeText,
                tabAlignment: largeText ? TabAlignment.start : null,
                tabs: const [
                  Tab(text: 'Paradas'),
                  Tab(text: 'Horarios'),
                  Tab(text: 'Tarifas'),
                ],
              ),
            ),
          ],
          body: TabBarView(
            children: [
              _StopsTab(
                line: line,
                network: network,
                back: _back,
                onTurn: (back) => setState(() => _back = back),
              ),
              _ScheduleTab(line: line),
              _FaresTab(line: line, network: network),
            ],
          ),
        ),
      ),
    );
  }
}

class _ShapeMap extends ConsumerWidget {
  const _ShapeMap({
    required this.line,
    required this.network,
    required this.back,
  });

  final TransitLine line;
  final TransitNetwork network;
  final bool back;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final stops = network.stopsOf(line, back: back);
    final style = line.mode.style(context);
    final cs = Theme.of(context).colorScheme;
    final shape = line.shapeOf(back: back);
    final pts = shape.isNotEmpty ? shape : [for (final s in stops) s.position];
    final label = 'Mapa del recorrido de ${line.displayName}';
    if (ref.watch(vectorMapsProvider)) {
      return Semantics(
        label: label,
        child: RouteVectorMap(
          // Joined stops are not a surveyed route: dotted, never solid.
          parts: [RoutePart(pts, style.color, walk: !line.hasExplicitShape)],
          stops: [for (final s in stops) (s.position, style.color)],
          padding: const EdgeInsets.all(24),
          interactive: false,
        ),
      );
    }
    return Semantics(
      label: label,
      child: LayoutBuilder(
        builder: (context, c) {
          final fit = fitPoints(
            pts,
            c.biggest,
            padding: const EdgeInsets.all(24),
          );
          return RepaintBoundary(
            child: AppMap(
              initialCenter: fit.center,
              initialZoom: fit.zoom,
              interactive: false,
              children: [
                ModeLinesLayer(
                  lines: [line],
                  highlightedLineId: line.id,
                  back: back,
                ),
                MarkerLayer(
                  markers: [
                    for (final s in stops)
                      Marker(
                        point: s.position,
                        width: 14,
                        height: 14,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: cs.surface,
                            border: Border.all(color: style.color, width: 3),
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _StopsTab extends StatelessWidget {
  const _StopsTab({
    required this.line,
    required this.network,
    required this.back,
    required this.onTurn,
  });

  final TransitLine line;
  final TransitNetwork network;
  final bool back;
  final ValueChanged<bool> onTurn;

  @override
  Widget build(BuildContext context) {
    final stops = network.stopsOf(line, back: back);
    final style = line.mode.style(context);
    final tt = Theme.of(context).textTheme;
    if (stops.isEmpty) {
      return const EmptyState(
        message: 'Esta línea no tiene paradas en los datos.',
      );
    }
    return ListView(
      padding: const EdgeInsets.only(bottom: AppSpacing.xl),
      children: [
        if (!line.oneWay && stops.length > 1)
          Padding(
            padding: const EdgeInsets.all(AppSpacing.gutter),
            child: SegmentedButton<bool>(
              segments: [
                ButtonSegment(
                  value: false,
                  label: Text(
                    'Hacia ${network.headingOf(line)}',
                    textAlign: TextAlign.center,
                  ),
                ),
                ButtonSegment(
                  value: true,
                  label: Text(
                    'Hacia ${network.headingOf(line, back: true)}',
                    textAlign: TextAlign.center,
                  ),
                ),
              ],
              selected: {back},
              showSelectedIcon: false,
              onSelectionChanged: (s) => onTurn(s.first),
            ),
          ),
        // The Metro comes back on its own track; a bus may not.
        if (back && !line.hasOwnReturn && line.mode != TransitMode.metro)
          const Padding(
            padding: EdgeInsets.fromLTRB(
              AppSpacing.gutter,
              0,
              AppSpacing.gutter,
              AppSpacing.sm,
            ),
            child: ApproxDataChip(text: 'Vuelta estimada'),
          ),
        for (var i = 0; i < stops.length; i++)
          Builder(
            builder: (context) {
              final s = stops[i];
              final others = [
                for (final l in network.linesAt(s.id))
                  if (l.id != line.id) l,
              ]..sort((a, b) => a.mode.index.compareTo(b.mode.index));
              return ListTile(
                leading: SizedBox(
                  width: 24,
                  child: Center(
                    child: Container(
                      width: i == 0 || i == stops.length - 1 ? 18 : 12,
                      height: i == 0 || i == stops.length - 1 ? 18 : 12,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: style.color,
                      ),
                    ),
                  ),
                ),
                title: NumText(s.name),
                subtitle: others.isEmpty
                    ? null
                    : Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Wrap(
                          spacing: 4,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text('Conexión:', style: tt.bodySmall),
                            for (final o in others.take(4)) ModeBadge.line(o),
                            // Up to 36 share a stop downtown: the stop's own
                            // sheet lists them all.
                            if (others.length > 4)
                              NumText(
                                '+${others.length - 4}',
                                style: tt.bodySmall!,
                              ),
                          ],
                        ),
                      ),
                onTap: () => showStopSheet(context, s),
              );
            },
          ),
      ],
    );
  }
}

class _ScheduleTab extends StatelessWidget {
  const _ScheduleTab({required this.line});

  final TransitLine line;

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    final sch = line.schedule;
    String w(ServiceWindow? s) =>
        s == null ? 'Sin servicio' : '${s.startLabel} – ${s.endLabel}';
    return ListView(
      padding: const EdgeInsets.only(bottom: AppSpacing.xl),
      children: [
        const SectionHeader('Horario de servicio'),
        ListTile(
          title: const Text('Lunes a viernes'),
          trailing: NumText(w(sch.weekday)),
        ),
        ListTile(
          title: const Text('Sábado'),
          trailing: NumText(w(sch.saturday)),
        ),
        ListTile(
          title: Text(sch.cityHolidays ? 'Domingo' : 'Domingo y feriados'),
          trailing: NumText(w(sch.sunday)),
        ),
        if (sch.cityHolidays)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.gutter,
              AppSpacing.xs,
              AppSpacing.gutter,
              AppSpacing.lg,
            ),
            child: NumText(
              'En feriado va con el horario del domingo, o con el del sábado '
              'si cae martes o viernes. El 1 de enero empieza a las 08:00.',
              style: tt.bodyMedium,
            ),
          ),
        const SectionHeader('Frecuencia'),
        ListTile(
          title: const Text('Hora pico'),
          subtitle: const NumText('06:00–09:00 y 16:30–19:30, entre semana'),
          trailing: NumText('cada ${line.headway.peakMin.round()} min'),
        ),
        ListTile(
          title: const Text('Resto del día'),
          trailing: NumText('cada ${line.headway.offPeakMin.round()} min'),
        ),
        Padding(
          padding: const EdgeInsets.all(AppSpacing.gutter),
          child: Text(
            'Frecuencias aproximadas: no son horarios exactos ni posición en '
            'tiempo real de los buses.',
            style: tt.bodySmall,
          ),
        ),
        _SourceFooter(line: line),
      ],
    );
  }
}

class _FaresTab extends ConsumerWidget {
  const _FaresTab({required this.line, required this.network});

  final TransitLine line;
  final TransitNetwork network;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = ref.watch(clockProvider)();
    final sections = line.sections;
    final bySection = sections?.appliesOn(now) ?? false;
    final fare = network.fareFor(line.mode, at: now);
    // A line with its own prices ahead does not follow the ones of its mode.
    final next = sections == null
        ? network.nextFareFor(line.mode, at: now)
        : null;
    final tt = Theme.of(context).textTheme;
    return ListView(
      padding: const EdgeInsets.only(bottom: AppSpacing.xl),
      children: [
        if (bySection)
          _SectionPrices(sections!)
        else if (fare == null)
          const EmptyState(message: 'No tenemos la tarifa de esta línea.')
        else ...[
          ListTile(
            leading: const Icon(Icons.payments_outlined),
            title: const Text('Tarifa general'),
            subtitle: fare.confirmed ? null : const Text('Por confirmar'),
            trailing: NumText(Fmt.money(fare.full), style: tt.titleMedium),
          ),
          ListTile(
            leading: const Icon(Icons.school_outlined),
            title: const Text('Tarifa reducida'),
            subtitle: const Text('Escuela, colegio y tercera edad'),
            trailing: NumText(Fmt.money(fare.reduced), style: tt.titleMedium),
          ),
          if (next?.validFrom case final from?)
            ListTile(
              leading: const Icon(Icons.event_outlined),
              title: NumText('Desde el ${Fmt.dayMonth(from)}'),
              subtitle: NumText('Reducida ${Fmt.money(next!.reduced)}'),
              trailing: NumText(Fmt.money(next.full), style: tt.titleMedium),
            ),
          if (fare.integratesWith.isNotEmpty)
            ListTile(
              leading: const Icon(Icons.sync_alt),
              title: const Text('Integración'),
              subtitle: Text(
                'Transbordo sin pago adicional con: '
                '${fare.integratesWith.map((m) => m.label).join(', ')}',
              ),
            ),
          if (sections?.validFrom case final from?) ...[
            SectionHeader('Desde el ${Fmt.dayMonth(from)}'),
            _SectionPrices(sections!),
          ],
        ],
        _SourceFooter(line: line),
      ],
    );
  }
}

/// What a line that charges by the stretch costs from where the rider gets on.
class _SectionPrices extends StatefulWidget {
  const _SectionPrices(this.sections);

  final SectionFares sections;

  @override
  State<_SectionPrices> createState() => _SectionPricesState();
}

class _SectionPricesState extends State<_SectionPrices> {
  int _from = 0;

  @override
  Widget build(BuildContext context) {
    final s = widget.sections;
    final tt = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.gutter,
        vertical: AppSpacing.sm,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!s.isFlat) ...[
            DropdownButtonFormField<int>(
              initialValue: _from,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Subes en'),
              items: [
                for (final (i, p) in s.points.indexed)
                  DropdownMenuItem(value: i, child: Text(p)),
              ],
              onChanged: (i) => setState(() => _from = i ?? 0),
            ),
            const SizedBox(height: AppSpacing.md),
          ],
          ExcludeSemantics(
            child: _PriceRow(
              name: s.isFlat ? '' : 'Bajas en',
              full: 'General',
              reduced: 'Reducida',
              style: tt.labelLarge!,
            ),
          ),
          for (final (i, p) in s.points.indexed)
            if (s.isFlat || i != _from)
              Semantics(
                container: true,
                label:
                    '$p: ${Fmt.moneySpoken(s.price(_from, i))}, '
                    'reducida '
                    '${Fmt.moneySpoken(s.price(_from, i, reducedFare: true))}',
                excludeSemantics: true,
                child: _PriceRow(
                  name: p,
                  full: Fmt.money(s.price(_from, i)),
                  reduced: Fmt.money(s.price(_from, i, reducedFare: true)),
                  style: tt.bodyLarge!,
                ),
              ),
        ],
      ),
    );
  }
}

class _PriceRow extends StatelessWidget {
  const _PriceRow({
    required this.name,
    required this.full,
    required this.reduced,
    required this.style,
  });

  final String name, full, reduced;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    final growth = textGrowth(context, style.fontSize!);
    Widget price(String text) => SizedBox(
      width: 76 * growth,
      child: NumText(text, style: style, textAlign: TextAlign.end),
    );
    final place = NumText(name, style: style);
    final prices = [price(full), price(reduced)];
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      // With large text the prices leave no room for a name beside them.
      child: growth > 1.4
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (name.isNotEmpty) place,
                Row(mainAxisAlignment: MainAxisAlignment.end, children: prices),
              ],
            )
          : Row(
              children: [
                Expanded(child: place),
                ...prices,
              ],
            ),
    );
  }
}

class _SourceFooter extends StatelessWidget {
  const _SourceFooter({required this.line});

  final TransitLine line;

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final checked = DateTime.tryParse(line.lastVerified ?? '');
    return Padding(
      padding: const EdgeInsets.all(AppSpacing.gutter),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (line.verified)
            Row(
              children: [
                Icon(Icons.verified_outlined, size: 18, color: cs.primary),
                const SizedBox(width: 6),
                Expanded(
                  child: NumText(
                    checked == null
                        ? 'Dato verificado'
                        : 'Dato verificado el ${Fmt.shortDate(checked)}',
                    style: tt.bodyMedium,
                  ),
                ),
              ],
            )
          else
            const ApproxDataChip(text: 'Dato por verificar'),
          if (line.operator != null) ...[
            const SizedBox(height: 4),
            Text('Operador: ${line.operator}', style: tt.bodySmall),
          ],
          if (line.notes case final notes?) ...[
            const SizedBox(height: AppSpacing.sm),
            NumText(notes, style: tt.bodyMedium),
          ],
          if (Uri.tryParse(line.source ?? '') case final uri?
              when uri.hasScheme)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton(
                style: TextButton.styleFrom(padding: EdgeInsets.zero),
                onPressed: () =>
                    launchUrl(uri, mode: LaunchMode.externalApplication),
                child: const Text('Ver la fuente'),
              ),
            ),
        ],
      ),
    );
  }
}
