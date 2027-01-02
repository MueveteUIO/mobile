import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maplibre_gl/maplibre_gl.dart';

/// MapLibre without MapLibre: keeps what it is asked to draw and where the
/// camera goes, so that the phone's maps can be tested. It answers at once.
class FakeMapEngine extends MapLibrePlatform {
  /// Takes the place of the engine for the rest of the test.
  static FakeMapEngine install() {
    final engine = FakeMapEngine();
    final before = MapLibrePlatform.createInstance;
    MapLibrePlatform.createInstance = () => engine;
    addTearDown(() => MapLibrePlatform.createInstance = before);
    return engine;
  }

  /// Like [install], with one for each map there is: the last one is that of
  /// the page on top.
  static List<FakeMapEngine> installEach() {
    final engines = <FakeMapEngine>[];
    final before = MapLibrePlatform.createInstance;
    MapLibrePlatform.createInstance = () {
      final engine = FakeMapEngine();
      engines.add(engine);
      return engine;
    };
    addTearDown(() => MapLibrePlatform.createInstance = before);
    return engines;
  }

  /// What each source holds now.
  final sources = <String, Map<String, dynamic>>{};

  /// The layers of signs and names, from the bottom up: when two of them want
  /// the same place, the last one has it.
  final symbols = <String>[];

  /// The layer that each line was put under; null, over everything.
  final lines = <String, String?>{};

  /// The layers put out of sight.
  final hidden = <String>{};

  /// Where the map was when it opened: latitude, longitude and zoom.
  late (double, double, double) opened;

  /// Every place the camera was sent to, in order.
  final cameras = <Object?>[];

  /// The points of every feature of [source], as (longitude, latitude).
  List<(double, double)> pointsOf(String source) {
    final out = <(double, double)>[];
    void walk(Object? c) {
      if (c case [final num x, final num y]) {
        out.add((x.toDouble(), y.toDouble()));
      } else if (c is List) {
        c.forEach(walk);
      }
    }

    for (final f in sources[source]?['features'] as List? ?? const []) {
      walk(((f as Map)['geometry'] as Map)['coordinates']);
    }
    return out;
  }

  /// The features of [source], as they were given.
  List<Map<String, dynamic>> featuresOf(String source) => [
    for (final f in sources[source]?['features'] as List? ?? const [])
      (f as Map).cast<String, dynamic>(),
  ];

  /// Touches the feature [id] on [layer].
  void touch(String layer, String id) => onFeatureTappedPlatform({
    'id': id,
    'layerId': layer,
    'point': const Point<double>(0, 0),
    'latLng': const LatLng(0, 0),
  });

  @override
  Widget buildView(
    Map<String, dynamic> creationParams,
    OnPlatformViewCreatedCallback onPlatformViewCreated,
    Set<Factory<OneSequenceGestureRecognizer>>? gestureRecognizers,
  ) {
    final camera = creationParams['initialCameraPosition'] as Map;
    final target = camera['target'] as List;
    opened = (
      (target[0] as num).toDouble(),
      (target[1] as num).toDouble(),
      (camera['zoom'] as num).toDouble(),
    );
    return _View(() {
      onPlatformViewCreated(0);
      Future.microtask(() => onMapStyleLoadedPlatform(null));
    });
  }

  @override
  Future<void> addGeoJsonSource(
    String sourceId,
    Map<String, dynamic> geojson, {
    String? promoteId,
  }) async => sources[sourceId] = geojson;

  @override
  Future<void> setGeoJsonSource(
    String sourceId,
    Map<String, dynamic> geojson,
  ) async => sources[sourceId] = geojson;

  @override
  Future<void> addLineLayer(
    String sourceId,
    String layerId,
    Map<String, dynamic> properties, {
    String? belowLayerId,
    String? sourceLayer,
    double? minzoom,
    double? maxzoom,
    dynamic filter,
    required bool enableInteraction,
  }) async => lines[layerId] = belowLayerId;

  @override
  Future<void> addSymbolLayer(
    String sourceId,
    String layerId,
    Map<String, dynamic> properties, {
    String? belowLayerId,
    String? sourceLayer,
    double? minzoom,
    double? maxzoom,
    dynamic filter,
    required bool enableInteraction,
  }) async {
    // Under one of the style, it goes below all the ones added.
    final at = belowLayerId == null
        ? symbols.length
        : max(0, symbols.indexOf(belowLayerId));
    symbols.insert(at, layerId);
  }

  @override
  Future<void> setLayerVisibility(String layerId, bool visible) async =>
      visible ? hidden.remove(layerId) : hidden.add(layerId);

  @override
  Future<bool?> moveCamera(CameraUpdate cameraUpdate) async {
    cameras.add(cameraUpdate.toJson());
    return true;
  }

  @override
  Future<bool?> animateCamera(
    CameraUpdate cameraUpdate, {
    Duration? duration,
  }) => moveCamera(cameraUpdate);

  @override
  Future<CameraPosition?> updateMapOptions(
    Map<String, dynamic> optionsUpdate,
  ) async => null;

  /// Layers, images and the rest: done, and nothing to look at.
  @override
  dynamic noSuchMethod(Invocation invocation) => Future<void>.value();
}

class _View extends StatefulWidget {
  const _View(this.onCreated);

  final VoidCallback onCreated;

  @override
  State<_View> createState() => _ViewState();
}

class _ViewState extends State<_View> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => widget.onCreated());
  }

  @override
  Widget build(BuildContext context) => const SizedBox.expand();
}
