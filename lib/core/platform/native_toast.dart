import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

const _channel = MethodChannel('ec.edu.epn.movilidad_uio/native');

/// Shows an Android system Toast through [_channel].
///
/// Unlike a SnackBar, which Flutter paints inside its own surface, the Toast
/// is raised by the OS (see MainActivity.kt). Elsewhere it does nothing.
Future<void> showNativeToast(String text) async {
  if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
  try {
    await _channel.invokeMethod<void>('toast', {'text': text});
  } on MissingPluginException {
    // Widget tests run without the Android host.
  }
}
