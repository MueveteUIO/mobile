import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'trip_follower.dart';

/// Reaches a rider who is not looking: phone in the pocket, screen off or
/// another app open.
abstract interface class TripAlerts {
  /// Asks the system for permission. Trips work without it.
  Future<void> prepare();
  Future<void> show(TripAlert alert, {required bool vibrate});
  Future<void> clear();
}

class LocalTripAlerts implements TripAlerts {
  final _plugin = FlutterLocalNotificationsPlugin();
  bool _ready = false;

  /// One notification: "bájate" takes the place of "prepárate".
  static const _id = 1;

  bool get _supported =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  @override
  Future<void> prepare() async {
    if (!_supported) return;
    try {
      _ready =
          await _plugin.initialize(
            settings: const InitializationSettings(
              android: AndroidInitializationSettings('ic_stat_trip'),
              iOS: DarwinInitializationSettings(requestBadgePermission: false),
            ),
          ) ??
          false;
      await _plugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >()
          ?.requestNotificationsPermission();
    } catch (e) {
      debugPrint('Trip alerts unavailable: $e');
    }
  }

  @override
  Future<void> show(TripAlert alert, {required bool vibrate}) async {
    if (!_ready) return;
    final stop = alert.stop.name;
    final (title, body, pattern) = switch (alert.cue) {
      TripCue.prepare => (
        'Prepárate para bajar',
        '$stop, en 2 paradas',
        const [0, 400],
      ),
      TripCue.getOff => (
        'Bájate en la próxima parada',
        stop,
        const [0, 700, 250, 700, 250, 700],
      ),
      TripCue.here => ('Bájate aquí', stop, const [0, 1200, 250, 1200]),
    };
    // By the timetable nobody is told to get off: the sign of the station
    // has the last word.
    final (says, where) = switch (alert) {
      (cue: TripCue.prepare, stop: _, estimated: true) => (
        title,
        '$stop, en unas 2 paradas',
      ),
      (cue: TripCue.getOff, stop: _, estimated: true) => (
        'La próxima puede ser la tuya',
        stop,
      ),
      _ => (title, body),
    };
    try {
      await _plugin.show(
        id: _id,
        title: says,
        body: where,
        notificationDetails: NotificationDetails(
          // Android fixes a channel's vibration when it creates it, so
          // there is one channel with it and one without.
          android: AndroidNotificationDetails(
            vibrate ? 'trip_${alert.cue.name}' : 'trip_still',
            vibrate ? title : 'Avisos de parada, sin vibrar',
            importance: Importance.max,
            priority: Priority.max,
            category: AndroidNotificationCategory.navigation,
            visibility: NotificationVisibility.public,
            enableVibration: vibrate,
            vibrationPattern: vibrate ? Int64List.fromList(pattern) : null,
          ),
          iOS: const DarwinNotificationDetails(
            interruptionLevel: InterruptionLevel.timeSensitive,
          ),
        ),
      );
    } catch (e) {
      debugPrint('Trip alert not shown: $e');
    }
  }

  @override
  Future<void> clear() async {
    if (!_ready) return;
    try {
      await _plugin.cancel(id: _id);
    } catch (_) {}
  }
}

final tripAlertsProvider = Provider<TripAlerts>((ref) => LocalTripAlerts());
