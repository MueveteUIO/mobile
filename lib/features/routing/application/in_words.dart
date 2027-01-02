/// Routes and arrivals as a message, for someone who may not have the app.
library;

import '../../../core/widgets/formatters.dart';
import '../domain/routing.dart';
import 'places.dart';

/// How to get [to] a place, for whoever has to make the trip.
String routeInWords(
  Itinerary it, {
  required Place from,
  required Place to,
  required DateTime now,
  bool reduced = false,
}) {
  final steps = <String>[
    for (final (i, l) in it.legs.indexed)
      if (l.type == LegType.ride)
        'Toma ${l.line!.withArticleBesideSign}'
            '${l.line!.sign == null ? '' : ' (${l.line!.sign})'}'
            '${l.towards == null ? '' : ' hacia ${l.towards}'}'
            // After a walk the stop has just been named.
            '${i > 0 && it.legs[i - 1].type == LegType.walk ? '' : ' en ${l.from.name}'}'
            ' y bájate en ${l.to.name}'
      // The stop is at the door.
      else if (l.distanceMeters >= 15 || (i > 0 && i < it.legs.length - 1))
        'Camina ${Fmt.distance(l.distanceMeters)} hasta '
            '${l.to.id == 'destination' ? to.nameForOthers ?? 'el destino' : l.to.name}',
  ];
  final origin = from.nameForOthers;
  final goal = to.nameForOthers;
  return [
    [
      'Cómo llegar',
      if (origin != null) 'desde $origin',
      if (goal != null) 'a $goal',
    ].join(' '),
    routeFacts(it, now: now, reduced: reduced),
    '',
    for (final (i, s) in steps.indexed) '${i + 1}. $s',
    '',
    'Ruta de MuéveteUIO, la app de los buses de Quito.',
  ].join('\n');
}

/// When it leaves, when it arrives and what it costs.
String routeFacts(
  Itinerary it, {
  required DateTime now,
  required bool reduced,
}) =>
    'Sales ${Fmt.when(it.departAt, now)} y llegas a eso de las '
    '${Fmt.eta(it.arriveAt)}.'
    '${it.isWalkOnly ? '' : ' Cuesta ${Fmt.money(it.cost)}${reduced ? ' con tarifa reducida' : ''}.'}';

/// When the rider gets [to] a place, and where they get off, for whoever is
/// waiting. [at] null: already there. [leg]: the one they are on.
String arrivalInWords(
  Itinerary it, {
  required Place to,
  required DateTime? at,
  int? leg,
}) {
  final goal = to.nameForOthers;
  if (at == null) return goal == null ? 'Ya llegué.' : 'Ya llegué a $goal.';
  final last = it.legs.skip(leg ?? 0).where((l) => l.type == LegType.ride);
  return [
    'Voy ${goal == null ? 'en camino' : 'a $goal'} y llego a eso de las '
        '${Fmt.eta(at)}.',
    if (last.isNotEmpty)
      'Me bajo en ${last.last.to.name} (${last.last.line!.shortName}).',
  ].join(' ');
}
