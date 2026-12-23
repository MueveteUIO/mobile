import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';

import '../../../core/geo/geo.dart';
import '../../../data/providers.dart';
import '../../planner/application/recurring_trips.dart';
import '../application/map_state.dart';
import 'road_network.dart';

/// Optional live traffic provider key, passed at build time:
/// `flutter build apk --dart-define=TOMTOM_KEY=...` (TomTom Traffic Flow
/// raster tiles, free tier). Without it the map shows the estimate below.
const String kTomTomKey = String.fromEnvironment('TOMTOM_KEY');

/// Whether live traffic tiles are configured.
bool get liveTrafficAvailable => kTomTomKey.isNotEmpty;

/// TomTom Traffic Flow raster tiles (relative speed vs free flow).
String tomTomFlowTemplate({required bool dark}) =>
    'https://api.tomtom.com/traffic/map/4/tile/flow/'
    '${dark ? 'relative0-dark' : 'relative0'}/{z}/{x}/{y}.png'
    '?key=$kTomTomKey&tileSize=256&thickness=6';

/// Speed relative to free flow, the 4 buckets Google Maps and Waze use.
enum TrafficLevel {
  fluido('Fluido', Color(0xFF1E9E5A), Color(0xFF45C483)),
  moderado('Moderado', Color(0xFFE8A200), Color(0xFFFFC53D)),
  lento('Lento', Color(0xFFE0521B), Color(0xFFFF7B45)),
  detenido('Detenido', Color(0xFF9E1C1C), Color(0xFFE5484D));

  const TrafficLevel(this.label, this.light, this.dark);

  final String label;
  final Color light;
  final Color dark;

  Color color(Brightness b) => b == Brightness.dark ? dark : light;
}

/// Estimated traffic for Quito's main roads when no live feed is
/// configured.
///
/// Quito publishes no open real-time traffic feed (Secretaría de Movilidad,
/// 2026), so the estimate combines:
///
/// 1. a typical hourly demand curve for weekdays, Saturdays and Sundays
///    (rush hours 06:30-09:00 and 17:00-19:30);
/// 2. the road's class and whether it is a known bottleneck corridor
///    (Simón Bolívar, Mariscal Sucre, 10 de Agosto, Interoceánica...), set
///    in database/tools/build_roads.py;
/// 3. deterministic per-road variation, so neighbouring roads differ;
/// 4. live rider reports (tráfico, accidente, vía cerrada) from the
///    community, which override the estimate around them (Waze model).
///
/// The UI always labels it "estimado".
abstract final class TrafficEstimator {
  static const List<double> _weekday = [
    0.06,
    0.04,
    0.03,
    0.04,
    0.12,
    0.40,
    0.80,
    1.00,
    0.88,
    0.62,
    0.55,
    0.60,
    0.74,
    0.80,
    0.66,
    0.62,
    0.72,
    0.92,
    1.00,
    0.86,
    0.58,
    0.36,
    0.22,
    0.12,
  ];
  static const List<double> _saturday = [
    0.10,
    0.07,
    0.05,
    0.04,
    0.06,
    0.12,
    0.22,
    0.35,
    0.50,
    0.62,
    0.70,
    0.74,
    0.75,
    0.72,
    0.66,
    0.62,
    0.62,
    0.64,
    0.62,
    0.55,
    0.45,
    0.35,
    0.25,
    0.16,
  ];
  static const List<double> _sunday = [
    0.12,
    0.08,
    0.05,
    0.04,
    0.04,
    0.07,
    0.12,
    0.20,
    0.30,
    0.40,
    0.48,
    0.52,
    0.55,
    0.52,
    0.48,
    0.46,
    0.48,
    0.52,
    0.50,
    0.42,
    0.32,
    0.24,
    0.16,
    0.10,
  ];

  /// City-wide demand 0..1 at [t] (linear between hours).
  static double demand(DateTime t) {
    final curve = switch (dayKind(t)) {
      DayKind.saturday => _saturday,
      DayKind.sunday => _sunday,
      DayKind.weekday => _weekday,
    };
    final h = t.hour + t.minute / 60;
    final a = curve[h.floor() % 24];
    final b = curve[(h.floor() + 1) % 24];
    return a + (b - a) * (h - h.floor());
  }

  /// Rush hour label for the legend, or null.
  static String? peakLabel(DateTime t) {
    final d = demand(t);
    if (d >= 0.85) return 'Hora pico';
    if (d >= 0.65) return 'Tráfico alto';
    return null;
  }

  static double _hash(int a, int b) {
    var h = (a * 73856093) ^ (b * 19349663);
    h = (h ^ (h >> 13)) * 1274126177;
    h = h ^ (h >> 16);
    return (h & 0xFFFF) / 0xFFFF;
  }

  /// Congestion score of [s] at [t] (0 free .. ~1.5 jammed).
  static double score(RoadSegment s, DateTime t) {
    final bucket = (t.millisecondsSinceEpoch ~/ (15 * 60 * 1000));
    final stable = _hash(s.id, 7);
    final drift = _hash(s.id, bucket);
    final noise = 0.6 * stable + 0.4 * drift;
    return demand(t) * s.weight * (0.72 + 0.5 * noise);
  }

