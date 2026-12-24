import 'dart:ui';

import '../../../../data/models/models.dart';
import '../../../map/vector/route_marks.dart';
import '../../domain/routing.dart';

/// The stops of [it] for the map, each in the [color] of its leg: where one
/// gets on and off by name, and the ones the bus only passes.
///
/// [from] is the first leg that counts: what is behind needs no names.
List<RouteStop> itineraryStops(
  Itinerary it,
  Color Function(Leg) color, {
  int from = 0,
}) {
  final out = <RouteStop>[];
  String? last;
  // Changing lines often keeps one at the same station, a platform away:
  // its name once is enough.
  void main(Stop s, Leg l) {
    out.add(
      RouteStop(
        s.position,
        color(l),
        name: s.hasName && s.name != last ? s.name : null,
        main: true,
      ),
    );
    last = s.name;
  }

  for (final l in it.legs.skip(from)) {
    if (l.type != LegType.ride) continue;
    main(l.from, l);
    for (final s in l.intermediate) {
      out.add(RouteStop(s.position, color(l), name: s.hasName ? s.name : null));
    }
    main(l.to, l);
  }
  return out;
}
