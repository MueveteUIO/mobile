import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';

import '../../../core/widgets/formatters.dart' show normalizeForSearch;
import '../../../data/models/models.dart';
import '../../map/traffic/road_network.dart';
import '../domain/routing.dart' show StreetGraph;
import 'place_search.dart';

export 'place_search.dart'
    show PlaceIndex, placeIndexProvider, placesSourceProvider, queryTokens;

/// Origin of a [Place] (drives the icon in lists).
enum PlaceKind {
  currentLocation,
  stop,
  landmark,
  saved,
  mapPoint,

  /// Business or public place (Overture Places / curated 2026 openings).
  poi,

  /// Street corner resolved from "A y B".
  intersection,
}

/// A searchable / selectable location.
@immutable
class Place {
  const Place({
    required this.name,
    required this.position,
    required this.kind,
    this.subtitle,
    this.refId,
    this.modes = const [],
    this.group,
  });

  final String name;
  final String? subtitle;
  final LatLng position;
  final PlaceKind kind;

  /// Stop id / landmark id / saved place id.
  final String? refId;

  /// Modes (stops only).
  final List<TransitMode> modes;

  /// Category group of a known place or a [PlaceKind.poi] (barrio, comida,
  /// salud, ...): its icon.
  final String? group;

  /// Point picked on the map.
  factory Place.point(LatLng p, {String? name}) => Place(
    name: name ?? _onMap,
    subtitle: name == null
        ? '${p.latitude.toStringAsFixed(4)}, ${p.longitude.toStringAsFixed(4)}'
        : _onMap,
    position: p,
    kind: PlaceKind.mapPoint,
  );

  /// Point picked on the map next to [what], which has a name.
  factory Place.near(LatLng p, String what) =>
      Place.point(p, name: '$_near$what');

  static const _onMap = 'Punto en el mapa';
  static const _near = 'Cerca de ';
  static const _here = 'Tu ubicación';

  /// "Tu ubicación".
  factory Place.current(LatLng p) =>
      Place(name: _here, position: p, kind: PlaceKind.currentLocation);

  /// Where the rider was when a trip was planned: unlike [Place.current] it
  /// does not move with them.
  factory Place.left(LatLng p) =>
      Place(name: _here, position: p, kind: PlaceKind.mapPoint);

  /// A point nobody has named yet.
  bool get unnamed => name == _onMap;

  /// [name] inside a sentence: "Desde tu ubicación", "Desde El Recreo".
  String get spoken => switch (name) {
    _here => 'tu ubicación',
    _onMap => 'un punto en el mapa',
    _ when kind == PlaceKind.mapPoint && name.startsWith(_near) =>
      'un punto ${name[0].toLowerCase()}${name.substring(1)}',
    _ => name,
  };

  /// [name] where there is little room: the street of a point on the map, not
  /// the "Cerca de" ahead of it.
  String get brief => kind == PlaceKind.mapPoint && name.startsWith(_near)
      ? name.substring(_near.length)
      : name;

  /// [name], if it says something to someone else: "tu ubicación" would be
  /// theirs.
  String? get nameForOthers => name == _here || unnamed ? null : spoken;

  /// A transit stop.
  factory Place.stop(Stop s) => Place(
    name: s.name,
    subtitle: [for (final m in s.modes) m.label, ?s.parish].join(', '),
    position: s.position,
    kind: PlaceKind.stop,
    refId: s.id,
    modes: s.modes,
  );

  IconData get icon => switch (kind) {
    PlaceKind.currentLocation => Icons.my_location,
    PlaceKind.stop => Icons.directions_bus_outlined,
    PlaceKind.saved => Icons.star_outline,
    PlaceKind.mapPoint => Icons.push_pin_outlined,
    PlaceKind.intersection => Icons.signpost_outlined,
    PlaceKind.landmark || PlaceKind.poi => switch (group) {
      'barrio' => Icons.location_city_outlined,
      'comida' => Icons.restaurant,
      'compras' => Icons.storefront_outlined,
      'salud' => Icons.local_hospital_outlined,
      'educacion' => Icons.school_outlined,
      'transporte' => Icons.commute,
      'hospedaje' => Icons.hotel_outlined,
      'cultura' => Icons.museum_outlined,
      'ocio' => Icons.theaters_outlined,
      'naturaleza' => Icons.park_outlined,
      'deporte' => Icons.sports_soccer_outlined,
      'gobierno' => Icons.account_balance_outlined,
      'culto' => Icons.church_outlined,
      'servicios' => Icons.business_center_outlined,
      _ => Icons.place_outlined,
    },
  };

