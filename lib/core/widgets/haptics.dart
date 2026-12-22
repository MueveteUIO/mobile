import 'package:flutter/services.dart';

/// One vocabulary for tactile feedback, so every screen vibrates the same
/// way for the same kind of event (Material haptics guidance):
///
/// * [selection]: a value changed (chip, map type, toggle, tab).
/// * [tap]: a primary control was pressed (locate, recenter, compass).
/// * [press]: a long-press registered (drop a pin on the map).
/// * [success]: something was sent/saved (report published).
/// * [warning]: attention needed now (get off at the next stop).
///
/// Every call is a no-op when [enabled] is false (Perfil > Vibración).
class Haptics {
  const Haptics({this.enabled = true});

  final bool enabled;

  void selection() {
    if (enabled) HapticFeedback.selectionClick();
  }

  void tap() {
    if (enabled) HapticFeedback.lightImpact();
  }

  void press() {
    if (enabled) HapticFeedback.mediumImpact();
  }

  Future<void> success() async {
    if (!enabled) return;
    await HapticFeedback.mediumImpact();
    await Future<void>.delayed(const Duration(milliseconds: 90));
    await HapticFeedback.lightImpact();
  }

  void warning() {
    if (enabled) HapticFeedback.heavyImpact();
  }
}
