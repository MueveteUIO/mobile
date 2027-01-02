import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:maplibre_gl/maplibre_gl.dart' as ml;

import '../../../core/theme/app_tokens.dart';
import 'vector_map.dart';

/// The stroke of what one rides, the same wherever a route is drawn: wide,
/// cased, in the colour of its mode, and with arrows along it. Without them a
/// line does not say which way its bus goes, and whoever does not know the
/// city has no other way to tell.

const _solid = [
  '!',
  ['get', 'walk'],
];

/// Draws the rides of [source] (its features without `walk`) under
/// [belowLayerId]. The layers are `<layerId>-casing`, `<layerId>` and
/// `<layerId>-way`.
Future<void> addRouteLine(
  ml.MapLibreMapController map,
  String source,
  String layerId, {
  required Color casing,
  required Brightness brightness,
  Object opacity = 1.0,
  double extra = 0,
  String? belowLayerId,
}) async {
  // Over the whole city as much as at the door: never lost among the streets,
  // never wider than one.
  List<Object> width(double more) => [
    'interpolate',
    ['linear'],
    ['zoom'],
    10,
    5 + more + extra,
    13,
    7 + more + extra,
    17,
    8 + more + extra,
  ];
  for (final (id, color, more) in [
    ('$layerId-casing', cssHex(casing.toARGB32()), 4.0),
    (layerId, const ['get', 'color'], 0.0),
  ]) {
    await map.addLineLayer(
      source,
      id,
      ml.LineLayerProperties(
        lineColor: color,
        lineOpacity: opacity,
        lineWidth: width(more),
        lineCap: 'round',
        lineJoin: 'round',
      ),
      filter: _solid,
      belowLayerId: belowLayerId,
      enableInteraction: false,
    );
  }
  await addWayArrows(
    map,
    source,
    '$layerId-way',
    brightness: brightness,
    opacity: opacity,
    size: const [
      'interpolate',
      ['linear'],
      ['zoom'],
      10,
      0.85,
      13,
      0.95,
      17,
      1.15,
    ],
    filter: _solid,
    belowLayerId: belowLayerId,
  );
}

/// Arrows along the strokes of [source], pointing where the bus goes.
Future<void> addWayArrows(
  ml.MapLibreMapController map,
  String source,
  String layerId, {
  required Brightness brightness,
  Object opacity = 1.0,
  Object size = 1.0,
  Object? offset,
  double every = 48,
  Object? filter,
  double? minzoom,
  String? belowLayerId,
}) async {
  // The text that reads over the colour of a mode is the mark that does.
  final ink = brightness == Brightness.dark
      ? AppModeColors.onModeDark
      : AppModeColors.onModeLight;
  final image = 'way-${brightness.name}';
  await addImages(map, {image: _arrowPng(ink)});
  await map.addSymbolLayer(
    source,
    layerId,
    ml.SymbolLayerProperties(
      symbolPlacement: 'line',
      symbolSpacing: every,
      iconImage: image,
      iconSize: size,
      iconOffset: offset,
      iconOpacity: opacity,
      iconPitchAlignment: 'map',
      iconRotationAlignment: 'map',
      iconAllowOverlap: true,
      iconIgnorePlacement: true,
    ),
    filter: filter,
    minzoom: minzoom,
    belowLayerId: belowLayerId,
    enableInteraction: false,
  );
}

/// A chevron that points right, as the stroke runs.
Future<Uint8List> _arrowPng(Color ink) async {
  const size = 8.0;
  final rec = ui.PictureRecorder();
  Canvas(rec)
    ..scale(imageScale)
    ..drawPath(
      Path()
        ..moveTo(2.9, 1.6)
        ..lineTo(5.4, 4)
        ..lineTo(2.9, 6.4),
      Paint()
        ..color = ink
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.7
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  final px = (size * imageScale).ceil();
  final image = await rec.endRecording().toImage(px, px);
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  return data!.buffer.asUint8List();
}
