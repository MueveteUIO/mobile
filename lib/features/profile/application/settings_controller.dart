import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/widgets/haptics.dart';

/// Local key-value storage. Overridden in `main()` (and tests) with an
/// instance obtained from `SharedPreferences.getInstance()`.
final sharedPreferencesProvider = Provider<SharedPreferences>(
  (ref) => throw UnimplementedError(
    'Override sharedPreferencesProvider in ProviderScope',
  ),
);

/// Whether map tiles are downloaded (disabled in widget tests).
final mapTilesEnabledProvider = Provider<bool>((ref) => true);

/// User preferences (profile screen).
@immutable
class AppSettings {
  const AppSettings({
    this.themeMode = ThemeMode.system,
    this.reducedFare = false,
    this.reduceMotion = false,
    this.vibration = true,
    this.onboardingDone = false,
  });

  final ThemeMode themeMode;
  final bool reducedFare;
  final bool reduceMotion;
  final bool vibration;
  final bool onboardingDone;

  AppSettings copyWith({
    ThemeMode? themeMode,
    bool? reducedFare,
    bool? reduceMotion,
    bool? vibration,
    bool? onboardingDone,
  }) => AppSettings(
    themeMode: themeMode ?? this.themeMode,
    reducedFare: reducedFare ?? this.reducedFare,
    reduceMotion: reduceMotion ?? this.reduceMotion,
    vibration: vibration ?? this.vibration,
    onboardingDone: onboardingDone ?? this.onboardingDone,
  );

  @override
  bool operator ==(Object other) =>
      other is AppSettings &&
      other.themeMode == themeMode &&
      other.reducedFare == reducedFare &&
      other.reduceMotion == reduceMotion &&
      other.vibration == vibration &&
      other.onboardingDone == onboardingDone;

  @override
  int get hashCode => Object.hash(
    themeMode,
    reducedFare,
    reduceMotion,
    vibration,
    onboardingDone,
  );
}

/// Persists [AppSettings] in shared preferences.
class SettingsController extends Notifier<AppSettings> {
  static const _kTheme = 'settings.themeMode';
  static const _kReduced = 'settings.reducedFare';
  static const _kMotion = 'settings.reduceMotion';
  static const _kVibration = 'settings.vibration';
  static const _kOnboarding = 'settings.onboardingDone';

  SharedPreferences get _prefs => ref.read(sharedPreferencesProvider);

  @override
  AppSettings build() {
    final p = ref.watch(sharedPreferencesProvider);
    final theme = p.getString(_kTheme);
    return AppSettings(
      themeMode: ThemeMode.values.firstWhere(
        (m) => m.name == theme,
        orElse: () => ThemeMode.system,
      ),
      reducedFare: p.getBool(_kReduced) ?? false,
      reduceMotion: p.getBool(_kMotion) ?? false,
      vibration: p.getBool(_kVibration) ?? true,
      onboardingDone: p.getBool(_kOnboarding) ?? false,
    );
  }

  void setThemeMode(ThemeMode mode) {
    state = state.copyWith(themeMode: mode);
    _prefs.setString(_kTheme, mode.name);
  }

  void setReducedFare(bool v) {
    state = state.copyWith(reducedFare: v);
    _prefs.setBool(_kReduced, v);
  }

  void setReduceMotion(bool v) {
    state = state.copyWith(reduceMotion: v);
    _prefs.setBool(_kMotion, v);
  }

  void setVibration(bool v) {
    state = state.copyWith(vibration: v);
    _prefs.setBool(_kVibration, v);
  }

  void completeOnboarding() {
    state = state.copyWith(onboardingDone: true);
    _prefs.setBool(_kOnboarding, true);
  }

  /// Deletes every local datum (places, trips, recents, preferences) but
  /// keeps onboarding as completed.
  Future<void> clearLocalData() async {
    await _prefs.clear();
    await _prefs.setBool(_kOnboarding, true);
    ref.invalidateSelf();
  }
}

final settingsProvider = NotifierProvider<SettingsController, AppSettings>(
  SettingsController.new,
);

/// Tactile feedback honoring Perfil > Vibración.
final hapticsProvider = Provider<Haptics>(
  (ref) =>
      Haptics(enabled: ref.watch(settingsProvider.select((s) => s.vibration))),
);
