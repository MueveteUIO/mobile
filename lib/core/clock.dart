import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Injectable clock (tests override it).
final clockProvider = Provider<DateTime Function()>((ref) => DateTime.now);

/// [t] as the phone's clock shows it. What is counted from "now" and shown next
/// to that clock starts here, or the sums are a minute off.
DateTime wholeMinute(DateTime t) => t.subtract(
  Duration(
    seconds: t.second,
    milliseconds: t.millisecond,
    microseconds: t.microsecond,
  ),
);