  Map<String, Object?> toJson() => {
    'name': name,
    if (subtitle != null) 'subtitle': subtitle,
    'lat': position.latitude,
    'lng': position.longitude,
    'kind': kind.name,
    if (refId != null) 'refId': refId,
    if (modes.isNotEmpty) 'modes': [for (final m in modes) m.key],
    if (group != null) 'group': group,
  };

  static Place? tryFromJson(Object? raw) {
    if (raw is! Map) return null;
    final lat = raw['lat'];
    final lng = raw['lng'];
    final name = raw['name'];
    if (lat is! num || lng is! num || name is! String) return null;
    return Place(
      name: name,
      subtitle: raw['subtitle'] as String?,
      position: LatLng(lat.toDouble(), lng.toDouble()),
      kind: PlaceKind.values.firstWhere(
        (k) => k.name == raw['kind'],
        orElse: () => PlaceKind.mapPoint,
      ),
      refId: raw['refId'] as String?,
      modes: [
        if (raw['modes'] case final List<Object?> l)
          for (final m in l) TransitMode.fromJson(m),
      ],
      group: raw['group'] as String?,
    );
  }

  Place copyWith({String? name, PlaceKind? kind}) => Place(
    name: name ?? this.name,
    subtitle: subtitle,
    position: position,
    kind: kind ?? this.kind,
    refId: refId,
    modes: modes,
    group: group,
  );

  @override
  bool operator ==(Object other) =>
      other is Place &&
      other.name == name &&
      other.position == position &&
      other.kind == kind;

  @override
  int get hashCode => Object.hash(name, position, kind);
}

/// First ideas for somebody who has not searched yet (approximate
/// coordinates, WGS84). Known places at large are in known_uio.json.
const List<Place> kLandmarks = [
  Place(
    name: 'CC El Recreo',
    subtitle: 'Centro comercial, sur de Quito',
    position: LatLng(-0.2526, -78.5222),
    kind: PlaceKind.landmark,
    refId: 'lm_recreo',
  ),
  Place(
    name: 'Escuela Politécnica Nacional (EPN)',
    subtitle: 'Ladrón de Guevara E11-253',
    position: LatLng(-0.2105, -78.4891),
    kind: PlaceKind.landmark,
    refId: 'lm_epn',
  ),
  Place(
    name: 'Universidad Central',
    subtitle: 'Ciudadela Universitaria',
    position: LatLng(-0.1999, -78.5035),
    kind: PlaceKind.landmark,
    refId: 'lm_uce',
  ),
  Place(
    name: 'Quicentro',
    subtitle: 'Centro comercial, Av. Naciones Unidas',
    position: LatLng(-0.1762, -78.4797),
    kind: PlaceKind.landmark,
    refId: 'lm_quicentro',
  ),
  Place(
    name: 'Terminal Quitumbe',
    subtitle: 'Terminal terrestre, sur de Quito',
    position: LatLng(-0.2957, -78.5560),
    kind: PlaceKind.landmark,
    refId: 'lm_quitumbe',
  ),
  Place(
    name: 'Terminal Carcelén',
    subtitle: 'Terminal terrestre, norte de Quito',
    position: LatLng(-0.0950, -78.4720),
    kind: PlaceKind.landmark,
    refId: 'lm_carcelen',
  ),
  Place(
    name: 'Parque La Carolina',
    subtitle: 'Parque, norte de Quito',
    position: LatLng(-0.1835, -78.4847),
    kind: PlaceKind.landmark,
    refId: 'lm_carolina',
  ),
  Place(
    name: 'Centro Histórico / Plaza Grande',
    subtitle: 'Plaza de la Independencia',
    position: LatLng(-0.2201, -78.5123),
    kind: PlaceKind.landmark,
    refId: 'lm_plaza_grande',
  ),
  Place(
    name: 'Calderón',
    subtitle: 'Parroquia, norte de Quito',
    position: LatLng(-0.0980, -78.4220),
    kind: PlaceKind.landmark,
    refId: 'lm_calderon',
  ),
  Place(
    name: 'Guamaní',
    subtitle: 'Parroquia, sur de Quito',
    position: LatLng(-0.3320, -78.5530),
    kind: PlaceKind.landmark,
    refId: 'lm_guamani',
  ),
  Place(
    name: 'Parque El Ejido',
    subtitle: 'Parque, centro norte de Quito',
    position: LatLng(-0.2088, -78.4985),
    kind: PlaceKind.landmark,
    refId: 'lm_ejido',
  ),
  Place(
    name: 'Plaza Foch (La Mariscal)',
    subtitle: 'Barrio, centro norte de Quito',
    position: LatLng(-0.2028, -78.4908),
    kind: PlaceKind.landmark,
    refId: 'lm_foch',
  ),
  Place(
    name: 'Estadio Olímpico Atahualpa',
    subtitle: 'Av. 6 de Diciembre y Naciones Unidas',
    position: LatLng(-0.1772, -78.4765),
    kind: PlaceKind.landmark,
    refId: 'lm_atahualpa',
  ),
];

