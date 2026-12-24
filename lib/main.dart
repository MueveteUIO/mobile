import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app.dart';
import 'data/providers.dart';
import 'features/map/application/location_controller.dart';
import 'features/map/vector/map_files.dart';

/// App entry point.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final (prefs, _, place) = await (
    SharedPreferences.getInstance(),
    MapFiles.unpack(),
    openingPlace(GeolocatorLocationService()),
  ).wait;
  runApp(
    ProviderScope(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        openingPlaceProvider.overrideWithValue(place),
      ],
      // Errors (e.g. missing dataset) surface immediately with a Reintentar
      // button instead of silent automatic retries.
      retry: (_, _) => null,
      child: const MuevemeApp(),
    ),
  );
}
