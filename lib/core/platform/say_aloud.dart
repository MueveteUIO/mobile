import 'package:flutter/services.dart';

import 'native_channel.dart';

/// Whether this phone can be asked to speak (see Voice.kt and Voice.swift).
bool get canSayAloud => onAPhone;

/// Says [text] with the voice of the phone. On silent it only sounds through
/// headphones. False when the phone has no voice in Spanish.
Future<bool> sayAloud(String text) async {
  if (!canSayAloud) return false;
  try {
    return await nativeChannel.invokeMethod<bool>('say', {
          'text': _whole(text),
        }) ??
        false;
  } on MissingPluginException {
    // Widget tests run without a phone.
    return false;
  }
}

/// The sign of a stop has "Av."; whoever says it, "Avenida".
String _whole(String text) => text
    .replaceAllMapped(
      RegExp(r'\b(Av|Sta|Gral|Coop|Uni)\.'),
      (m) => switch (m[1]) {
        'Av' => 'Avenida',
        'Sta' => 'Santa',
        'Gral' => 'General',
        'Coop' => 'Cooperativa',
        _ => 'Universidad',
      },
    )
    .replaceAllMapped(RegExp(r'(\d) m\b'), (m) => '${m[1]} metros');
