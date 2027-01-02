import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'native_channel.dart';

/// Offers [text] to the other apps of the phone, for the rider to choose who
/// gets it. Where there is no share sheet to open, it is left copied.
///
/// [picture] goes with the text, not instead of it: a chat with little data
/// shows the words first, and a screen reader only reads those.
Future<void> shareText(
  BuildContext context,
  String text, {
  Future<Uint8List> Function()? picture,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  if (onAPhone) {
    try {
      final opened = await nativeChannel.invokeMethod<bool>('share', {
        'text': text,
        'picture': await _drawn(picture),
      });
      // Android says nothing: its sheet always opens.
      if (opened ?? true) return;
    } on MissingPluginException {
      // Widget tests run without a phone.
    } on PlatformException catch (e) {
      debugPrint('Share: $e');
    }
  }
  await Clipboard.setData(ClipboardData(text: text));
  messenger.showSnackBar(
    const SnackBar(content: Text('Copiado. Pégalo donde quieras.')),
  );
}

/// Without its picture a route is still worth sending.
Future<Uint8List?> _drawn(Future<Uint8List> Function()? picture) async {
  try {
    return await picture?.call();
  } on Object catch (e, stack) {
    FlutterError.reportError(FlutterErrorDetails(exception: e, stack: stack));
    return null;
  }
}

/// Deletes the last picture that was shared.
Future<void> forgetShared() async {
  try {
    await nativeChannel.invokeMethod<void>('forgetShared');
  } on MissingPluginException {
    // Only Android keeps one.
  } on PlatformException catch (e) {
    debugPrint('Share: $e');
  }
}
