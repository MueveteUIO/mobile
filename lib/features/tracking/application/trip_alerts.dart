import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/notifications.dart';
import '../../../core/platform/say_aloud.dart';
import '../../../core/theme/app_tokens.dart';
import 'live_trip.dart';
import 'trip_follower.dart';

/// Reaches a rider who is not looking: phone in the pocket, screen off or
/// another app open.
abstract interface class TripAlerts {
  /// Asks the system for permission. Trips work without it.
  Future<void> prepare();
  Future<void> show(TripAlert alert, {required bool vibrate});

  /// The same words as [show], aloud.
  Future<void> say(TripAlert alert);

  /// Anything else, aloud: the next corner, the bus to take.
  Future<void> tell(String words);
  Future<void> clear();
}

/// What a cue says, on the screen of a locked phone or aloud: what to do and
/// where. By the timetable nobody is told to get off: the sign of the station
/// has the last word.
(String, String) cueWords(TripAlert alert) {
  final (:cue, :stop, :estimated, :left) = alert;
  final soon = switch (left?.inSeconds) {
    null => null,
    < 90 => 'en un minuto',
    final s => 'en unos ${(s / 60).round()} minutos',
  };
  return switch (cue) {
    TripCue.prepare => (
      'Prepárate para bajar',
      '${stop.name}, ${soon ?? 'en ${estimated ? 'unas ' : ''}2 paradas'}',
    ),
    // Where the stops cannot be counted, the next one may not be theirs.
    TripCue.getOff when soon != null => ('Bájate $soon', stop.name),
    TripCue.getOff => (
      estimated
          ? 'La próxima puede ser la tuya'
          : 'Bájate en la próxima parada',
      stop.name,
    ),
    TripCue.here => ('Bájate aquí', stop.name),
    TripCue.missed => (
      'Bájate en la próxima parada',
      'Te pasaste de ${stop.name}',
    ),
    TripCue.backwards ||
    TripCue.otherBus => (wrongBusWords(cue), 'Bájate en ${stop.name}'),
  };
}

/// Why the rider should leave the bus they are on. It is what their way says:
/// some buses go round a block before taking their route.
String wrongBusWords(TripCue cue) => cue == TripCue.backwards
    ? 'Parece que vas en sentido contrario'
    : 'Parece que no es tu bus';

class LocalTripAlerts implements TripAlerts {
  LocalTripAlerts(this._notifications);

  final AppNotifications _notifications;
  bool _ready = false;

  /// One notification: "bájate" takes the place of "prepárate".
  static const _id = 1;

  @override
  Future<void> prepare() async {
    _ready = await _notifications.ready();
    if (_ready) await _notifications.askPermission();
  }

  @override
  Future<void> show(TripAlert alert, {required bool vibrate}) async {
    if (!_ready) return;
    final (title, body) = cueWords(alert);
    final (channel, pattern) = switch (alert.cue) {
      TripCue.prepare => ('Prepárate para bajar', const [0, 400]),
      TripCue.getOff || TripCue.missed => (
        'Bájate en la próxima parada',
        const [0, 700, 250, 700, 250, 700],
      ),
      TripCue.here => ('Bájate aquí', const [0, 1200, 250, 1200]),
      TripCue.backwards ||
      TripCue.otherBus => (title, const [0, 700, 250, 700, 250, 700]),
    };
    try {
      await _notifications.plugin.show(
        id: _id,
        title: title,
        body: body,
        payload: LiveTrip.link,
        notificationDetails: NotificationDetails(
          // Android fixes a channel's vibration when it creates it, so
          // there is one channel with it and one without.
          android: AndroidNotificationDetails(
            vibrate ? 'trip_${alert.cue.name}' : 'trip_still',
            vibrate ? channel : 'Avisos de parada, sin vibrar',
            importance: Importance.max,
            priority: Priority.max,
            category: AndroidNotificationCategory.navigation,
            // Red is for getting off now, as on the trip screen.
            color: switch (alert.cue) {
              TripCue.getOff || TripCue.here => AppBrandColors.stop,
              _ => AppBrandColors.blue,
            },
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
  Future<void> say(TripAlert alert) async {
    final (what, where) = cueWords(alert);
    await sayAloud('$what. $where.');
  }

  @override
  Future<void> tell(String words) async {
    await sayAloud('$words.');
  }

  @override
  Future<void> clear() async {
    if (!_ready) return;
    try {
      await _notifications.plugin.cancel(id: _id);
    } catch (_) {}
  }
}

final tripAlertsProvider = Provider<TripAlerts>(
  (ref) => LocalTripAlerts(ref.watch(appNotificationsProvider)),
);
