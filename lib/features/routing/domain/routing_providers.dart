import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';

import '../../../core/clock.dart';
import '../../../data/providers.dart';
import '../../reports/application/corrections.dart';
import '../application/learning.dart';
import 'fare_policy.dart';
import 'itinerary.dart';
import 'network_graph.dart';
import 'route_planner.dart';
import 'street_graph.dart';
import 'walking.dart';

/// Source of the streets riders walk (override in tests; null = none).
final streetsSourceProvider = Provider<Future<Uint8List?> Function()>(
  (ref) => () async {
    final data = await rootBundle.load('assets/data/walk_uio.bin');
    return Uint8List.sublistView(data);
  },
);

typedef _Streets = (StreetGraph, List<List<WalkEdge>>);

_Streets _readStreets((Uint8List, List<LatLng>, RoutingConfig) message) {
  final (bytes, stops, config) = message;
  final streets = StreetGraph.parse(bytes);
  return (streets, walkingTransfers(stops, config.walksOn(streets), config));
}

/// Routing graph, built once from the loaded network. The streets are read
/// off the UI thread; without them walks are estimated in a straight line.
final networkGraphProvider = FutureProvider<NetworkGraph>((ref) async {
  final network = await ref.watch(transitNetworkProvider.future);
  const config = RoutingConfig();
  _Streets? streets;
  try {
    final bytes = await ref.watch(streetsSourceProvider)();
    if (bytes != null) {
      streets = await compute(_readStreets, (
        bytes,
        [for (final s in network.stops) s.position],
        config,
      ));
    }
  } on Object catch (error) {
    debugPrint('Walks in a straight line, no streets: $error');
  }
  return NetworkGraph.build(
    network,
    config: config,
    streets: streets?.$1,
    // Read, not watched: a trip in progress must not be planned again.
    refused: refusedStops(ref.read(correctionsProvider)),
    transfers: streets?.$2,
  );
});

/// Fare policy derived from the dataset fares (override to customize).
final farePolicyProvider = FutureProvider<FarePolicy>((ref) async {
  final network = await ref.watch(transitNetworkProvider.future);
  return FarePolicy.fromFares(network.fares);
});

/// The trip planner.
final routePlannerProvider = FutureProvider<RoutePlanner>((ref) async {
  final graph = await ref.watch(networkGraphProvider.future);
  final policy = await ref.watch(farePolicyProvider.future);
  return RaptorRoutePlanner(
    graph,
    farePolicy: policy,
    times: ref.watch(learningProvider).times,
  );
});

/// Immutable trip request, usable as a provider family key.
class PlanRequest {
  /// Creates a request.
  const PlanRequest({
    required this.origin,
    required this.destination,
    this.departAt,
    this.criterion = RouteCriterion.fastest,
    this.reducedFare = false,
    this.avoid = '',
    this.further = false,
  });

  /// Origin.
  final LatLng origin;

  /// Destination.
  final LatLng destination;

  /// Departure time (null = now).
  final DateTime? departAt;

  /// Sort criterion.
  final RouteCriterion criterion;

  /// Apply reduced fare (students, seniors, disability).
  final bool reducedFare;

  /// Ids of the lines not to use, joined with commas (a value, so it can be
  /// part of the key).
  final String avoid;

  /// Walk up to [RoutingConfig.longWalk] to a bus.
  final bool further;

  /// Copy with changes.
  PlanRequest copyWith({
    LatLng? origin,
    LatLng? destination,
    DateTime? departAt,
    RouteCriterion? criterion,
    bool? reducedFare,
  }) => PlanRequest(
    origin: origin ?? this.origin,
    destination: destination ?? this.destination,
    departAt: departAt ?? this.departAt,
    criterion: criterion ?? this.criterion,
    reducedFare: reducedFare ?? this.reducedFare,
    avoid: avoid,
    further: further,
  );

  @override
  bool operator ==(Object other) =>
      other is PlanRequest &&
      other.origin == origin &&
      other.destination == destination &&
      other.departAt == departAt &&
      other.criterion == criterion &&
      other.reducedFare == reducedFare &&
      other.avoid == avoid &&
      other.further == further;

  @override
  int get hashCode => Object.hash(
    origin,
    destination,
    departAt,
    criterion,
    reducedFare,
    avoid,
    further,
  );
}

/// Every street with its name, once the graph is ready; null without them.
final streetsProvider = Provider<StreetGraph?>(
  (ref) => switch (ref.watch(networkGraphProvider).value?.walks) {
    StreetWalks(:final streets) => streets,
    _ => null,
  },
);

/// Itineraries for a [PlanRequest].
final itinerariesProvider = FutureProvider.autoDispose
    .family<List<Itinerary>, PlanRequest>((ref, request) async {
      final planner = await ref.watch(routePlannerProvider.future);
      return planner.plan(
        origin: request.origin,
        destination: request.destination,
        departAt: request.departAt ?? wholeMinute(ref.read(clockProvider)()),
        criterion: request.criterion,
        reducedFare: request.reducedFare,
        further: request.further,
        avoid: {
          for (final id in request.avoid.split(','))
            if (id.isNotEmpty) id,
        },
      );
    });
