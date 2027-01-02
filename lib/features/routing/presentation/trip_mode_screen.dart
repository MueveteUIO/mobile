import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/platform/share_text.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/widgets.dart';
import '../../../data/providers.dart';
import '../../live/domain/line_status.dart';
import '../../map/application/location_controller.dart';
import '../../map/presentation/widgets/map_layers.dart';
import '../../map/vector/vector_map.dart';
import '../../qa/application/qa_recorder.dart';
import '../../qa/presentation/qa_marks.dart';
import '../../reports/application/reports_controller.dart';
import '../../reports/presentation/correction_widgets.dart';
import '../../reports/presentation/report_widgets.dart';
import '../../tracking/application/live_trip.dart';
import '../../tracking/application/trip_alerts.dart';
import '../../tracking/application/trip_follower.dart';
import '../application/in_words.dart';
import '../application/places.dart';
import '../application/route_query.dart';
import '../application/trip_progress.dart';
import '../application/walk_words.dart';
import '../domain/routing_providers.dart';
import 'widgets/arrival_card.dart';
import 'widgets/itinerary_map.dart';
import 'widgets/leg_timeline.dart';
import 'widgets/trip_vector_map.dart';

/// Whether the "Simular avance" demo switch is offered. Never in a store
/// build: a rider who turns it on sees stops pass while the bus stands
/// still. Debug builds keep it, and a presentation build can opt in with
/// `--dart-define=MUEVETE_DEMO=true`.
const bool kTripDemo = kDebugMode || bool.fromEnvironment('MUEVETE_DEMO');

/// The trip the rider is on, step by step. The GPS moves it forward (the same
/// filtered stream as the home map, never a second one): stops pass when the
/// bus passes them, the route is made again when the rider leaves it, and the
/// rider is warned two stops before getting off and again at the last one.
/// It goes on with the screen off and with this one closed ([LiveTrip]): going
/// back leaves the trip running. Only without GPS is there a button to go to
/// the next step.
class TripModeScreen extends ConsumerStatefulWidget {
  const TripModeScreen({super.key});

  @override
  ConsumerState<TripModeScreen> createState() => _TripModeScreenState();
}

class _TripModeScreenState extends ConsumerState<TripModeScreen> {
  /// Still drawn while the screen closes, with the trip already over.
  LiveTrip? _last;

  @override
  Widget build(BuildContext context) {
    final trip = _last = ref.watch(liveTripProvider) ?? _last;
    return trip == null
        ? const Scaffold()
        : _Trip(key: ObjectKey(trip), trip: trip);
  }
}

class _Trip extends ConsumerStatefulWidget {
  const _Trip({super.key, required this.trip});

  final LiveTrip trip;

  @override
  ConsumerState<_Trip> createState() => _TripState();
}

class _TripState extends ConsumerState<_Trip> {
  LiveTrip get _trip => widget.trip;
  ModalRoute<Object?>? _route;
  bool _left = false;

  /// The rider said whether the bus stops somewhere.
  bool _corrected = false;

  /// The part of the map under the card and the sheet: the rider is drawn in
  /// the middle of the rest.
  final ValueNotifier<EdgeInsets> _covered = ValueNotifier(EdgeInsets.zero);
  final GlobalKey _card = GlobalKey();
  double _sheet = _sheetSize;

  /// Pulled all the way up, the sheet stops under the card: what to do now
  /// is never covered.
  double _maxSheet = AppSizes.sheetFull;

  /// Just what a trip needs, to leave the rest to the map.
  static const _sheetSize = 0.36;

  final MapController _map = MapController();
  late final Listenable _moved = Listenable.merge([_trip.gps, _trip.snapped]);
  late int _step = _trip.step;
  late int _reroutes = _trip.reroutes;
  Object? _spokenAt;
  String _spoken = '';

  @override
  void initState() {
    super.initState();
    _trip
      ..addListener(_onTrip)
      ..seen = _seen
      ..seenAgain();
    _measureAfterFrame();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _route = ModalRoute.of(context);
  }

  /// Not with another screen on top.
  bool _seen() => mounted && (_route?.isCurrent ?? false);

