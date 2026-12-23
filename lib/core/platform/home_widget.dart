import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'native_channel.dart';

/// Whether this phone can show the next departure on its home screen (see
/// DepartureWidget.kt).
bool get hasHomeWidget =>
    !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

Future<T?> _ask<T>(String method, [Object? arguments]) async {
  if (!hasHomeWidget) return null;
  try {
    return await nativeChannel.invokeMethod<T>(method, arguments);
  } on MissingPluginException {
    // Widget tests run without the Android host.
    return null;
  }
}

/// Hands over what the widget shows, in place of what it had.
Future<void> showOnHome(List<Map<String, Object?>> departures) =>
    _ask<void>('departures', {'json': jsonEncode(departures)});

/// True while the widget can be offered: the home screen takes it and it is
/// not there yet.
final canPinWidgetProvider = FutureProvider<bool>(
  (ref) async => await _ask<bool>('canPinWidget') ?? false,
);

/// Where the widget the rider just tapped leads, once.
Future<String?> widgetLink() => _ask<String>('widgetLink');

/// Asks the home screen to add the widget; the rider confirms there.
Future<void> pinWidget() => _ask<void>('pinWidget');
