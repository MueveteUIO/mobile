import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The system's notifications, set up once for every feature that uses them:
/// the plugin keeps a single tap callback, and the last one to set it wins.
class AppNotifications {
  final plugin = FlutterLocalNotificationsPlugin();
  final _taps = StreamController<String>.broadcast();
  Future<bool>? _ready;

  static bool get supported =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  AndroidFlutterLocalNotificationsPlugin? get android =>
      plugin.resolvePlatformSpecificImplementation();

  IOSFlutterLocalNotificationsPlugin? get ios =>
      plugin.resolvePlatformSpecificImplementation();

  /// Payloads of the notifications tapped while the app was alive.
  Stream<String> get taps => _taps.stream;

  /// Sets the plugin up; it asks nobody for anything. False: there will be
  /// no notifications, and the app goes on without them.
  Future<bool> ready() => _ready ??= _start();

  Future<bool> _start() async {
    if (!supported) return false;
    try {
      return await plugin.initialize(
            settings: const InitializationSettings(
              android: AndroidInitializationSettings('ic_stat_trip'),
              iOS: DarwinInitializationSettings(
                requestAlertPermission: false,
                requestSoundPermission: false,
                requestBadgePermission: false,
              ),
            ),
            onDidReceiveNotificationResponse: (r) {
              if (r.payload case final link?) _taps.add(link);
            },
          ) ??
          false;
    } catch (e) {
      debugPrint('Notifications unavailable: $e');
      return false;
    }
  }

  /// Asks the system for permission. True: the rider will see them.
  Future<bool> askPermission() async {
    if (!await ready()) return false;
    try {
      return await (android?.requestNotificationsPermission() ??
              ios?.requestPermissions(alert: true, sound: true)) ??
          false;
    } catch (e) {
      debugPrint('Notification permission not asked: $e');
      return false;
    }
  }

  /// Payload of the notification that started the app, if one did.
  Future<String?> launchPayload() async {
    if (!await ready()) return null;
    try {
      final launch = await plugin.getNotificationAppLaunchDetails();
      return launch?.didNotificationLaunchApp ?? false
          ? launch!.notificationResponse?.payload
          : null;
    } catch (_) {
      return null;
    }
  }
}

final appNotificationsProvider = Provider<AppNotifications>(
  (ref) => AppNotifications(),
);
