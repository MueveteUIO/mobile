import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';

import '../../../core/clock.dart';
import '../domain/routing.dart';
import 'learning.dart';
import 'route_query.dart';

/// The day whose service is running at [at]: until 4 in the morning it is
/// still the night before.
DateTime serviceDay(DateTime at) {
  final d = at.subtract(const Duration(hours: 4));
  return DateTime(d.year, d.month, d.day);
}

/// A way to look the last departure up: [day] is a [serviceDay].
typedef LastDepartureKey = ({
  LatLng from,
  LatLng to,
  DateTime day,
  int maxTransfers,
});

/// The last moment to leave and still find service all the way, rounded down
/// to five minutes; null when nothing joins the two places that day.
final lastDepartureProvider = FutureProvider.autoDispose
    .family<DateTime?, LastDepartureKey>((ref, key) async {
      final graph = await ref.watch(networkGraphProvider.future);
      final last = lastDeparture(
        graph,
        origin: key.from,
        destination: key.to,
        day: key.day,
        maxTransfers: key.maxTransfers,
        times: ref.watch(learningProvider).times,
      );
      return last == null ? null : _inTime(last);
    });

/// [last], rounded down to five minutes, with some to spare: who leaves at
/// that very second may miss it.
DateTime _inTime(DateTime last) =>
    toFiveMinutes(last.subtract(const Duration(minutes: 2)));

/// The longest walk of the best way there is for who accepts one of up to
/// [RoutingConfig.longWalk]; null when not even so.
final longerWalkProvider = FutureProvider.autoDispose
    .family<Duration?, RouteQuery>((ref, query) async {
      if (query.further) return null;
      final options = await ref.watch(
        routeOptionsProvider(query.walkingMore()).future,
      );
      if (options.isEmpty) return null;
      return ref.read(learningProvider).choice.rank(options).first.longestWalk;
    });

/// Why the trip of a query, for which no way was found, has none, and when it
/// does.
final serviceGapProvider = FutureProvider.autoDispose
    .family<ServiceGap, RouteQuery>((ref, query) async {
      final graph = await ref.watch(networkGraphProvider.future);
      final from = query.departAt ?? ref.watch(clockProvider)();
      final gap = ServiceGap.find(
        graph,
        origin: query.origin.position,
        destination: query.destination.position,
        from: from,
        day: serviceDay(from),
        times: ref.watch(learningProvider).times,
        avoid: {
          for (final id in query.avoid.split(','))
            if (id.isNotEmpty) id,
        },
      );
      final last = gap.last;
      return last == null
          ? gap
          : ServiceGap(last: _inTime(last), next: gap.next);
    });