  static TrafficLevel levelForScore(double v) {
    if (v < 0.42) return TrafficLevel.fluido;
    if (v < 0.66) return TrafficLevel.moderado;
    if (v < 0.88) return TrafficLevel.lento;
    return TrafficLevel.detenido;
  }

  static TrafficLevel level(RoadSegment s, DateTime t) =>
      levelForScore(score(s, t));

  /// Level forced by a rider report within reach of a road, or null.
  static TrafficLevel? reportLevel(ReportType type, double meters) {
    switch (type) {
      case ReportType.accidente:
      case ReportType.viaCerrada:
        if (meters <= 250) return TrafficLevel.detenido;
        if (meters <= 600) return TrafficLevel.lento;
      case ReportType.trafico:
        if (meters <= 400) return TrafficLevel.lento;
      default:
        break;
    }
    return null;
  }

  /// Report types that affect the traffic layer.
  static bool affectsTraffic(ReportType t) =>
      t == ReportType.trafico ||
      t == ReportType.accidente ||
      t == ReportType.viaCerrada;
}

/// Traffic levels for every road at one moment.
class TrafficSnapshot {
  TrafficSnapshot({
    required this.time,
    required this.network,
    required this.levels,
    required this.reported,
  });

  final DateTime time;
  final RoadNetwork network;

  /// [TrafficLevel.index] per segment (same order as network.segments).
  final Uint8List levels;

  /// Segments whose level comes from a rider report.
  final Set<int> reported;

  TrafficLevel levelOf(int segment) => TrafficLevel.values[levels[segment]];

  /// Named roads around [center] with the worst traffic, worst first
  /// (for the "Tráfico ahora" summary).
  List<({String name, TrafficLevel level})> worstNear(
    LatLng center, {
    double radiusM = 3000,
    int max = 3,
  }) {
    final best = <String, TrafficLevel>{};
    for (final s in network.segments) {
      final name = s.name;
      if (name == null) continue;
      final l = levelOf(s.id);
      if (l.index < TrafficLevel.lento.index) continue;
      if (GeoUtils.haversine(center, s.mid) > radiusM) continue;
      final prev = best[name];
      if (prev == null || l.index > prev.index) best[name] = l;
    }
    final out = [for (final e in best.entries) (name: e.key, level: e.value)]
      ..sort((a, b) => b.level.index.compareTo(a.level.index));
    return out.take(max).toList();
  }

  static TrafficSnapshot compute(
    RoadNetwork network,
    DateTime time,
    List<UserReport> reports,
  ) {
    final levels = Uint8List(network.segments.length);
    final reported = <int>{};
    final active = [
      for (final r in reports)
        if (TrafficEstimator.affectsTraffic(r.type)) r,
    ];
    for (final s in network.segments) {
      var l = TrafficEstimator.level(s, time);
      for (final r in active) {
        // Cheap reject: > ~1 km from the road's midpoint and ends.
        final dMid = GeoUtils.haversine(r.position, s.mid);
        if (dMid > 1500) continue;
        var d = dMid;
        for (var i = 1; i < s.points.length; i++) {
          d = math.min(
            d,
            GeoUtils.projectOnSegment(
              r.position,
              s.points[i - 1],
              s.points[i],
            ).distance,
          );
        }
        final forced = TrafficEstimator.reportLevel(r.type, d);
        if (forced != null && forced.index > l.index) {
          l = forced;
          reported.add(s.id);
        }
      }
      levels[s.id] = l.index;
    }
    return TrafficSnapshot(
      time: time,
      network: network,
      levels: levels,
      reported: reported,
    );
  }
}

DateTime _round5(DateTime t) =>
    DateTime(t.year, t.month, t.day, t.hour, t.minute - t.minute % 5);

/// Current time rounded down to 5 minutes, re-checked every minute while
/// something on screen shows traffic.
class TrafficClock extends Notifier<DateTime> {
  @override
  DateTime build() {
    final now = ref.watch(clockProvider);
    final timer = Timer.periodic(const Duration(minutes: 1), (_) {
      final r = _round5(now());
      if (r != state) state = r;
    });
    ref.onDispose(timer.cancel);
    return _round5(now());
  }
}

final trafficTimeProvider =
    NotifierProvider.autoDispose<TrafficClock, DateTime>(TrafficClock.new);

/// Traffic for the current 5-minute window, including live reports around
/// the map focus. Null while the road network loads.
final trafficSnapshotProvider = Provider.autoDispose<TrafficSnapshot?>((ref) {
  final network = ref.watch(roadNetworkProvider).value;
  final time = ref.watch(trafficTimeProvider);
  if (network == null) return null;
  final reports = ref.watch(focusReportsProvider).value ?? const <UserReport>[];
  return TrafficSnapshot.compute(network, time, reports);
});
