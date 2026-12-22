import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';

import '../../../data/providers.dart';
import '../application/learning.dart';
import 'fare_policy.dart';
import 'itinerary.dart';
import 'network_graph.dart';
import 'route_planner.dart';

/// Routing graph, built once from the loaded network.
final networkGraphProvider = FutureProvider<NetworkGraph>((ref) async {
  final network = await ref.watch(transitNetworkProvider.future);
  return NetworkGraph.build(network);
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
  );

  @override
  bool operator ==(Object other) =>
      other is PlanRequest &&
      other.origin == origin &&
      other.destination == destination &&
      other.departAt == departAt &&
      other.criterion == criterion &&
      other.reducedFare == reducedFare &&
      other.avoid == avoid;

  @override
  int get hashCode =>
      Object.hash(origin, destination, departAt, criterion, reducedFare, avoid);
}

/// Itineraries for a [PlanRequest].
final itinerariesProvider = FutureProvider.autoDispose
    .family<List<Itinerary>, PlanRequest>((ref, request) async {
      final planner = await ref.watch(routePlannerProvider.future);
      return planner.plan(
        origin: request.origin,
        destination: request.destination,
        departAt: request.departAt,
        criterion: request.criterion,
        reducedFare: request.reducedFare,
        avoid: {
          for (final id in request.avoid.split(','))
            if (id.isNotEmpty) id,
        },
      );
    });
