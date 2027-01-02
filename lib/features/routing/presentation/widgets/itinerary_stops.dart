import 'dart:ui';

import '../../../../data/models/models.dart';
import '../../../map/vector/route_marks.dart';
import '../../domain/routing.dart';

/// The stops of [it] for the map, each in the [color] of its leg: where one
/// gets on, changes and gets off by name, and the ones the bus only passes.
///
/// [from] is the first leg that counts: what is behind needs no names.
List<RouteStop> itineraryStops(
  Itinerary it,
  Color Function(Leg) color, {
  int from = 0,
}) {
  final out = <RouteStop>[];
  final rides = [
    for (final l in it.legs.skip(from))
      if (l.type == LegType.ride) l,
  ];
  void main(Stop s, Leg l, String act, {bool aside = false}) => out.add(
    RouteStop(
      s.position,
      color(l),
      name: s.hasName ? s.name : null,
      act: s.hasName ? '$act en' : act,
      main: true,
      aside: aside,
    ),
  );

  // Changing lines often keeps one at the same station, a platform away: that
  // is one place, said once.
  bool sameStation(Stop a, Stop b) => a.hasName && a.name == b.name;
  for (final (i, l) in rides.indexed) {
    if (i > 0 && sameStation(rides[i - 1].to, l.from)) {
      out.add(RouteStop(l.from.position, color(l), main: true));
    } else {
      main(l.from, l, 'Sube');
    }
    for (final s in l.intermediate) {
      out.add(RouteStop(s.position, color(l), name: s.hasName ? s.name : null));
    }
    final changes =
        i + 1 < rides.length && sameStation(l.to, rides[i + 1].from);
    main(
      l.to,
      l,
      changes ? 'Cambia' : 'Baja',
      aside: !changes && i + 1 < rides.length,
    );
  }
  return out;
}
