import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';

import '../../../core/geo/geo.dart';
import '../../../data/providers.dart';
import '../../profile/application/settings_controller.dart';
import '../domain/routing.dart';
import 'places.dart';

/// Origin / destination being edited in the search screen.
@immutable
class TripDraft {
  const TripDraft({this.origin, this.destination, this.departAt});

  final Place? origin;
  final Place? destination;

  /// null = "Ahora".
  final DateTime? departAt;

  bool get complete => origin != null && destination != null;
}

class TripDraftController extends Notifier<TripDraft> {
  @override
  TripDraft build() => const TripDraft();

  void setOrigin(Place? p) => state = TripDraft(
    origin: p,
    destination: state.destination,
    departAt: state.departAt,
  );

  void setDestination(Place? p) => state = TripDraft(
    origin: state.origin,
    destination: p,
    departAt: state.departAt,
  );

  void setDepartAt(DateTime? t) => state = TripDraft(
    origin: state.origin,
    destination: state.destination,
    departAt: t,
  );

  void swap() => state = TripDraft(
    origin: state.destination,
    destination: state.origin,
    departAt: state.departAt,
  );

  void reset({Place? origin, Place? destination, DateTime? departAt}) => state =
      TripDraft(origin: origin, destination: destination, departAt: departAt);
}

final tripDraftProvider = NotifierProvider<TripDraftController, TripDraft>(
  TripDraftController.new,
);

/// Sort options shown in results (DESIGN.md › Contenido y tono).
extension RouteCriterionUi on RouteCriterion {
  String get uiLabel => switch (this) {
    RouteCriterion.fastest => 'Más rápida',
    RouteCriterion.cheapest => 'Más barata',
    RouteCriterion.fewestTransfers => 'Menos buses',
  };

  String get param => switch (this) {
    RouteCriterion.fastest => 'fastest',
    RouteCriterion.cheapest => 'cheapest',
    RouteCriterion.fewestTransfers => 'fewest',
  };

  /// Null: the rider's own order.
  static RouteCriterion? fromParam(String? s) => switch (s) {
    'fastest' => RouteCriterion.fastest,
    'cheapest' => RouteCriterion.cheapest,
    'fewest' => RouteCriterion.fewestTransfers,
    _ => null,
  };
}

/// Serializable trip query carried in the URL:
/// `/routes?from=lat,lng&fromName=…&to=lat,lng&toName=…&at=ms&sort=fastest`.
/// `from=here` starts wherever the rider is when it opens.
@immutable
class RouteQuery {
  const RouteQuery({
    required this.origin,
    required this.destination,
    this.departAt,
    this.sort,
    this.avoid = '',
    this.further = false,
  });

  final Place origin;
  final Place destination;
  final DateTime? departAt;

  /// Null sorts by what this rider usually picks (`RiderChoice`).
  final RouteCriterion? sort;

  /// Line the rider already knows is not coming.
  final String avoid;

  /// Whether the rider accepts a long walk to a bus, when no other is near.
  final bool further;

  /// In the place of coordinates: wherever the rider is when it opens.
  static const _hereParam = 'here';

  static String _ll(LatLng p) =>
      '${p.latitude.toStringAsFixed(6)},${p.longitude.toStringAsFixed(6)}';

  static String _end(Place p) =>
      p.kind == PlaceKind.currentLocation ? _hereParam : _ll(p.position);

  /// Whether [q] starts or ends where the rider is now, which has to be
  /// found out before planning.
  static bool needsHere(Map<String, String> q) =>
      q['from'] == _hereParam || q['to'] == _hereParam;

  static LatLng? _parseLl(String? s) {
    if (s == null) return null;
    final parts = s.split(',');
    if (parts.length != 2) return null;
    final lat = double.tryParse(parts[0]);
    final lng = double.tryParse(parts[1]);
    if (lat == null || lng == null) return null;
    if (lat.abs() > 90 || lng.abs() > 180) return null;
    return LatLng(lat, lng);
  }

  Map<String, String> toParams() => {
    'from': _end(origin),
    'fromName': origin.name,
    'to': _end(destination),
    'toName': destination.name,
    if (departAt != null) 'at': '${departAt!.millisecondsSinceEpoch}',
    'sort': ?sort?.param,
    if (avoid.isNotEmpty) 'avoid': avoid,
    if (further) 'walk': 'more',
  };

  static Place? _parseEnd(
    Map<String, String> q,
    String key,
    String fallback,
    LatLng? here,
  ) {
    if (q[key] == _hereParam) return here == null ? null : Place.left(here);
    final p = _parseLl(q[key]);
    return p == null
        ? null
        : Place(
            name: q['${key}Name'] ?? fallback,
            position: p,
            kind: PlaceKind.mapPoint,
          );
  }

  static DateTime? _parseAt(Map<String, String> q) {
    final at = int.tryParse(q['at'] ?? '');
    return at == null ? null : DateTime.fromMillisecondsSinceEpoch(at);
  }

  /// What [q] says. Without [here], an end where the rider is stays empty.
  static TripDraft draft(Map<String, String> q, {LatLng? here}) => TripDraft(
    origin: _parseEnd(q, 'from', 'Origen', here),
    destination: _parseEnd(q, 'to', 'Destino', here),
    departAt: _parseAt(q),
  );

