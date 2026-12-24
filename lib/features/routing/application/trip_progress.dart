import 'package:flutter/foundation.dart';
import 'package:latlong2/latlong.dart';

import '../../../core/widgets/formatters.dart';
import '../../../data/models/models.dart';
import '../domain/routing.dart';

/// Kind of [TripStep].
enum TripStepKind { walk, board, ride }

/// One actionable step of trip mode: reach [target].
@immutable
class TripStep {
  const TripStep({
    required this.kind,
    required this.legIndex,
    required this.target,
    this.remainingInLeg = 0,
  });

  final TripStepKind kind;
  final int legIndex;
  final Stop target;

  /// Ride steps: stops left until alighting, including this one.
  final int remainingInLeg;
}

/// Human texts for the instruction card.
@immutable
class TripInstruction {
  const TripInstruction({
    required this.title,
    required this.subtitle,
    required this.actionLabel,
    this.boardAt,
    this.nextStop,
    this.alightNext = false,
  });

  final String title;
  final String subtitle;
  final String actionLabel;

  /// Stop where the bus to take passes.
  final String? boardAt;
  final String? nextStop;

  /// True when the user must get off at the next stop.
  final bool alightNext;
}

String _place(Stop s) => switch (s.id) {
  'destination' => 'tu destino',
  'origin' => 'tu punto de partida',
  _ => s.name,
};

/// Line label: "Metro L1".
String lineLabel(TransitLine l) => l.shortName;

/// Splits an itinerary into steps (walk to X, board at Y, each stop passed).
/// Works without GPS: the user (or a simulator) advances manually.
class TripPlan {
  TripPlan(this.itinerary) : steps = _build(itinerary);

  final Itinerary itinerary;
  final List<TripStep> steps;

  static List<TripStep> _build(Itinerary it) {
    final out = <TripStep>[];
    for (var i = 0; i < it.legs.length; i++) {
      final leg = it.legs[i];
      if (leg.type == LegType.walk) {
        out.add(TripStep(kind: TripStepKind.walk, legIndex: i, target: leg.to));
      } else {
        if (i > 0 || !it.startsAboard) {
          out.add(
            TripStep(kind: TripStepKind.board, legIndex: i, target: leg.from),
          );
        }
        final stops = [...leg.intermediate, leg.to];
        for (var k = 0; k < stops.length; k++) {
          out.add(
            TripStep(
              kind: TripStepKind.ride,
              legIndex: i,
              target: stops[k],
              remainingInLeg: stops.length - k,
            ),
          );
        }
      }
    }
    return out;
  }

  int get length => steps.length;

  /// Where the traveller is before completing step [index].
  LatLng positionBefore(int index) {
    if (index <= 0) {
      return itinerary.legs.isEmpty
          ? const LatLng(0, 0)
          : itinerary.legs.first.from.position;
    }
    return steps[(index - 1).clamp(0, steps.length - 1)].target.position;
  }

  String _take(Leg leg) =>
      'Toma ${leg.line!.withArticle}'
      '${leg.towards == null ? '' : ' hacia ${leg.towards}'}';

  /// Short description of a leg ("Toma el Trole C4 hacia La Colón", "Camina
  /// 120 m"). It starts where the one before ends: that stop has just been
  /// named.
  String legHeadline(Leg leg) => leg.type == LegType.walk
      ? 'Camina ${Fmt.distance(leg.distanceMeters)} hasta ${_place(leg.to)}'
      : _take(leg);

  /// Instruction for step [index]; `index >= length` means arrived. With GPS,
  /// [metersLeft] and [timeLeft] are what is left of the leg.
  TripInstruction instruction(
    int index, {
    double? metersLeft,
    Duration? timeLeft,
    bool estimated = false,
  }) {
    if (index >= steps.length) {
      return TripInstruction(
        title: 'Llegaste a ${_place(itinerary.legs.last.to)}',
        subtitle: '',
        actionLabel: '',
      );
    }
    final step = steps[index];
    final leg = itinerary.legs[step.legIndex];
    switch (step.kind) {
      case TripStepKind.walk:
        return TripInstruction(
          title: 'Camina hasta ${_place(leg.to)}',
          subtitle:
              '${Fmt.distance(metersLeft ?? leg.distanceMeters)}, '
              '~${Fmt.minutes(timeLeft ?? leg.duration)} min',
          actionLabel: leg.to.id == 'destination'
              ? 'Ya llegué'
              : 'Llegué a ${leg.to.name}',
        );
      case TripStepKind.board:
        final headway = leg.line!.headway.minutesAt(leg.startTime).round();
        return TripInstruction(
          title: _take(leg),
          boardAt: leg.from.name,
          subtitle:
              'Pasa cada ~$headway min, espera ~${Fmt.minutes(leg.wait)} min',
          actionLabel: 'Ya me subí',
        );
      case TripStepKind.ride:
        final n = step.remainingInLeg;
        final perStop =
            leg.inMotion.inSeconds / (leg.stopCount == 0 ? 1 : leg.stopCount);
        final mins = ((timeLeft?.inSeconds ?? perStop * n) / 60).round().clamp(
          1,
          999,
        );
        return TripInstruction(
          title: 'Bájate en ${leg.to.name}',
          subtitle: switch ((n, estimated)) {
            (1, false) => 'En la próxima parada',
            (1, true) => 'Puede ser la próxima parada',
            (_, false) => 'En $n paradas, ~$mins min',
            (_, true) => 'En unas $n paradas, ~$mins min',
          },
          actionLabel: n == 1 ? 'Ya me bajé' : 'Siguiente parada',
          nextStop: n == 1 ? null : step.target.name,
          alightNext: n == 1 && !estimated,
        );
    }
  }

  /// What comes after the current step: where to get off while waiting,
  /// otherwise the next leg.
  String? nextLegHeadline(int index) {
    if (index >= steps.length) return null;
    final li = steps[index].legIndex;
    if (steps[index].kind == TripStepKind.board) {
      final leg = itinerary.legs[li];
      final n = leg.stopCount;
      return 'Bájate en ${leg.to.name}, '
          '${n == 1 ? 'la próxima parada' : 'a $n paradas'}';
    }
    final legs = itinerary.legs;
    // The last few metres on foot are not a step worth announcing
    // ("Camina menos de 10 m" while still on the bus).
    final lastHop =
        li + 2 == legs.length &&
        legs.last.type == LegType.walk &&
        legs.last.distanceMeters < 50;
    if (li + 1 >= legs.length || lastHop) {
      return 'Llegas a ${_place(legs.last.to)}';
    }
    return legHeadline(legs[li + 1]);
  }
}
