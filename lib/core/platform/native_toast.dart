import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'native_channel.dart';

/// Shows an Android system Toast through [nativeChannel].
///
/// Unlike a SnackBar, which Flutter paints inside its own surface, the Toast
/// is raised by the OS (see MainActivity.kt). Elsewhere it does nothing.
Future<void> showNativeToast(String text) async {
  if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
  try {
    await nativeChannel.invokeMethod<void>('toast', {'text': text});
  } on MissingPluginException {
    // Widget tests run without the Android host.
  }
}
