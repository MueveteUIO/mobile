import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/widgets/haptics.dart';
import '../../../data/storage.dart';

export '../../../data/storage.dart';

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
    this.voice = false,
    this.shareRides = false,
    this.onboardingDone = false,
  });

  final ThemeMode themeMode;
  final bool reducedFare;
  final bool reduceMotion;
  final bool vibration;

  /// Whether the cues of a trip are also said aloud. Off until asked for: a
  /// phone that speaks on a full bus is a surprise.
  final bool voice;

  /// Whether finished rides help everybody's times. Off until asked for.
  final bool shareRides;
  final bool onboardingDone;

  AppSettings copyWith({
    ThemeMode? themeMode,
    bool? reducedFare,
    bool? reduceMotion,
    bool? vibration,
    bool? voice,
    bool? shareRides,
    bool? onboardingDone,
  }) => AppSettings(
    themeMode: themeMode ?? this.themeMode,
    reducedFare: reducedFare ?? this.reducedFare,
    reduceMotion: reduceMotion ?? this.reduceMotion,
    vibration: vibration ?? this.vibration,
    voice: voice ?? this.voice,
    shareRides: shareRides ?? this.shareRides,
    onboardingDone: onboardingDone ?? this.onboardingDone,
  );

  @override
  bool operator ==(Object other) =>
      other is AppSettings &&
      other.themeMode == themeMode &&
      other.reducedFare == reducedFare &&
      other.reduceMotion == reduceMotion &&
      other.vibration == vibration &&
      other.voice == voice &&
      other.shareRides == shareRides &&
      other.onboardingDone == onboardingDone;

  @override
  int get hashCode => Object.hash(
    themeMode,
    reducedFare,
    reduceMotion,
    vibration,
    voice,
    shareRides,
    onboardingDone,
  );
}

/// Persists [AppSettings] in shared preferences.
class SettingsController extends Notifier<AppSettings> {
  static const _kTheme = 'settings.themeMode';
  static const _kReduced = 'settings.reducedFare';
  static const _kMotion = 'settings.reduceMotion';
  static const _kVibration = 'settings.vibration';
  static const _kVoice = 'settings.voice';
  static const _kShare = 'settings.shareRides';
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
      voice: p.getBool(_kVoice) ?? false,
      shareRides: p.getBool(_kShare) ?? false,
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

  void setVoice(bool v) {
    state = state.copyWith(voice: v);
    _prefs.setBool(_kVoice, v);
  }

  void setShareRides(bool v) {
    state = state.copyWith(shareRides: v);
    _prefs.setBool(_kShare, v);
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
