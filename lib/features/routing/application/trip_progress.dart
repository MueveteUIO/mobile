import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:latlong2/latlong.dart';

import '../../../core/widgets/formatters.dart';
import '../../../data/models/models.dart';
import '../domain/routing.dart';
import 'walk_words.dart';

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
    this.route,
    this.nextStop,
    this.counted = true,
    this.alightNext = false,
    this.turn,
    this.turnIn = 0,
    this.goal,
    this.aloud,
  });

  final String title;
  final String subtitle;
  final String actionLabel;

  /// Stop where the bus to take passes.
  final String? boardAt;

  /// From where to where it goes, as its sign says.
  final String? route;
  final String? nextStop;

  /// Whether [nextStop] is the next one for sure, see [Leg.countsStops].
  final bool counted;

  /// What to say of [nextStop].
  String? get nextWords => switch (nextStop) {
    null => null,
    final stop when counted => 'Próxima parada: $stop',
    final stop => 'Antes pasas por $stop',
  };

  /// True when it is time to get off.
  final bool alightNext;

  /// The corner that [title] is about, on foot, and the metres left to it.
  final WalkStep? turn;
  final double turnIn;

  /// Where the walk of [turn] ends, and what is left of it.
  final String? goal;

  /// What to hear about [turn], once it is time to.
  final String? aloud;

  /// Whether the rider is at that corner, as far as a GPS can tell.
  bool get atTurn => turn != null && turnIn < _atCorner;
}

/// Metres from a corner that are the corner.
const double _atCorner = 15;

/// Metres from a corner at which to hear about it: half a minute on foot.
const double _hearCorner = 40;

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

  /// [beside] the sign of the bus, its company is enough.
  String _take(Leg leg, {bool beside = false}) =>
      'Toma ${beside ? leg.line!.withArticleBesideSign : leg.line!.withArticle}'
      '${leg.towards == null ? '' : ' hacia ${leg.towards}'}';

  /// Short description of a leg ("Toma el Trole C4 hacia La Colón", "Camina
  /// 120 m"). It starts where the one before ends: that stop has just been
  /// named.
  String legHeadline(Leg leg) => leg.type == LegType.walk
      ? 'Camina ${Fmt.distance(leg.distanceMeters)} hasta ${_place(leg.to)}'
      : _take(leg);

  /// The next corner to turn at, [along] metres into the walk of [leg]; at
  /// the start, which way to go. Null on the last street, and where the
  /// streets are not known.
  TripInstruction? _corner(Leg leg, double along, {required String left}) {
    final steps = leg.steps;
    if (steps.length < 2) return null;
    final goal = 'Hasta ${_place(leg.to)}, $left';
    String lower(String s) => s[0].toLowerCase() + s.substring(1);
    if (along < 30 && steps[1].along - along > _atCorner) {
      return TripInstruction(
        title: walkWords(steps.first),
        subtitle:
            'En ${Fmt.distance(steps[1].along - along)} '
            '${lower(walkWords(steps[1]))}',
        actionLabel: _there(leg),
        turn: steps.first,
        turnIn: steps[1].along - along,
        goal: goal,
        aloud: walkWords(steps.first),
      );
    }
    // A few metres past the corner is still the corner.
    final i = steps.indexWhere((s) => s.along > along - 10, 1);
    if (i < 0) return null;
    final next = steps[i], ahead = math.max(0.0, next.along - along);
    final then = i + 1 < steps.length && next.meters < 40
        ? switch (steps[i + 1].turn) {
            WalkTurn.left => ', y enseguida a la izquierda',
            WalkTurn.right => ', y enseguida a la derecha',
            _ => '',
          }
        : '';
    final beside = besideWords(next);
    return TripInstruction(
      title: walkWords(next),
      subtitle:
          '${ahead < _atCorner ? 'Aquí' : 'En ${Fmt.distance(ahead)}'}'
          '${beside == null ? '' : ', $beside'}$then',
      actionLabel: _there(leg),
      turn: next,
      turnIn: ahead,
      goal: goal,
      aloud: switch (cornerWords(next)) {
        _ when ahead > _hearCorner => null,
        // The street only changes its name.
        _ when next.turn == WalkTurn.straight && next.way == WalkWay.street =>
          null,
        final words when ahead < _atCorner => '$words$then',
        final words => 'En ${Fmt.distance(ahead)}, ${lower(words)}$then',
      },
    );
  }

  String _there(Leg leg) =>
      leg.to.id == 'destination' ? 'Ya llegué' : 'Llegué a ${leg.to.name}';

  /// Instruction for step [index]; `index >= length` means arrived. With GPS,
  /// [metersLeft] and [timeLeft] are what is left of the leg, and [along] what
  /// is behind. [near] is whether the stop to get off at is, when more is
  /// known than how many are left.
  TripInstruction instruction(
    int index, {
    double? along,
    double? metersLeft,
    Duration? timeLeft,
    bool estimated = false,
    bool? near,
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
        final metres = Fmt.distance(metersLeft ?? leg.distanceMeters);
        final time = '~${Fmt.minutes(timeLeft ?? leg.duration)} min';
        final corner = along == null
            ? null
            : _corner(
                leg,
                along,
                // To the end of the trip, the hour of arrival already says it.
                left: leg.to.id == 'destination' ? metres : '$metres, $time',
              );
        if (corner != null) return corner;
        final last = leg.steps.lastOrNull;
        // By which street, once it is the only one left.
        final street = along != null || leg.steps.length == 1
            ? last?.street
            : null;
        return TripInstruction(
          title: 'Camina hasta ${_place(leg.to)}',
          subtitle:
              '$metres'
              '${street == null ? '' : ' por ${streetWords(street)}'}, $time',
          actionLabel: _there(leg),
        );
      case TripStepKind.board:
        final headway = leg.line!.headway.minutesAt(leg.startTime).round();
        return TripInstruction(
          title: _take(leg, beside: true),
          boardAt: leg.from.name,
          route: leg.line!.sign,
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
        final close = near ?? n == 1;
        return TripInstruction(
          title: 'Bájate en ${leg.to.name}',
          subtitle: switch ((n, estimated)) {
            (_, true) when close => 'Puede ser la próxima parada',
            _ when !leg.countsStops => 'En ~$mins min',
            (1, _) when close => 'En la próxima parada',
            (1, _) => 'En la próxima parada, ~$mins min',
            (_, false) => 'En $n paradas, ~$mins min',
            (_, true) => 'En unas $n paradas, ~$mins min',
          },
          actionLabel: n == 1 ? 'Ya me bajé' : 'Siguiente parada',
          nextStop: n == 1 ? null : step.target.name,
          counted: leg.countsStops,
          alightNext: close && !estimated,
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
          '${switch (n) {
            _ when !leg.countsStops => 'a ~${Fmt.minutes(leg.inMotion)} min',
            1 => 'la próxima parada',
            _ => 'a $n paradas',
          }}';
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
