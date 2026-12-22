import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app.dart';
import 'data/providers.dart';
import 'features/profile/application/settings_controller.dart';
import 'firebase_options.dart';

/// App entry point.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final results = await Future.wait<Object?>([
    SharedPreferences.getInstance(),
    _initFirebase(),
  ]);
  final prefs = results[0]! as SharedPreferences;
  final firebaseReady = results[1]! as bool;
  runApp(
    ProviderScope(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        firebaseReadyProvider.overrideWithValue(firebaseReady),
      ],
      // Errors (e.g. missing dataset) surface immediately with a Reintentar
      // button instead of silent automatic retries.
      retry: (_, _) => null,
      child: const MuevemeApp(),
    ),
  );
}

/// Initializes Firebase when configured for this platform. Never blocks the
/// app for long nor crashes it: on failure, reports fall back to local mode.
Future<bool> _initFirebase() async {
  final options = DefaultFirebaseOptions.currentPlatform;
  if (options == null) return false;
  try {
    await Firebase.initializeApp(options: options)
        .timeout(const Duration(seconds: 8));
    // Anonymous session (no personal data). Not awaited: works offline and
    // the reports repository signs in again on demand if this fails.
    final auth = FirebaseAuth.instance;
    if (auth.currentUser == null) {
      unawaited(
        auth.signInAnonymously().then<void>(
          (_) {},
          onError: (Object e) {
            debugPrint('Firebase anonymous sign-in failed: $e');
          },
        ),
      );
    }
    return true;
  } on Object catch (e) {
    debugPrint('Firebase not available, using local reports: $e');
    return false;
  }
}