final _landmarkIndex = PlaceIndex.build(
  kLandmarks,
  priors: List.filled(kLandmarks.length, 85),
);

final _stopIndexes = Expando<PlaceIndex>();

PlaceIndex _stopIndex(TransitNetwork network) => _stopIndexes[network] ??= () {
  final stops = [for (final s in network.stops) Place.stop(s)];
  return PlaceIndex.build(
    stops,
    priors: [
      for (final s in network.stops)
        s.modes.contains(TransitMode.metro)
            ? 70
            : s.modes.length > 1
            ? 60
            : 40,
    ],
    // "Metro", "parada de trole": the nearest one.
    kinds: [
      for (final s in network.stops)
        [
          for (final m in s.modes)
            for (final what in const ['', 'Parada ', 'Estación '])
              '$what${m.label}',
          'Parada',
          'Parada bus',
        ].join('/'),
    ],
  );
}();

/// Lines whose rider-facing name starts with [query]: "guadal" finds the
/// Guadalajara, "c4" the Trole C4.
List<TransitLine> searchLines(
  String query,
  TransitNetwork network, {
  int limit = 3,
}) {
  final q = normalizeForSearch(query).trim();
  if (q.length < 2) return const [];
  return [
    for (final l in network.lines)
      if (normalizeForSearch(l.code) == q ||
          (q.length > 2 && normalizeForSearch(l.shortName).startsWith(q)))
        l,
  ].take(limit).toList();
}

/// "Where to?" autocomplete over saved places, stops, Quito's known places
/// and businesses ([pois]) and street corners ("Amazonas y Colón",
/// resolved on [streets], [roads] or from business addresses).
///
/// Word-prefix matching with typo tolerance (see [PlaceIndex]); ranking =
/// text match + source priority + popularity + closeness to [near]. A
/// business at the same spot as a stop or landmark of the same name is
/// dropped; stops sharing a name across modes are kept (their subtitle
/// shows the mode).
List<Place> searchPlaces(
  String query, {
  TransitNetwork? network,
  List<Place> saved = const [],
  PlaceIndex? pois,
  RoadNetwork? roads,
  StreetGraph? streets,
  LatLng? near,
  int limit = 12,
}) {
  final tokens = queryTokens(query);
  if (tokens.isEmpty) return const [];
  final stops = network == null ? null : _stopIndex(network);
  final hits = <PlaceHit>[
    if (findIntersection(
          query,
          streets: streets,
          roads: roads,
          pois: pois,
          near: near,
        )
        case final c?)
      PlaceHit(c, 10),
    // A saved "Gimnasio" is the rider's, however near another one is.
    if (saved.isNotEmpty)
      for (final h in PlaceIndex.build(
        saved,
      ).search(tokens, near: near, bias: 0.5))
        PlaceHit(
          h.place,
          listEquals(queryTokens(h.place.name), tokens) ? h.score + 1 : h.score,
        ),
    // Until the known places load; they include all of these.
    if (pois == null || !pois.hasKnown)
      ..._landmarkIndex.search(tokens, near: near, limit: limit),
    if (stops != null)
      ...stops.search(tokens, near: near, bias: 0.1, limit: limit),
    // One letter matches half the city: wait for the second.
    if (pois != null && query.trim().length >= 2)
      ...pois.search(
        tokens,
        near: near,
        // "Estación del metro" is any of them, not the café called that.
        bias: near != null && (stops?.isKind(tokens) ?? false) ? -0.6 : 0,
        limit: limit * 2,
      ),
  ];
  final order = [for (var i = 0; i < hits.length; i++) i]
    ..sort((a, b) {
      final c = hits[b].score.compareTo(hits[a].score);
      return c != 0 ? c : a.compareTo(b);
    });
  String key(Place p) =>
      '${queryTokens(p.name).join(' ')}|'
      '${(p.position.latitude * 700).round()}|'
      '${(p.position.longitude * 700).round()}';
  final taken = {
    for (final h in hits)
      if (h.place.kind != PlaceKind.poi) key(h.place),
  };
  final out = <Place>[];
  final seenPoi = <String>{};
  for (final i in order) {
    final p = hits[i].place;
    if (p.kind == PlaceKind.poi) {
      final k = key(p);
      // Same name and address: one place listed twice in the source.
      final same = '${p.name}|${p.subtitle}';
      if (taken.contains(k) || !seenPoi.add(k) || !seenPoi.add(same)) {
        continue;
      }
    }
    out.add(p);
    if (out.length == limit) break;
  }
  return out;
}
