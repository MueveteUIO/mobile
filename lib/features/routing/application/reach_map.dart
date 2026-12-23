import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';

import '../domain/routing.dart';
import 'learning.dart';

/// How far one gets leaving a place at a time, for an hour.
@immutable
class ReachMap {
  /// Creates a map.
  const ReachMap({
    required this.field,
    required this.bands,
    this.streets,
    this.pace = const WalkPace(),
  });

  /// What each of [bands] takes.
  static const List<Duration> steps = [
    Duration(minutes: 15),
    Duration(minutes: 30),
    Duration(minutes: 45),
    Duration(minutes: 60),
  ];

  /// Time to anywhere.
  final ReachField field;

  /// The area reached in each of [steps].
  final List<List<Area>> bands;

  /// The streets walked, when they are known.
  final StreetGraph? streets;

  /// Walking speed.
  final WalkPace pace;

  /// How long to [p]; null when it takes more than an hour.
  Duration? to(LatLng p) => field.at(p, streets: streets, pace: pace);

  /// Everything reached, to frame it.
  List<LatLng> get outline => [for (final a in bands.last) ...a.edge];
}

/// Where one leaves from, and when.
typedef ReachKey = ({LatLng from, DateTime at});

typedef _Walks = ({
  List<ReachStart> starts,
  StreetGraph? streets,
  WalkPace pace,
  double detour,
});

({ReachField field, List<List<Area>> bands}) _spread(_Walks w) {
  final field = spread(
    w.starts,
    streets: w.streets,
    limit: ReachMap.steps.last.inSeconds.toDouble(),
    pace: w.pace,
    detour: w.detour,
  );
  return (
    field: field,
    bands: [for (final s in ReachMap.steps) field.within(s)],
  );
}

/// How far one gets by bus and on foot.
final reachMapProvider = FutureProvider.autoDispose.family<ReachMap, ReachKey>((
  ref,
  key,
) async {
  final times = ref.watch(learningProvider).times;
  final graph = await ref.watch(networkGraphProvider.future);
  final walks = graph.walks;
  final streets = walks is StreetWalks ? walks.streets : null;
  final pace = graph.config.walkPace;
  final work = (
    starts: reachStarts(
      graph,
      from: key.from,
      departAt: key.at,
      limit: ReachMap.steps.last,
      times: times,
    ),
    streets: streets,
    pace: pace,
    detour: graph.config.walkDetourFactor,
  );
  // Every corner of the city is walked: not where the screen is drawn.
  final (:field, :bands) = streets == null
      ? _spread(work)
      : await compute(_spread, work, debugLabel: 'reach');
  return ReachMap(field: field, bands: bands, streets: streets, pace: pace);
});
