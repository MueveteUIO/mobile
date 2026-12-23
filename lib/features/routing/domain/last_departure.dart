import 'dart:math' as math;
import 'dart:typed_data';

import 'package:latlong2/latlong.dart';

import 'network_graph.dart';
import 'service_times.dart';

/// The last moment of the service day [day] to leave [origin] and still get
/// to [destination] with at most [maxTransfers]; null when no service joins
/// them that day.
///
/// The planner's search run backwards: from the destination, round by round,
/// how late one may be waiting at each stop. A stop takes the latest of its
/// lines, and a line closes at its hour or when what comes after it would be
/// missed, whichever is first. See `docs/CALCULO.md`.
DateTime? lastDeparture(
  NetworkGraph graph, {
  required LatLng origin,
  required LatLng destination,
  required DateTime day,
  ServiceTimes times = const TimetableTimes(),
  int? maxTransfers,
}) {
  const never = double.negativeInfinity;
  final midnight = DateTime(day.year, day.month, day.day);
  final n = graph.stops.length;

  // Late in the day the traffic is what it is at closing time.
  final service = <String, _Service>{};
  for (final line in graph.network.lines) {
    final window = line.schedule.windowFor(midnight);
    if (window == null) continue;
    final closing = midnight.add(Duration(minutes: window.endMinute - 1));
    service[line.id] = _Service(
      opens: window.startMinute * 60,
      closes: window.endMinute * 60,
      pace: times.rideFactor(line, closing),
      wait: times.waitSeconds(line, closing),
    );
  }

  // How late one may get off at each stop, and be waiting at it.
  final alight = Float64List(n)..fillRange(0, n, never);
  final board = Float64List(n)..fillRange(0, n, never);
  final egress = graph.accessStops(destination, arriving: true);
  for (final stop in egress.stops.keys) {
    alight[stop] = double.infinity;
  }
  // The planner also walks between stops at the end of a trip.
  for (var s = 0; s < n; s++) {
    if (graph.transfers[s].any((e) => egress.stops.containsKey(e.to))) {
      alight[s] = double.infinity;
    }
  }

  final rounds = (maxTransfers ?? graph.config.maxTransfers) + 1;
  for (var k = 0; k < rounds; k++) {
    var improved = false;
    for (final pattern in graph.patterns) {
      final line = service[pattern.line.id];
      if (line == null) continue;
      // Latest time to pass the first stop and still get off in time.
      var ahead = never;
      for (var pos = pattern.stops.length - 1; pos >= 0; pos--) {
        final s = pattern.stops[pos];
        final run = pattern.cumSeconds[pos] * line.pace;
        if (ahead > never) {
          final latest = math.min(line.closes, ahead + run - line.wait);
          if (latest >= line.opens && latest > board[s]) {
            board[s] = latest.toDouble();
            improved = true;
          }
        }
        ahead = math.max(ahead, alight[s] - run);
      }
    }
    if (!improved) break;
    for (var s = 0; s < n; s++) {
      var latest = math.max(alight[s], board[s]);
      for (final e in graph.transfers[s]) {
        latest = math.max(latest, board[e.to] - e.seconds);
      }
      alight[s] = latest;
    }
  }

  var leave = never;
  for (final MapEntry(key: stop, value: walk)
      in graph.accessStops(origin).stops.entries) {
    leave = math.max(leave, board[stop] - walk.seconds);
  }
  return leave == never ? null : midnight.add(Duration(seconds: leave.floor()));
}

/// A line on one day, in seconds from midnight.
class _Service {
  const _Service({
    required this.opens,
    required this.closes,
    required this.pace,
    required this.wait,
  });

  final int opens, closes;
  final double pace, wait;
}
