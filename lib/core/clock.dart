import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Injectable clock (tests override it).
final clockProvider = Provider<DateTime Function()>((ref) => DateTime.now);

/// The time, to five minutes, for what stays on a screen. The app lives on
/// behind others for hours, and what it said at seven is wrong at three: who
/// watches this says it again.
class ScreenTime extends Notifier<DateTime> {
  @override
  DateTime build() {
    final now = ref.watch(clockProvider);
    final timer = Timer.periodic(const Duration(minutes: 1), (_) {
      final t = toFiveMinutes(now());
      if (t != state) state = t;
    });
    ref.onDispose(timer.cancel);
    return toFiveMinutes(now());
  }
}

final screenTimeProvider = NotifierProvider.autoDispose<ScreenTime, DateTime>(
  ScreenTime.new,
);

/// [at] rounded down to five minutes.
DateTime toFiveMinutes(DateTime at) =>
    DateTime(at.year, at.month, at.day, at.hour, at.minute - at.minute % 5);

/// [t] as the phone's clock shows it. What is counted from "now" and shown next
/// to that clock starts here, or the sums are a minute off.
DateTime wholeMinute(DateTime t) => t.subtract(
  Duration(
    seconds: t.second,
    milliseconds: t.millisecond,
    microseconds: t.microsecond,
  ),
);
