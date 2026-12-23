import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'native_channel.dart';

/// Offers [text] to the other apps of the phone, for the rider to choose who
/// gets it. Where there is no share sheet to open, it is left copied.
Future<void> shareText(BuildContext context, String text) async {
  final messenger = ScaffoldMessenger.of(context);
  if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
    try {
      await nativeChannel.invokeMethod<void>('share', {'text': text});
      return;
    } on MissingPluginException {
      // Widget tests run without the Android host.
    } on PlatformException catch (e) {
      debugPrint('Share: $e');
    }
  }
  await Clipboard.setData(ClipboardData(text: text));
  messenger.showSnackBar(
    const SnackBar(content: Text('Copiado. Pégalo donde quieras.')),
  );
}