  @override
  void dispose() {
    _trip.removeListener(_onTrip);
    _covered.dispose();
    _map.dispose();
    super.dispose();
  }

  void _onTrip() {
    if (_trip.step != _step) {
      _step = _trip.step;
      try {
        _map.move(_trip.position, 16);
      } catch (_) {}
    }
    if (_trip.reroutes != _reroutes) {
      _reroutes = _trip.reroutes;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Nueva ruta desde donde estás')),
      );
    }
    setState(() {});
  }

  void _measureAfterFrame() =>
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _measure();
        if (!mounted) return;
        final height = MediaQuery.sizeOf(context).height;
        final room = 1 - (_covered.value.top + AppSpacing.md) / height;
        final max = room.clamp(AppSizes.sheetHalf, AppSizes.sheetFull);
        if (max != _maxSheet) setState(() => _maxSheet = max);
      });

  void _measure() {
    if (!mounted) return;
    final height = MediaQuery.sizeOf(context).height;
    final card = _card.currentContext?.findRenderObject();
    _covered.value = EdgeInsets.only(
      top: card is RenderBox && card.hasSize
          ? card.localToGlobal(Offset(0, card.size.height)).dy
          : 0,
      // With the sheet over the whole map there is no middle to look for.
      bottom: height * math.min(_sheet, AppSizes.sheetHalf),
    );
  }

  void _share() => shareText(
    context,
    arrivalInWords(
      _trip.itinerary,
      to: _trip.query.destination,
      at: _trip.done ? null : _trip.live?.arrival ?? _trip.itinerary.arriveAt,
      leg: _trip.follower.current?.legIndex,
    ),
  );

  /// A new search from here to the same place, without [avoid]. This trip goes
  /// on until another one starts.
  void _replan({TransitLine? avoid}) {
    final query = _trip.query;
    context.push(
      RouteQuery(
        origin: Place.left(
          _trip.gps.value ?? _trip.plan.positionBefore(_trip.step),
        ),
        destination: query.destination,
        avoid: [if (query.avoid.isNotEmpty) query.avoid, ?avoid?.id].join(','),
      ).location(),
    );
  }

  /// The trip goes on, unless it is over.
  void _leave() {
    if (_left) return;
    _left = true;
    context.canPop() ? context.pop() : context.go('/');
  }

  void _finish() => ref.read(liveTripProvider.notifier).end();

  @override
  Widget build(BuildContext context) {
    ref.listen(liveTripProvider, (_, now) {
      if (now != null) return;
      // The next trip already knows what was said on this one.
      if (_corrected) ref.invalidate(networkGraphProvider);
      _leave();
    });
    final step = _trip.follower.current;
    final live = _trip.live;
    final here = live != null && live.legIndex == step?.legIndex;
    final ins = _trip.instruction;
    final wrong = _trip.follower.wrongBus;
    final note = _trip.follower.detour
        ? 'El bus va por otra calle'
        // Until there is a new plan, the card itself says it.
        : wrong != null && !_trip.follower.lost
        ? wrongBusWords(wrong)
        : _trip.leavesLater;
    final leg = step == null ? null : _trip.itinerary.legs[step.legIndex];
    final lineId = leg?.line?.id;
    final tt = Theme.of(context).textTheme;
    final early = _trip.early;
    final style = leg == null || early ? null : legStyle(context, leg);
    final prepare = _trip.follower.alert?.cue == TripCue.prepare;
    // TalkBack and VoiceOver read the card when it changes: on every step
    // and every 100 m on foot, not with every fix.
    final moment = (
      _trip.step,
      ins.title,
      note,
      ins.atTurn,
      ins.alightNext,
      prepare,
      here && step?.kind == TripStepKind.walk
          ? (live.metersLeftInLeg / 100).ceil()
          : 0,
    );
    if (moment != _spokenAt) {
      _spokenAt = moment;
      _spoken = [
        if (prepare) 'Prepárate para bajar',
        ins.title,
        if (ins.route case final route?) 'Ruta $route',
        if (ins.boardAt case final stop?) 'En $stop',
        if (ins.subtitle.isNotEmpty) ins.subtitle,
        if (!ins.alightNext) ?ins.nextWords,
        ?ins.goal,
        ?note,
      ].join('. ');
    }
    final next = _trip.plan.nextLegHeadline(_trip.step);
    final line = leg?.line;
    final waited = _trip.waited;
    return PopScope(
      onPopInvokedWithResult: (popped, _) {
        ref.read(reportsControllerProvider.notifier).flush();
        if (!popped) return;
        _left = true;
        // Nothing left to follow.
        if (_trip.done) _finish();
      },
      child: Scaffold(
        body: MapSheetLayout(
          initialSize: _sheetSize,
          minSize: _sheetSize,
          maxSize: _maxSheet,
          onSizeChanged: (size) {
            _sheet = size;
            _measure();
          },
          map: ref.watch(vectorMapsProvider)
              ? TripVectorMap(
                  itinerary: _trip.itinerary,
                  legIndex: step?.legIndex,
                  step: _trip.step,
                  position: () => _trip.position,
                  along: () {
                    final live = _trip.live;
                    return live != null &&
                            live.onRoute &&
                            live.legIndex == step?.legIndex
                        ? live.alongLeg
                        : null;
                  },
                  course: () => ref.read(locationControllerProvider).heading,
                  listenable: _moved,
                  covered: _covered,
                  whole: early,
                )
              : ValueListenableBuilder(
                  valueListenable: _covered,
                  builder: (context, covered, _) => ItineraryMap(
                    itinerary: _trip.itinerary,
                    animate: false,
                    controller: _map,
                    padding: EdgeInsets.fromLTRB(
                      32,
                      48,
                      32,
                      MediaQuery.sizeOf(context).height * _sheetSize + 32,
                    ),
                    creditsCorner: Alignment.bottomLeft,
                    creditsMargin: EdgeInsets.fromLTRB(
                      AppSpacing.gutter,
                      0,
                      AppSpacing.gutter,
                      covered.bottom + AppSpacing.gutter,
                    ),
                    extraLayers: [
                      ListenableBuilder(
                        listenable: _moved,
                        builder: (context, _) => UserLocationLayer(
                          simulated: _trip.gps.value == null
                              ? _trip.position
                              : null,
                          snapped: _trip.snapped.value,
                        ),
                      ),
                    ],
                  ),
                ),
          overlays: [
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: SafeArea(
                bottom: false,
                child: Padding(
                  padding: const EdgeInsets.all(AppSpacing.gutter),
                  child: NotificationListener<SizeChangedLayoutNotification>(
                    onNotification: (_) {
                      _measureAfterFrame();
                      return true;
                    },
                    child: SizeChangedLayoutNotifier(
                      key: _card,
                      child: _trip.done
                          ? ArrivalCard(title: ins.title, spoken: _spoken)
                          : _InstructionCard(
                              instruction: ins,
                              spoken: _spoken,
                              prepare: prepare,
                              note: note,
                              style: style,
                            ),
                    ),
                  ),
                ),
              ),
            ),
          ],
          sheetChildren: [
            // What needs an answer goes first, in sight without dragging.
            if (_trip.noWay)
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.gutter,
                  0,
                  AppSpacing.gutter,
                  AppSpacing.lg,
                ),
                child: FilledButton.tonalIcon(
                  onPressed: _replan,
                  icon: const Icon(Icons.alt_route),
                  label: const Text('Te saliste de la ruta. Buscar otra'),
                ),
              ),
            if (step != null &&
                line != null &&
                leg != null &&
                waited >= suspiciousWait(leg.wait))
              _LongWait(
                line: line,
                minutes: waited,
                onReport: () => sendReportWithFeedback(
                  context,
                  ref,
                  type: ReportType.noPasa,
                  position: step.target.position,
                  lineId: line.id,
                  stopId: step.target.id,
                  waitedMin: waited,
                ),
                onReplan: () => _replan(avoid: line),
              ),
            if (step != null &&
                step.kind == TripStepKind.board &&
                step.target.approx)
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.gutter,
                  0,
                  AppSpacing.gutter,
                  AppSpacing.lg,
                ),
                child: StopQuestion(
                  key: ValueKey(step.target.id),
                  stop: step.target,
                  line: line,
                  onAnswer: () => _corrected = true,
                ),
              ),
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.gutter,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: NumText(_trip.arrivalText, style: tt.titleLarge),
                      ),
                      IconButton(
                        tooltip: _trip.done
                            ? 'Avisar que llegaste'
                            : 'Compartir tu llegada',
                        onPressed: _share,
                        icon: Icon(Icons.adaptive.share),
                      ),
                    ],
                  ),
                  if (_trip.totals case final totals?)
                    NumText(totals, style: tt.bodyLarge),
                  if (_trip.manual) Text(_trip.whyManual, style: tt.bodyMedium),
                  if (!_trip.done) ...[
                    const SizedBox(height: AppSpacing.xs),
                    Semantics(
                      label: 'Progreso del viaje',
                      value: 'Paso ${_trip.step + 1} de ${_trip.plan.length}',
                      excludeSemantics: true,
                      child: LinearProgressIndicator(
                        value: _trip.step / _trip.plan.length,
                      ),
                    ),
                  ],
                  if (next != null) ...[
                    const SizedBox(height: AppSpacing.sm),
                    NumText('Siguiente: $next', style: tt.bodyLarge),
                  ],
                ],
              ),
            ),
            if (lineId != null) ...[
              SectionHeader(
                _trip.underground ? '¿Cómo va el Metro?' : '¿Cómo va tu bus?',
              ),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.gutter,
                ),
                child: Row(
                  children: [
                    for (final t
                        in step?.kind == TripStepKind.board
                            ? kWaitingReports
                            : _trip.underground
                            ? kMetroReports
                            : kRidingReports)
                      // The wait is known only once it has lasted.
                      if (t != ReportType.noPasa || waited > 0)
                        Padding(
                          padding: const EdgeInsets.only(right: AppSpacing.sm),
                          child: ReportChip(
                            type: t,
                            label: _trip.underground && t == ReportType.lleno
                                ? 'Muy lleno'
                                : null,
                            lineId: lineId,
                            onPressed: () => sendReportWithFeedback(
                              context,
                              ref,
                              type: t,
                              position: _trip.position,
                              lineId: lineId,
                              stopId: step?.target.id,
                              waitedMin: t == ReportType.noPasa ? waited : null,
                            ),
                          ),
                        ),
                  ],
                ),
              ),
            ],
            if (ref.watch(qaEnabledProvider)) const QaMarks(),
            if (step != null)
              Padding(
                padding: const EdgeInsets.only(top: AppSpacing.md),
                child: LegTimeline(
                  itinerary: _trip.itinerary,
                  originName: _trip.query.origin.spoken,
                  destinationName: _trip.query.destination.spoken,
                  currentLeg: step.legIndex,
                  along: here ? live.alongLeg : 0,
                  stopsLeft: step.kind == TripStepKind.ride
                      ? step.remainingInLeg
                      : null,
                  delay:
                      live?.arrival.difference(_trip.itinerary.arriveAt) ??
                      Duration.zero,
                ),
              ),
            if (kTripDemo && !_trip.done)
              SwitchListTile.adaptive(
                value: _trip.simulated,
                onChanged: _trip.simulate,
                title: const Text('Simular avance'),
              ),
          ],
          bottomBar: Row(
            children: [
              if (!_trip.done) ...[
                IconButton.outlined(
                  tooltip: 'Minimizar el viaje',
                  onPressed: _leave,
                  icon: const Icon(Icons.keyboard_arrow_down),
                ),
                const SizedBox(width: AppSpacing.sm),
              ],
              if (_trip.manual) ...[
                IconButton.outlined(
                  tooltip: 'Terminar viaje',
                  onPressed: _finish,
                  icon: const Icon(Icons.close),
                ),
                const SizedBox(width: AppSpacing.sm),
              ],
              Expanded(
                child: _trip.manual
                    ? FilledButton(
                        onPressed: _trip.advance,
                        child: Text(
                          ins.actionLabel,
                          textAlign: TextAlign.center,
                        ),
                      )
                    : _trip.done
                    ? FilledButton(
                        onPressed: _finish,
                        child: const Text('Terminar viaje'),
                      )
                    : OutlinedButton(
                        onPressed: _finish,
                        child: const Text('Terminar viaje'),
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// What to do now, over the map. Quito red is "alert" (Flag Roles): the card
/// turns red only for "get off now", always with its own icon and words.
class _InstructionCard extends StatelessWidget {
  const _InstructionCard({
    required this.instruction,
    required this.spoken,
    required this.prepare,
    required this.note,
    required this.style,
  });

  final TripInstruction instruction;

  /// For TalkBack and VoiceOver, which read it when it changes.
  final String spoken;

  /// Two stops left.
  final bool prepare;

  /// What is odd about this bus: it left its route, or is not theirs.
  final String? note;

  /// Of the current leg; null before the trip.
  final TransitModeStyle? style;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final getOff = instruction.alightNext;
    final fg = getOff ? cs.onSecondaryContainer : cs.onPrimaryContainer;
    return Semantics(
      liveRegion: true,
      container: true,
      label: spoken,
      excludeSemantics: true,
      child: Material(
        color: getOff ? cs.secondaryContainer : cs.primaryContainer,
        borderRadius: AppRadii.card,
        elevation: AppElevation.level2,
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (getOff)
                Icon(Icons.notifications_active, color: fg, size: 32)
              else if (instruction.turn case final turn?)
                Icon(walkIcon(turn), color: fg, size: 40)
              else if (style case final style?)
                ModeIconCircle(style: style)
              else
                Icon(Icons.schedule, color: fg, size: 32),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (prepare)
                      Padding(
                        padding: const EdgeInsets.only(bottom: AppSpacing.xs),
                        child: Row(
                          children: [
                            Icon(Icons.notifications_none, size: 18, color: fg),
                            const SizedBox(width: AppSpacing.xs),
                            Flexible(
                              child: Text(
                                'Prepárate para bajar',
                                style: tt.labelLarge!.copyWith(color: fg),
                              ),
                            ),
                          ],
                        ),
                      ),
                    NumText(
                      instruction.title,
                      style: tt.titleLarge!.copyWith(color: fg),
                    ),
                    if (instruction.route case final route?)
                      NumText(
                        'Ruta $route',
                        style: tt.titleMedium!.copyWith(color: fg),
                      ),
                    if (instruction.boardAt case final stop?)
                      NumText(
                        'En $stop',
                        style: tt.titleMedium!.copyWith(color: fg),
                      ),
                    if (instruction.subtitle.isNotEmpty)
                      NumText(
                        instruction.subtitle,
                        style: tt.titleMedium!.copyWith(
                          color: fg,
                          fontFeatures: AppTypography.tabular,
                        ),
                      ),
                    if (instruction.nextWords case final next? when !getOff)
                      NumText(next, style: tt.bodyMedium!.copyWith(color: fg)),
                    if (instruction.goal case final goal?)
                      NumText(goal, style: tt.bodyMedium!.copyWith(color: fg)),
                    if (note case final note?)
                      NumText(note, style: tt.bodyMedium!.copyWith(color: fg)),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The bus is taking too long: say so, and offer the way out.
class _LongWait extends StatelessWidget {
  const _LongWait({
    required this.line,
    required this.minutes,
    required this.onReport,
    required this.onReplan,
  });

  final TransitLine line;
  final int minutes;
  final VoidCallback? onReport;
  final VoidCallback onReplan;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(
      AppSpacing.gutter,
      0,
      AppSpacing.gutter,
      AppSpacing.lg,
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          liveRegion: true,
          child: NumText(
            'Llevas $minutes min y ${line.badgeLabel} no llega',
            style: Theme.of(context).textTheme.titleMedium,
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.sm,
          children: [
            FilledButton.tonal(
              onPressed: onReplan,
              child: const Text('Ir por otra ruta'),
            ),
            if (onReport != null)
              OutlinedButton(
                onPressed: onReport,
                child: const Text('Avisar que no pasa'),
              ),
          ],
        ),
      ],
    ),
  );
}
