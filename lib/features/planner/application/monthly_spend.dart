import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/providers.dart';
import '../../profile/application/settings_controller.dart';
import '../../routing/application/learning.dart';
import '../../routing/domain/routing_providers.dart';
import 'recurring_trips.dart';

/// What the saved trips cost in an average month.
@immutable
class MonthlySpend {
  const MonthlySpend({required this.now, this.next});

  /// USD a month with today's fares.
  final double now;

  /// The same trips once the fares already published come into force; null
  /// when nothing changes for them.
  final ({DateTime from, double amount})? next;
}

/// Weeks of an average month.
const double _weeks = 52 / 12;

/// The day the next published fares start, or null.
DateTime? nextFareChange(TransitNetwork network, DateTime now) {
  DateTime? first;
  for (final from in [
    for (final f in network.fares) f.validFrom,
    for (final l in network.lines) l.sections?.validFrom,
  ]) {
    if (from == null || !from.isAfter(now)) continue;
    if (first == null || from.isBefore(first)) first = from;
  }
  return first;
}

/// Null while there are no trips, or when one of them has no route: a total
/// that leaves a trip out would be wrong.
final monthlySpendProvider = FutureProvider.autoDispose<MonthlySpend?>((
  ref,
) async {
  final trips = ref.watch(recurringTripsProvider);
  if (trips.isEmpty) return null;
  final reduced = ref.watch(settingsProvider.select((s) => s.reducedFare));
  final today = ref.watch(clockProvider)();

  Future<double?> month(
    Future<DepartureSuggestion?> Function(RecurringTrip) suggest,
  ) async {
    var total = 0.0;
    for (final trip in trips) {
      final s = await suggest(trip);
      if (s == null) return null;
      total += s.itinerary.cost * trip.days.length * _weeks;
    }
    return total;
  }

  // Watched before anything waits: all of them stay alive until the end.
  final current = {
    for (final t in trips) t: ref.watch(departureSuggestionProvider(t).future),
  };
  final network = await ref.watch(transitNetworkProvider.future);
  final planner = await ref.watch(routePlannerProvider.future);
  final now = await month((t) => current[t]!);
  if (now == null) return null;
  final from = nextFareChange(network, today);
  final later = from == null
      ? null
      : await month((t) async {
          final arrive = t.nextArrival(from);
          return arrive == null
              ? null
              : suggestDeparture(
                  planner,
                  t,
                  arrive,
                  choice: ref.read(learningProvider).choice,
                  reducedFare: reduced,
                );
        });
  return MonthlySpend(
    now: now,
    next: later == null || (later - now).abs() < 0.05
        ? null
        : (from: from!, amount: later),
  );
});
