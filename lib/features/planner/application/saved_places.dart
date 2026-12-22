import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../profile/application/settings_controller.dart';
import '../../routing/application/places.dart';

/// Kind of saved place (Casa / U / Trabajo / otro).
enum SavedPlaceKind {
  home('Casa', Icons.home_outlined),
  uni('U', Icons.school_outlined),
  work('Trabajo', Icons.work_outline),
  other('Lugar', Icons.place_outlined);

  const SavedPlaceKind(this.defaultLabel, this.icon);
  final String defaultLabel;
  final IconData icon;

  /// Button text to add one ("la U" is fine as a chip, not as an action).
  String get addLabel => switch (this) {
    uni => 'Añadir universidad',
    other => 'Añadir otro lugar',
    _ => 'Añadir ${defaultLabel.toLowerCase()}',
  };
}

/// A place the user saved for one-tap planning.
@immutable
class SavedPlace {
  const SavedPlace({
    required this.id,
    required this.kind,
    required this.label,
    required this.place,
  });

  final String id;
  final SavedPlaceKind kind;
  final String label;
  final Place place;

  /// The place renamed with the user label, for search fields.
  Place get asPlace => Place(
    name: label,
    subtitle: place.name == label ? place.subtitle : place.name,
    position: place.position,
    kind: PlaceKind.saved,
    refId: id,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'kind': kind.name,
    'label': label,
    'place': place.toJson(),
  };

  static SavedPlace? tryFromJson(Object? raw) {
    if (raw is! Map) return null;
    final place = Place.tryFromJson(raw['place']);
    final id = raw['id'];
    if (place == null || id is! String) return null;
    final kind = SavedPlaceKind.values.firstWhere(
      (k) => k.name == raw['kind'],
      orElse: () => SavedPlaceKind.other,
    );
    return SavedPlace(
      id: id,
      kind: kind,
      label: (raw['label'] as String?) ?? kind.defaultLabel,
      place: place,
    );
  }
}

/// Saved places persisted in shared preferences.
class SavedPlacesController extends Notifier<List<SavedPlace>> {
  static const _key = 'planner.savedPlaces';

  @override
  List<SavedPlace> build() {
    final raw = ref.watch(sharedPreferencesProvider).getString(_key);
    if (raw == null) return const [];
    try {
      final list = jsonDecode(raw);
      if (list is! List) return const [];
      return [for (final e in list) ?SavedPlace.tryFromJson(e)];
    } on FormatException {
      return const [];
    }
  }

  void _save() => ref
      .read(sharedPreferencesProvider)
      .setString(_key, jsonEncode([for (final p in state) p.toJson()]));

  /// Inserts or replaces by id.
  void upsert(SavedPlace place) {
    final i = state.indexWhere((p) => p.id == place.id);
    state = i < 0
        ? [...state, place]
        : [...state.take(i), place, ...state.skip(i + 1)];
    _save();
  }

  void remove(String id) {
    state = [
      for (final p in state)
        if (p.id != id) p,
    ];
    _save();
  }

  SavedPlace? byId(String id) {
    for (final p in state) {
      if (p.id == id) return p;
    }
    return null;
  }
}

final savedPlacesProvider =
    NotifierProvider<SavedPlacesController, List<SavedPlace>>(
      SavedPlacesController.new,
    );

/// Recent searches (most recent first, max 8).
class RecentPlacesController extends Notifier<List<Place>> {
  static const _key = 'search.recents';
  static const max = 8;

  @override
  List<Place> build() {
    final raw = ref.watch(sharedPreferencesProvider).getString(_key);
    if (raw == null) return const [];
    try {
      final list = jsonDecode(raw);
      if (list is! List) return const [];
      return [for (final e in list) ?Place.tryFromJson(e)];
    } on FormatException {
      return const [];
    }
  }

  void add(Place place) {
    if (place.kind == PlaceKind.currentLocation) return;
    state = [
      place,
      for (final p in state)
        if (p.name != place.name || p.position != place.position) p,
    ].take(max).toList();
    ref
        .read(sharedPreferencesProvider)
        .setString(_key, jsonEncode([for (final p in state) p.toJson()]));
  }

  void clear() {
    state = const [];
    ref.read(sharedPreferencesProvider).remove(_key);
  }
}

final recentPlacesProvider =
    NotifierProvider<RecentPlacesController, List<Place>>(
      RecentPlacesController.new,
    );

/// Favorite line ids.
class FavoriteLinesController extends Notifier<Set<String>> {
  static const _key = 'lines.favorites';

  @override
  Set<String> build() =>
      (ref.watch(sharedPreferencesProvider).getStringList(_key) ?? const [])
          .toSet();

  void toggle(String id) {
    final next = {...state};
    if (!next.remove(id)) next.add(id);
    state = next;
    ref.read(sharedPreferencesProvider).setStringList(_key, next.toList());
  }
}

final favoriteLinesProvider =
    NotifierProvider<FavoriteLinesController, Set<String>>(
      FavoriteLinesController.new,
    );
