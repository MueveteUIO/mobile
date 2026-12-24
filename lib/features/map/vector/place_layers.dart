import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:maplibre_gl/maplibre_gl.dart' as ml;

import '../../../core/clock.dart';
import '../../../core/theme/app_tokens.dart';
import '../../planner/application/habits.dart';
import '../../planner/application/saved_places.dart';
import '../../routing/application/places.dart';
import 'transit_layers.dart';
import 'vector_map.dart';

/// The places of this person on their map: the ones they saved and the ones
/// they keep going to. They are the suns of the brand, so that nobody takes
/// them for a stop or a report.

/// A place of this person.
@immutable
class MapPlace {
  const MapPlace({required this.id, required this.mark, required this.place});

  final String id;

  /// Name of its image in the style.
  final String mark;

  /// The place, with the name they gave it.
  final Place place;
}

String _markOf(SavedPlaceKind k) => 'place-${k.name}';
const _frequent = 'place-frequent';

/// What the map shows of this person, all of it kept on their phone.
final mapPlacesProvider = Provider<List<MapPlace>>((ref) {
  final saved = ref.watch(savedPlacesProvider);
  final often = ref
      .watch(habitsProvider)
      .frequent(
        ref.read(clockProvider)(),
        known: [for (final s in saved) s.place.position],
      );
  return [
    for (final s in saved)
      MapPlace(id: s.id, mark: _markOf(s.kind), place: s.asPlace),
    for (final (i, p) in often.indexed)
      MapPlace(id: 'frequent-$i', mark: _frequent, place: p),
  ];
});

Map<String, Object> placeFeatures(List<MapPlace> places) => Geo.collection([
  for (final p in places)
    Geo.point(p.place.position, {'icon': p.mark, 'name': p.place.name}, p.id),
]);

/// Adds the source and the layer `places`, over everything there is.
Future<void> addPlacesLayer(
  ml.MapLibreMapController map, {
  required MapInk ink,
  bool tappable = true,
}) async {
  final marks = {
    for (final k in SavedPlaceKind.values) _markOf(k): k.icon,
    _frequent: Icons.history,
  };
  for (final MapEntry(:key, :value) in marks.entries) {
    await map.addImage(
      key,
      // The sun is the same by day and by night.
      await markerPng(
        icon: value,
        color: AppColorsLight.onTertiaryContainer,
        fill: AppColorsLight.tertiaryContainer,
        ring: AppColorsLight.onTertiaryContainer,
        size: 32,
        iconSize: 17,
        shadow: true,
      ),
      false,
      imageScale,
    );
  }
  await map.addGeoJsonSource('places', Geo.collection(const []));
  await map.addSymbolLayer(
    'places',
    'places',
    ink
        .label(size: 15, offset: 1.2)
        .copyWith(
          ml.SymbolLayerProperties(
            iconImage: const ['get', 'icon'],
            iconSize: ink.letters,
            iconAllowOverlap: true,
            textOptional: true,
          ),
        ),
    enableInteraction: tappable,
  );
}
