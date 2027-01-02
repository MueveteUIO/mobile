import 'dart:math' as math;
import 'dart:typed_data';

import 'package:latlong2/latlong.dart';

import 'network_graph.dart';
import 'service_times.dart';

/// The last moment of the service day [day] to leave [origin] and still get
/// to [destination] with at most [maxTransfers]; null when no service joins
/// them that day.
DateTime? lastDeparture(
  NetworkGraph graph, {
  required LatLng origin,
  required LatLng destination,
  required DateTime day,
  ServiceTimes times = const TimetableTimes(),
  int? maxTransfers,
  Set<String> avoid = const {},
  RoutingConfig? config,
}) => _edgeOfDay(
  graph,
  origin,
  destination,
  day,
  last: true,
  times: times,
  maxTransfers: maxTransfers,
  avoid: avoid,
  config: config,
);

/// The first moment of [day] to leave [origin] and find every bus of the way
/// to [destination] already running; null when no service joins them that day.
DateTime? firstDeparture(
  NetworkGraph graph, {
  required LatLng origin,
  required LatLng destination,
  required DateTime day,
  ServiceTimes times = const TimetableTimes(),
  int? maxTransfers,
  Set<String> avoid = const {},
  RoutingConfig? config,
}) => _edgeOfDay(
  graph,
  origin,
  destination,
  day,
  last: false,
  times: times,
  maxTransfers: maxTransfers,
  avoid: avoid,
  config: config,
);

/// The planner's search run backwards: from the destination, round by round,
/// how late one may be waiting at each stop. A stop takes the latest of its
/// lines, and a line closes at its hour or when what comes after it would be
/// missed, whichever is first. See `docs/CALCULO.md`.
///
/// How early is the same search with the clock running the other way: a line
/// opens at its hour or when what comes after it would still be closed,
/// whichever is later. So here all times are multiplied by a sign, and the
/// greatest wins in both.
DateTime? _edgeOfDay(
  NetworkGraph graph,
  LatLng origin,
  LatLng destination,
  DateTime day, {
  required bool last,
  required ServiceTimes times,
  required int? maxTransfers,
  required Set<String> avoid,
  required RoutingConfig? config,
}) {
  const never = double.negativeInfinity;
  final sign = last ? 1 : -1;
  final midnight = DateTime(day.year, day.month, day.day);
  final n = graph.stops.length;

  // The traffic is what it is at that end of the day.
  final service = <String, _Service>{};
  for (final line in graph.network.lines) {
    if (avoid.contains(line.id)) continue;
    final window = line.schedule.windowFor(midnight);
    if (window == null) continue;
    final then = midnight.add(
      Duration(minutes: last ? window.endMinute - 1 : window.startMinute),
    );
    final opens = window.startMinute * 60, closes = window.endMinute * 60;
    service[line.id] = _Service(
      from: last ? opens : -closes,
      until: last ? closes : -opens,
      pace: times.rideFactor(line, then),
      wait: times.waitSeconds(line, then),
    );
  }

  // The limit to get off at each stop, and to be waiting at it.
  final alight = Float64List(n)..fillRange(0, n, never);
  final board = Float64List(n)..fillRange(0, n, never);
  final egress = graph.accessStops(destination, arriving: true, config: config);
  for (final stop in egress.stops.keys) {
    alight[stop] = double.infinity;
  }
  // The planner also walks between stops at the end of a trip, as long as it
  // is not too far in all.
  final longest = egress.stops.values.fold(
    (config ?? graph.config).maxWalk.inSeconds.toDouble(),
    (most, walk) => math.max(most, walk.seconds),
  );
  for (var s = 0; s < n; s++) {
    if (graph.transfers[s].any((e) {
      final walk = egress.stops[e.to];
      return walk != null && e.seconds + walk.seconds <= longest;
    })) {
      alight[s] = double.infinity;
    }
  }

  final rounds = (maxTransfers ?? graph.config.maxTransfers) + 1;
  for (var k = 0; k < rounds; k++) {
    var improved = false;
    for (final pattern in graph.patterns) {
      final line = service[pattern.line.id];
      if (line == null) continue;
      // The limit to pass the first stop and still get off in time.
      var ahead = never;
      for (var pos = pattern.stops.length - 1; pos >= 0; pos--) {
        final s = pattern.stops[pos];
        final run = sign * pattern.cumSeconds[pos] * line.pace;
        if (ahead > never) {
          final limit = math.min(line.until, ahead + run - sign * line.wait);
          if (limit >= line.from && limit > board[s]) {
            board[s] = limit.toDouble();
            improved = true;
          }
        }
        ahead = math.max(ahead, alight[s] - run);
      }
    }
    if (!improved) break;
    for (var s = 0; s < n; s++) {
      var limit = math.max(alight[s], board[s]);
      for (final e in graph.transfers[s]) {
        limit = math.max(limit, board[e.to] - sign * e.seconds);
      }
      alight[s] = limit;
    }
  }

  var leave = never;
  for (final MapEntry(key: stop, value: walk)
      in graph.accessStops(origin, config: config).stops.entries) {
    leave = math.max(leave, board[stop] - sign * walk.seconds);
  }
  return leave == never
      ? null
      : midnight.add(Duration(seconds: sign * leave.floor()));
}

/// A line on one day, in seconds from midnight times the sign of the search.
class _Service {
  const _Service({
    required this.from,
    required this.until,
    required this.pace,
    required this.wait,
  });

  final int from, until;
  final double pace, wait;
}
