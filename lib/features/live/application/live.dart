import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/geo/geo.dart';
import '../../../data/api/muevete_api.dart';
import '../../../data/providers.dart';
import '../../planner/application/recurring_trips.dart';
import '../domain/line_status.dart';

export '../../../data/api/muevete_api.dart';

/// Everything around the center of Quito, for a source without line status.
const _city = NearbyQuery(QuitoGeo.center, radiusM: 40000);

/// Runs [load] now and every [every], keeping the last answer when one fails.
Stream<T> _poll<T>(Duration every, T first, Future<T> Function() load) async* {
  var last = first;
  Future<T> next() async {
    try {
      return last = await load();
    } catch (e) {
      debugPrint('Live data: keeping the last answer ($e)');
      return last;
    }
  }

  yield await next();
  yield* Stream<void>.periodic(every).asyncMap((_) => next());
}

final _remoteStatuses = StreamProvider.autoDispose
    .family<Map<String, LineStatus>, String>((ref, ids) {
      final api = ref.watch(mueveteApiProvider)!;
      return _poll(const Duration(minutes: 1), const {}, () async {
        return {
          for (final s in await api.lineStatus(ids.split(','))) s.lineId: s,
        };
      });
    });

/// Key for [lineStatusesProvider].
String statusKey(Iterable<TransitLine> lines) =>
    ({for (final l in lines) l.id}.toList()..sort()).take(30).join(',');

/// Whether some lines are running, by line id. The key comes from
/// [statusKey]. Lines without an answer are missing.
final lineStatusesProvider = Provider.autoDispose
    .family<Map<String, LineStatus>, String>((ref, ids) {
      if (ids.isEmpty) return const {};
      if (ref.watch(mueveteApiProvider) != null) {
        return ref.watch(_remoteStatuses(ids)).value ?? const {};
      }
      final network = ref.watch(transitNetworkProvider).value;
      final reports =
          ref.watch(nearbyReportsProvider(_city)).value ?? const <UserReport>[];
      final now = ref.watch(clockProvider)();
      return {
        for (final id in ids.split(','))
          if (network?.lineById[id] case final line?)
            id: statusFromReports(line, reports, now),
      };
    });

/// Notices with a source: strikes, closures, new fares.
final alertsProvider = StreamProvider.autoDispose<List<ServiceAlert>>((ref) {
  final api = ref.watch(mueveteApiProvider);
  if (api == null) return Stream.value(const []);
  return _poll(const Duration(minutes: 15), const [], api.alerts);
});

/// Everybody's times, kept on the phone so they also count without signal.
class CommunityTimesCache {
  static const _key = 'community.times';

  static Map<String, LineTime> read(String? json) {
    try {
      return {
        for (final e in jsonDecode(json ?? '[]') as List)
          if (e case [
            final String line,
            final String bucket,
            final num rides,
            final num ride,
            final num? wait,
          ])
            '$line/$bucket': (
              lineId: line,
              bucket: bucket,
              rides: rides.toInt(),
              rideFactor: ride.toDouble(),
              waitFactor: wait?.toDouble(),
            ),
      };
    } on FormatException {
      return {};
    }
  }

  static String write(Iterable<LineTime> times) => jsonEncode([
    for (final t in times)
      [t.lineId, t.bucket, t.rides, t.rideFactor, t.waitFactor],
  ]);
}

/// Community times by "line/bucket": the saved ones at once, the new ones
/// when they arrive.
final communityTimesProvider = Provider<Map<String, LineTime>>((ref) {
  final prefs = ref.watch(sharedPreferencesProvider);
  final times = CommunityTimesCache.read(
    prefs.getString(CommunityTimesCache._key),
  );
  final api = ref.watch(mueveteApiProvider);
  if (api != null) {
    unawaited(
      api.times().then<void>((fresh) {
        // In place: a trip in progress must not be planned again.
        times
          ..clear()
          ..addAll({for (final t in fresh) '${t.lineId}/${t.bucket}': t});
        prefs.setString(
          CommunityTimesCache._key,
          CommunityTimesCache.write(fresh),
        );
      }, onError: (Object e) => debugPrint('Community times: $e')),
    );
  }
  return times;
});
