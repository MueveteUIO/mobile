import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../profile/application/settings_controller.dart';
import '../widgets/uio_map.dart';

/// Map type picked in the layers sheet (Google Maps "Tipo de mapa").
enum MapBaseType {
  predeterminado('Normal', Icons.map_outlined),
  satelite('Satélite', Icons.satellite_alt_outlined),
  relieve('Relieve', Icons.terrain_outlined),
  transporte('Transporte', Icons.directions_bus_outlined);

  const MapBaseType(this.label, this.icon);

  final String label;
  final IconData icon;

  /// Tile style for this type in the ambient [brightness].
  UioTileStyle tileStyle(Brightness brightness) => switch (this) {
    predeterminado =>
      brightness == Brightness.dark ? UioTileStyle.osmDark : UioTileStyle.osm,
    satelite => UioTileStyle.satellite,
    relieve => UioTileStyle.terrain,
    transporte => UioTileStyle.transport,
  };
}

/// What the map shows, persisted across launches.
@immutable
class MapLayers {
  const MapLayers({
    this.base = MapBaseType.predeterminado,
    this.traffic = false,
    this.lines = true,
    this.stops = true,
    this.reports = true,
  });

  final MapBaseType base;
  final bool traffic;
  final bool lines;
  final bool stops;
  final bool reports;

  MapLayers copyWith({
    MapBaseType? base,
    bool? traffic,
    bool? lines,
    bool? stops,
    bool? reports,
  }) => MapLayers(
    base: base ?? this.base,
    traffic: traffic ?? this.traffic,
    lines: lines ?? this.lines,
    stops: stops ?? this.stops,
    reports: reports ?? this.reports,
  );

  @override
  bool operator ==(Object other) =>
      other is MapLayers &&
      other.base == base &&
      other.traffic == traffic &&
      other.lines == lines &&
      other.stops == stops &&
      other.reports == reports;

  @override
  int get hashCode => Object.hash(base, traffic, lines, stops, reports);
}

class MapLayersController extends Notifier<MapLayers> {
  static const _kBase = 'map.base';
  static const _kTraffic = 'map.traffic';
  static const _kLines = 'map.lines';
  static const _kStops = 'map.stops';
  static const _kReports = 'map.reports';

  @override
  MapLayers build() {
    final p = ref.watch(sharedPreferencesProvider);
    final base = p.getString(_kBase);
    return MapLayers(
      base: MapBaseType.values.firstWhere(
        (b) => b.name == base,
        orElse: () => MapBaseType.predeterminado,
      ),
      traffic: p.getBool(_kTraffic) ?? false,
      lines: p.getBool(_kLines) ?? true,
      stops: p.getBool(_kStops) ?? true,
      reports: p.getBool(_kReports) ?? true,
    );
  }

  void setBase(MapBaseType b) {
    state = state.copyWith(base: b);
    ref.read(sharedPreferencesProvider).setString(_kBase, b.name);
  }

  void setTraffic(bool v) {
    state = state.copyWith(traffic: v);
    ref.read(sharedPreferencesProvider).setBool(_kTraffic, v);
  }

  void setLines(bool v) {
    state = state.copyWith(lines: v);
    ref.read(sharedPreferencesProvider).setBool(_kLines, v);
  }

  void setStops(bool v) {
    state = state.copyWith(stops: v);
    ref.read(sharedPreferencesProvider).setBool(_kStops, v);
  }

  void setReports(bool v) {
    state = state.copyWith(reports: v);
    ref.read(sharedPreferencesProvider).setBool(_kReports, v);
  }
}

final mapLayersProvider = NotifierProvider<MapLayersController, MapLayers>(
  MapLayersController.new,
);