  /// Parses query parameters; null when coordinates are missing / invalid.
  /// [here] is where the rider is, when it [needsHere].
  static RouteQuery? fromParams(Map<String, String> q, {LatLng? here}) {
    final from = _parseEnd(q, 'from', 'Origen', here);
    final to = _parseEnd(q, 'to', 'Destino', here);
    if (from == null || to == null) return null;
    return RouteQuery(
      origin: from,
      destination: to,
      departAt: _parseAt(q),
      sort: RouteCriterionUi.fromParam(q['sort']),
      avoid: q['avoid'] ?? '',
      further: q['walk'] == 'more',
    );
  }

  RouteQuery withSort(RouteCriterion? sort) => RouteQuery(
    origin: origin,
    destination: destination,
    departAt: departAt,
    sort: sort,
    avoid: avoid,
    further: further,
  );

  RouteQuery leavingAt(DateTime at) => RouteQuery(
    origin: origin,
    destination: destination,
    departAt: at,
    sort: sort,
    avoid: avoid,
  );

  /// Same trip, walking up to [RoutingConfig.longWalk] to a bus.
  RouteQuery walkingMore() => RouteQuery(
    origin: origin,
    destination: destination,
    departAt: departAt,
    sort: sort,
    avoid: avoid,
    further: true,
  );

  /// Same trip, no sort (cache key for [routeOptionsProvider]).
  RouteQuery get base => withSort(null);

  RouteQuery swapped() => RouteQuery(
    origin: destination,
    destination: origin,
    departAt: departAt,
    sort: sort,
  );

  /// `/routes[/suffix]?…`
  String location([String suffix = '']) =>
      Uri(path: '/routes$suffix', queryParameters: toParams()).toString();

  /// `/reach?…`: how far one gets from [from].
  static String reach(Place from, {DateTime? at}) => Uri(
    path: '/reach',
    queryParameters: {
      'from': _end(from),
      'fromName': from.name,
      if (at != null) 'at': '${at.millisecondsSinceEpoch}',
    },
  ).toString();

  /// Base planner request (sorting happens locally, so it is criterion-free).
  PlanRequest request({required bool reducedFare}) => PlanRequest(
    origin: origin.position,
    destination: destination.position,
    departAt: departAt,
    reducedFare: reducedFare,
    avoid: avoid,
    further: further,
  );

  @override
  bool operator ==(Object other) =>
      other is RouteQuery &&
      other.origin.position == origin.position &&
      other.destination.position == destination.position &&
      other.departAt == departAt &&
      other.sort == sort &&
      other.avoid == avoid &&
      other.further == further;

  @override
  int get hashCode => Object.hash(
    origin.position,
    destination.position,
    departAt,
    sort,
    avoid,
    further,
  );
}

/// Itineraries for a query, honoring the reduced-fare preference. The list
/// keeps the planner order (index = stable id used in `/routes/:index`).
final routeOptionsProvider = FutureProvider.autoDispose
    .family<List<Itinerary>, RouteQuery>((ref, query) async {
      final reduced = ref.watch(settingsProvider.select((s) => s.reducedFare));
      final base = RouteQuery(
        origin: query.origin,
        destination: query.destination,
        departAt: query.departAt,
        avoid: query.avoid,
        further: query.further,
      );
      return ref.watch(
        itinerariesProvider(base.request(reducedFare: reduced)).future,
      );
    });

/// Returns [items] sorted by [criterion] (copy).
List<Itinerary> sortedBy(List<Itinerary> items, RouteCriterion criterion) {
  final list = [...items];
  sortItineraries(list, criterion);
  return list;
}

/// Which itinerary wins each criterion (for the tonal labels on cards).
Map<RouteCriterion, Itinerary> winners(List<Itinerary> items) {
  if (items.isEmpty) return const {};
  return {for (final c in RouteCriterion.values) c: sortedBy(items, c).first};
}

/// What [it] wins at, in the order of the sort chips. One label says it when
/// that is everything.
List<String> winLabels(Map<RouteCriterion, Itinerary> win, Itinerary it) {
  final out = [
    for (final c in const [
      RouteCriterion.fastest,
      RouteCriterion.cheapest,
      RouteCriterion.fewestTransfers,
    ])
      if (identical(win[c], it)) c.uiLabel,
  ];
  return out.length == RouteCriterion.values.length
      ? const ['La mejor en todo']
      : out;
}

/// The one that walks the least, when it spares a good stretch against the
/// fastest; null when they all walk about the same.
Itinerary? leastWalk(List<Itinerary> items) {
  final rides = items.where((it) => !it.isWalkOnly);
  if (rides.length < 2) return null;
  final least = rides.reduce((a, b) => b.walkEffort < a.walkEffort ? b : a);
  final fastest = sortedBy(items, RouteCriterion.fastest).first;
  return least.sparesTheWalk(fastest) ? least : null;
}

/// Live-reports query covering a trip (midpoint, half distance + 1.5 km).
NearbyQuery routeReportsQuery(RouteQuery q) {
  final a = q.origin.position;
  final b = q.destination.position;
  final mid = LatLng(
    (a.latitude + b.latitude) / 2,
    (a.longitude + b.longitude) / 2,
  );
  final r = GeoUtils.haversine(a, b) / 2 + 1500;
  return NearbyQuery(
    LatLng(
      (mid.latitude * 1000).round() / 1000,
      (mid.longitude * 1000).round() / 1000,
    ),
    radiusM: (r / 500).ceil() * 500,
  );
}

/// Reports per line id for the given list.
Map<String, int> reportsByLine(List<UserReport> reports) {
  final m = <String, int>{};
  for (final r in reports) {
    final id = r.lineId;
    if (id != null) m[id] = (m[id] ?? 0) + 1;
  }
  return m;
}
