import 'package:flutter/foundation.dart';
import 'package:latlong2/latlong.dart';

import '../../../data/models/models.dart';
import 'last_departure.dart';
import 'network_graph.dart';
import 'service_times.dart';

/// Why nobody gets from one place to another at some moment, as far as the
/// timetables tell.
@immutable
class ServiceGap {
  const ServiceGap({this.last, this.next, this.far});

  /// Until when one could leave that day, if it is over.
  final DateTime? last;

  /// From when one can leave again; null when no bus joins the two places.
  final DateTime? next;

  /// The stop nearest to the end that no bus gets near of, if that is why.
  final FarStop? far;

  /// What stops a trip from [origin] to [destination] at [from], for which no
  /// way was found. [day] is the day whose service was running then.
  static ServiceGap find(
    NetworkGraph graph, {
    required LatLng origin,
    required LatLng destination,
    required DateTime from,
    required DateTime day,
    ServiceTimes times = const TimetableTimes(),
    Set<String> avoid = const {},
  }) {
    final further = graph.config.walkingFurther;
    for (final arriving in [true, false]) {
      final end = arriving ? destination : origin;
      if (graph
          .accessStops(end, arriving: arriving, config: further)
          .stops
          .isEmpty) {
        return ServiceGap(far: FarStop._nearest(graph, end, arriving));
      }
    }

    // Better a bus from the stop nearby than, a little earlier, one that
    // takes a long walk: that is for when there is no other.
    DateTime? first(int days) {
      DateTime? search(RoutingConfig config) => firstDeparture(
        graph,
        origin: origin,
        destination: destination,
        day: DateTime(day.year, day.month, day.day + days),
        times: times,
        avoid: avoid,
        config: config,
      );
      final at = search(graph.config) ?? search(further);
      return at == null ? null : _roundUp(at);
    }

    final last = lastDeparture(
      graph,
      origin: origin,
      destination: destination,
      day: day,
      times: times,
      avoid: avoid,
      config: further,
    );
    if (last != null) {
      final opens = first(0)!;
      if (from.isBefore(opens)) return ServiceGap(next: opens);
      // In the middle of the service: the hour is not what stops them.
      if (last.difference(from) > const Duration(minutes: 10)) {
        return const ServiceGap();
      }
    }
    // A week has every kind of day there is.
    for (var days = 1; days <= 7; days++) {
      final next = first(days);
      if (next != null) return ServiceGap(last: last, next: next);
    }
    return ServiceGap(last: last);
  }
}

/// A stop too far to walk to.
@immutable
class FarStop {
  const FarStop(this.stop, this.meters, {required this.arriving});

  static FarStop? _nearest(NetworkGraph graph, LatLng p, bool arriving) {
    final hit = graph.index
        .nearest(p, k: 1, maxRadiusMeters: 40000)
        .firstOrNull;
    return hit == null
        ? null
        : FarStop(graph.stops[hit.item], hit.distance, arriving: arriving);
  }

  final Stop stop;

  /// In a straight line.
  final double meters;

  /// Whether it is the nearest one to the destination, not to the origin.
  final bool arriving;
}

/// The next five minutes after [at], with some to spare: a line met just as it
/// opens may be missed by seconds.
DateTime _roundUp(DateTime at) {
  final t = at.add(const Duration(minutes: 7));
  return DateTime(t.year, t.month, t.day, t.hour, t.minute - t.minute % 5);
}
