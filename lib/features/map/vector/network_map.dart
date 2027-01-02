import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';
import 'package:maplibre_gl/maplibre_gl.dart' as ml;

import '../../../core/theme/app_tokens.dart';
import '../../../data/models/models.dart';
import 'home_layers.dart';
import 'map_style.dart';
import 'place_layers.dart';
import 'sign_homes.dart';
import 'transit_layers.dart';
import 'vector_map.dart';

/// Draws the whole network once on a map that only needs it to find one's
/// way: lines, stops, signs, the [places] of this person and where they are.
/// Nothing of it can be tapped. The home map draws the same, but keeps it up
/// to date.
Future<void> drawNetwork(
  ml.MapLibreMapController map,
  BuildContext context, {
  required TransitNetwork network,
  List<MapPlace> places = const [],
  LatLng? rider,
}) async {
  final theme = Theme.of(context);
  final brightness = theme.brightness;
  final ring = theme.colorScheme.surfaceContainerLowest;
  final ink = MapInk.of(context);
  final lines = network.lines;
  final signed = lines.where(alwaysSigned).toList();
  try {
    await map.addGeoJsonSource(
      'lines',
      homeLines(lines, brightness: brightness, faded: true),
    );
    await addLineLayers(
      map,
      'lines',
      casing: brightness == Brightness.dark
          ? AppColorsDark.mapCasing
          : AppColorsLight.mapCasing,
      belowLayerId: firstLabelLayer,
    );
    await addBusLines(map, 'lines', minzoom: 14);
    await addStopsAndSigns(
      map,
      ink: ink,
      brightness: brightness,
      ring: ring,
      tappable: false,
    );
    await addPlacesLayer(map, ink: ink, tappable: false);
    await addRider(map, at: rider);
    await map.setGeoJsonSource('places', placeFeatures(places));
    await map.setGeoJsonSource('stops', stopFeatures(network.stops));
    await addSignImages(map, signed, brightness, {});
    await map.setGeoJsonSource(
      'signs',
      signFeatures(
        signed,
        homes: signHomesOf(network),
        stops: network.stopById,
      ),
    );
  } catch (e) {
    // The theme changed or the page closed meanwhile: the new style, if
    // there is one, starts over.
    debugPrint('drawNetwork: interrupted ($e)');
  }
}
