import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';

import '../domain/routing.dart';
import 'learning.dart';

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
      return last == null ? null : toFiveMinutes(last);
    });

/// [at] rounded down to five minutes.
DateTime toFiveMinutes(DateTime at) =>
    DateTime(at.year, at.month, at.day, at.hour, at.minute - at.minute % 5);
