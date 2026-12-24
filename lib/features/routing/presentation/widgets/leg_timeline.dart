import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/clock.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/app_tokens.dart';
import '../../../../core/widgets/widgets.dart';
import '../../../../data/models/models.dart';
import '../../domain/routing.dart';
import 'itinerary_map.dart';

String _placeName(Stop s, String originName, String destinationName) =>
    switch (s.id) {
      'origin' => originName,
      'destination' => destinationName,
      _ => s.name,
    };

/// Vertical list of steps (DESIGN.md › S4: Detalle del itinerario).
class LegTimeline extends ConsumerWidget {
  const LegTimeline({
    super.key,
    required this.itinerary,
    required this.originName,
    required this.destinationName,
    this.reportsByLine = const {},
    this.onLegTap,
    this.currentLeg,
    this.delay = Duration.zero,
  });

  final Itinerary itinerary;
  final String originName;
  final String destinationName;
  final Map<String, List<UserReport>> reportsByLine;
  final ValueChanged<int>? onLegTap;

  /// The leg the rider is on: only what is ahead is listed. A walk under way
  /// is left out, the instruction card already counts it down.
  final int? currentLeg;

  /// How late the trip runs against [itinerary].
  final Duration delay;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final it = itinerary;
    final cs = Theme.of(context).colorScheme;
    final walk = TransitModeStyle.resolve(context, 'walk');
    // With one bus the total already says it.
    final rides = it.legs.where((l) => l.type == LegType.ride).length;
    final rows = <Widget>[
      if (currentLeg == null)
        _Row(
          icon: _Dot(color: cs.primary, hollow: true),
          connector: it.legs.isEmpty ? null : legStyle(context, it.legs.first),
          dotted: it.legs.isNotEmpty && it.legs.first.type == LegType.walk,
          time: Fmt.time(it.departAt),
          title: _rich(context, 'Sal', ' de $originName'),
        ),
    ];
    for (var i = currentLeg ?? 0; i < it.legs.length; i++) {
      final leg = it.legs[i];
      if (i == currentLeg && leg.type == LegType.walk) continue;
      final s = legStyle(context, leg);
      final to = _placeName(leg.to, originName, destinationName);
      Widget row;
      if (leg.type == LegType.walk) {
        final transfer = i > 0 && i < it.legs.length - 1;
        // The stop is the destination (or the origin): a few metres of
        // "walking" is noise, the next row already says where you are.
        if (!transfer && leg.distanceMeters < 15) continue;
        row = _Row(
          icon: ModeIconCircle(style: walk, size: 24),
          connector: walk,
          dotted: true,
          title: _rich(
            context,
            'Camina',
            ' ${Fmt.distance(leg.distanceMeters)} '
                '(${Fmt.minutes(leg.duration)} min) hasta $to'
                '${transfer ? ' y haz transbordo' : ''}',
          ),
          children: [
            if (leg.isUphill)
              NumText(
                'Subes ${Fmt.distance(leg.climbMeters)}',
                style: Theme.of(context).textTheme.bodyMedium!
                    .copyWith(color: cs.onSurfaceVariant),
              ),
          ],
        );
      } else {
        final line = leg.line!;
        final dir = leg.towards;
        final headway = line.headway.minutesAt(leg.startTime).round();
        final reports = reportsByLine[line.id] ?? const <UserReport>[];
        // Already on it, and which line it is may be a guess.
        final aboard = i == 0 && it.startsAboard;
        row = _Row(
          icon: ModeIconCircle(style: s),
          connector: s,
          time: i == currentLeg
              ? null
              : Fmt.time(leg.startTime.add(leg.wait + delay)),
          title: aboard
              ? _rich(context, 'Sigue', ' en el bus hasta $to')
              : _rich(
                  context,
                  'Toma',
                  // After a walk the stop has just been named.
                  ' ${line.withArticle}${dir == null ? '' : ' hacia $dir'}'
                      '${i > 0 && it.legs[i - 1].type == LegType.walk ? '' : ' en ${leg.from.name}'}',
                ),
          children: [
            NumText(
              '${Fmt.plural(leg.stopCount, 'parada', 'paradas')} en '
              '${Fmt.minutes(leg.inMotion)} min'
              '${aboard ? '' : '. Pasa cada $headway min'}'
              '${leg.wait > Duration.zero ? ', espera ~${Fmt.minutes(leg.wait)} min' : ''}',
              style: Theme.of(context).textTheme.bodyMedium!
                  .copyWith(color: cs.onSurfaceVariant),
            ),
            if (rides > 1 && !aboard)
              NumText(
                leg.cost > 0
                    ? 'Pagas ${Fmt.money(leg.cost)}'
                    : 'No vuelves a pagar',
                style: Theme.of(context).textTheme.bodyMedium!
                    .copyWith(color: cs.onSurfaceVariant),
              ),
            if (leg.alternatives.isNotEmpty) ...[
              const SizedBox(height: 6),
              Semantics(
                label:
                    'También te sirve: '
                    '${leg.alternatives.map((l) => l.badgeLabel).join(', ')}',
                excludeSemantics: true,
                child: Wrap(
                  spacing: 4,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      'También te sirve',
                      style: Theme.of(context).textTheme.labelMedium,
                    ),
                    for (final a in leg.alternatives.take(4)) ModeBadge.line(a),
                  ],
                ),
              ),
            ],
            if (!line.verified) ...[
              const SizedBox(height: 4),
              const ApproxDataChip(),
            ],
            if (reports.isNotEmpty) ...[
              const SizedBox(height: 4),
              Wrap(
                spacing: 4,
                runSpacing: 4,
                children: [
                  for (final t in {for (final r in reports) r.type})
                    ReportTypeTag(
                      type: t,
                      trailing: Fmt.ago(
                        reports.firstWhere((r) => r.type == t).createdAt,
                        ref.watch(clockProvider)(),
                      ),
                    ),
                ],
              ),
            ],
            if (leg.intermediate.isNotEmpty)
              _StopsExpander(stops: leg.intermediate),
            const SizedBox(height: 4),
            _rich(
              context,
              'Bájate',
              ' en ${leg.to.name} a las ${Fmt.eta(leg.endTime.add(delay))}',
            ),
          ],
        );
      }
      rows.add(
        Semantics(
          button: onLegTap != null,
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: onLegTap == null ? null : () => onLegTap!(i),
              child: row,
            ),
          ),
        ),
      );
    }
    rows.add(
      _Row(
        icon: Icon(Icons.location_on, color: cs.secondary, size: 28),
        time: Fmt.eta(it.arriveAt.add(delay)),
        title: _rich(context, 'Llegas', ' a $destinationName'),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: rows,
    );
  }

  Widget _rich(BuildContext context, String verb, String rest) {
    final base = Theme.of(context).textTheme.bodyLarge!;
    return Text.rich(
      TextSpan(
        children: [
          TextSpan(
            text: verb,
            style: base.copyWith(fontWeight: FontWeight.w700),
          ),
          Numerals.span(rest, base),
        ],
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({
    required this.icon,
    required this.title,
    this.connector,
    this.dotted = false,
    this.time,
    this.children = const [],
  });

  final Widget icon;
  final Widget title;
  final TransitModeStyle? connector;
  final bool dotted;
  final String? time;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.gutter),
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              width: 40,
              child: Column(
                children: [
                  const SizedBox(height: 8),
                  SizedBox(height: 32, child: Center(child: icon)),
                  if (connector != null)
                    Expanded(
                      child: CustomPaint(
                        painter: _ConnectorPainter(
                          color: connector!.color,
                          dotted: dotted,
                        ),
                        child: const SizedBox(width: 4),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (time != null)
                      NumText(
                        time!,
                        style: tt.titleMedium!.copyWith(
                          fontFeatures: AppTypography.tabular,
                        ),
                      ),
                    title,
                    if (children.isNotEmpty) const SizedBox(height: 4),
                    ...children,
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ConnectorPainter extends CustomPainter {
  _ConnectorPainter({required this.color, required this.dotted});

  final Color color;
  final bool dotted;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 4
      ..strokeCap = StrokeCap.round;
    final x = size.width / 2;
    if (!dotted) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), paint);
      return;
    }
    for (double y = 4; y < size.height; y += 10) {
      canvas.drawCircle(Offset(x, y), 2, paint);
    }
  }

  @override
  bool shouldRepaint(_ConnectorPainter old) =>
      old.color != color || old.dotted != dotted;
}

class _Dot extends StatelessWidget {
  const _Dot({required this.color, this.hollow = false});

  final Color color;
  final bool hollow;

  @override
  Widget build(BuildContext context) => Container(
    width: 16,
    height: 16,
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      color: hollow ? Theme.of(context).colorScheme.surface : color,
      border: Border.all(color: color, width: 4),
    ),
  );
}

class _StopsExpander extends StatefulWidget {
  const _StopsExpander({required this.stops});

  final List<Stop> stops;

  @override
  State<_StopsExpander> createState() => _StopsExpanderState();
}

class _StopsExpanderState extends State<_StopsExpander> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    return AnimatedSize(
      duration: AppMotion.of(context, AppDurations.medium),
      alignment: Alignment.topLeft,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextButton.icon(
            onPressed: () => setState(() => _open = !_open),
            icon: Icon(_open ? Icons.expand_less : Icons.expand_more),
            label: Text(_open ? 'Ocultar paradas' : 'Ver paradas'),
          ),
          if (_open)
            for (final s in widget.stops)
              Padding(
                padding: const EdgeInsets.only(left: 8, bottom: 4),
                child: NumText(s.name, style: tt.bodyMedium),
              ),
        ],
      ),
    );
  }
}
