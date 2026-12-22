import 'dart:async';
import 'dart:math' as math;

import 'package:latlong2/latlong.dart';

import '../../core/geo/geo_utils.dart';
import '../models/models.dart';

/// Reports whose net votes fall to this value or below are considered
/// refuted by the community and are no longer emitted.
const int kHideReportAtVotes = -3;

/// Anonymous real-time rider reports.
abstract class ReportsRepository {
  /// Whether this source takes reports of [type].
  bool accepts(ReportType type);

  /// Whether riders can confirm or deny somebody else's report.
  bool get canVote;

  /// Live list of non-expired reports within [radiusM] meters of [center],
  /// newest first. Emits immediately and on every change / expiry.
  Stream<List<UserReport>> watchNearby(LatLng center, double radiusM);

  /// Publishes a new report.
  Future<void> submit(UserReport report);

  /// Adds [delta] (+1 confirm, −1 deny) to the votes of report [id].
  Future<void> vote(String id, int delta);
}

/// Process-local [ReportsRepository]. Reports expire after [ttl]
/// (30 min by default). Optionally simulates community activity for demos.
class InMemoryReportsRepository implements ReportsRepository {
  /// Creates the repository.
  ///
  /// * [clock] – injectable time source (tests).
  /// * [simulate] – when true, a timer adds a plausible report every
  ///   [simulationInterval] around the last watched center (or Quito centro).
  /// * [network] – lines/stops used to make simulated reports realistic.
  InMemoryReportsRepository({
    this.ttl = const Duration(minutes: 30),
    DateTime Function()? clock,
    bool simulate = false,
    this.simulationInterval = const Duration(seconds: 45),
    this.network,
    int? seed,
  }) : _clock = clock ?? DateTime.now,
       _random = math.Random(seed) {
    _expiryTimer = Timer.periodic(const Duration(seconds: 30), (_) => _purge());
    if (simulate) {
      _simTimer = Timer.periodic(simulationInterval, (_) => _simulateOne());
    }
  }

  /// Time to live of a report.
  final Duration ttl;

  /// Period between simulated reports.
  final Duration simulationInterval;

  final DateTime Function() _clock;
  final math.Random _random;

  /// Network used by the simulator (lines and stops); may be set later.
  TransitNetwork? network;
  final Map<String, UserReport> _reports = {};
  final StreamController<void> _changes = StreamController<void>.broadcast();
  Timer? _expiryTimer;
  Timer? _simTimer;
  LatLng _lastCenter = const LatLng(-0.2201, -78.5123);
  int _counter = 0;

  /// All non-expired reports (snapshot).
  List<UserReport> get all {
    final now = _clock();
    return [
      for (final r in _reports.values)
        if (now.difference(r.createdAt) < ttl) r,
    ]..sort((a, b) => b.createdAt.compareTo(a.createdAt));
  }

  void _purge() {
    final now = _clock();
    final before = _reports.length;
    _reports.removeWhere((_, r) => now.difference(r.createdAt) >= ttl);
    if (_reports.length != before) _notify();
  }

  void _notify() {
    if (!_changes.isClosed) _changes.add(null);
  }

  List<UserReport> _nearby(LatLng center, double radiusM) => [
    for (final r in all)
      if (r.votes > kHideReportAtVotes &&
          GeoUtils.haversine(center, r.position) <= radiusM)
        r,
  ];

  @override
  bool accepts(ReportType type) => true;

  @override
  bool get canVote => true;

  @override
  Stream<List<UserReport>> watchNearby(LatLng center, double radiusM) {
    _lastCenter = center;
    late StreamController<List<UserReport>> controller;
    StreamSubscription<void>? sub;
    controller = StreamController<List<UserReport>>(
      onListen: () {
        _purge();
        controller.add(_nearby(center, radiusM));
        sub = _changes.stream.listen(
          (_) => controller.add(_nearby(center, radiusM)),
        );
      },
      onCancel: () => sub?.cancel(),
    );
    return controller.stream;
  }

  @override
  Future<void> submit(UserReport report) async {
    _reports[report.id] = report;
    _notify();
  }

  @override
  Future<void> vote(String id, int delta) async {
    final r = _reports[id];
    if (r == null) return;
    _reports[id] = r.copyWith(votes: r.votes + delta);
    _notify();
  }

  /// Generates a new unique report id.
  String newId() => 'r${_clock().microsecondsSinceEpoch}_${_counter++}';

  /// Adds [count] plausible demo reports around [center] (default: last
  /// watched center), with ages spread over the last 25 minutes.
  void seedDemo({LatLng? center, int count = 6}) {
    for (var i = 0; i < count; i++) {
      _reports[newId()] = _fakeReport(
        center ?? _lastCenter,
        age: Duration(minutes: _random.nextInt(25)),
      );
    }
    _notify();
  }

  void _simulateOne() {
    final r = _fakeReport(_lastCenter, age: Duration.zero);
    _reports[r.id] = r;
    _notify();
  }

  UserReport _fakeReport(LatLng center, {required Duration age}) {
    const weighted = [
      ReportType.pasoBus,
      ReportType.pasoBus,
      ReportType.lleno,
      ReportType.lleno,
      ReportType.demora,
      ReportType.demora,
      ReportType.desvio,
      ReportType.inseguridad,
    ];
    final type = weighted[_random.nextInt(weighted.length)];
    final net = network;
    String? lineId;
    String? stopId;
    LatLng position;
    // Prefer a real stop near the center so the report makes sense.
    final nearStops = net == null
        ? const <Stop>[]
        : [
            for (final s in net.stops)
              if (GeoUtils.haversine(center, s.position) < 2500) s,
          ];
    if (nearStops.isNotEmpty) {
      final stop = nearStops[_random.nextInt(nearStops.length)];
      stopId = stop.id;
      final lines = net!.linesAt(stop.id);
      if (lines.isNotEmpty) lineId = lines[_random.nextInt(lines.length)].id;
      position = _jitter(stop.position, 40);
    } else {
      position = _jitter(center, 1500);
    }
    return UserReport(
      id: newId(),
      type: type,
      lineId: lineId,
      stopId: stopId,
      position: position,
      createdAt: _clock().subtract(age),
      votes: _random.nextInt(6),
    );
  }

  LatLng _jitter(LatLng p, double meters) {
    final r = meters * math.sqrt(_random.nextDouble());
    final a = _random.nextDouble() * 2 * math.pi;
    return LatLng(
      p.latitude + (r * math.cos(a)) / 111320.0,
      p.longitude + (r * math.sin(a)) / 111320.0,
    );
  }

  /// Stops timers and closes streams.
  void dispose() {
    _expiryTimer?.cancel();
    _simTimer?.cancel();
    _changes.close();
  }
}
