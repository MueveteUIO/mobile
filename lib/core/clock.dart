import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Injectable clock (tests override it).
final clockProvider = Provider<DateTime Function()>((ref) => DateTime.now);
