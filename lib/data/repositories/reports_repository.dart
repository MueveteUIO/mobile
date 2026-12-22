import 'dart:async';

import 'package:latlong2/latlong.dart';

import '../../core/geo/geo_utils.dart';
import '../models/models.dart';

/// Anonymous real-time rider reports.
abstract class ReportsRepository {
  /// Live list of non-expired reports within [radiusM] meters of [center],
  /// newest first. Emits immediately and on every change / expiry.
  Stream<List<UserReport>> watchNearby(LatLng center, double radiusM);

  /// Publishes a new report.
  Future<void> submit(UserReport report);
}

/// What this rider reported, on this phone: a build without the API shows
/// only that, never somebody who does not exist.
class LocalReportsRepository implements ReportsRepository {
  LocalReportsRepository({
    this.ttl = const Duration(minutes: 30),
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now {
    _expiryTimer = Timer.periodic(const Duration(seconds: 30), (_) => _purge());
  }

  /// Time to live of a report.
  final Duration ttl;

  final DateTime Function() _clock;
  final Map<String, UserReport> _reports = {};
  final StreamController<void> _changes = StreamController<void>.broadcast();
  late final Timer _expiryTimer;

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
      if (GeoUtils.haversine(center, r.position) <= radiusM) r,
  ];

  @override
  Stream<List<UserReport>> watchNearby(LatLng center, double radiusM) {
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

  /// Stops timers and closes streams.
  void dispose() {
    _expiryTimer.cancel();
    _changes.close();
  }
}
