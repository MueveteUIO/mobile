import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:latlong2/latlong.dart';

import '../../core/geo/geo_utils.dart';
import '../api/muevete_api.dart';
import '../models/models.dart';
import 'reports_repository.dart';

/// Reports through the MuéveteUIO API. A report written without signal is
/// kept and sent when it comes back, while it is still news.
class ApiReportsRepository implements ReportsRepository {
  ApiReportsRepository(
    this._api, {
    this.poll = const Duration(seconds: 30),
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  final MueveteApi _api;
  final Duration poll;
  final DateTime Function() _clock;

  static const _ttl = Duration(minutes: 30);

  /// Written here and not confirmed by the server yet.
  final List<UserReport> _outbox = [];
  final _refresh = StreamController<void>.broadcast();

  @override
  bool accepts(ReportType type) => true;

  /// Here the way to confirm is to report it too: one more witness.
  @override
  bool get canVote => false;

  bool _fresh(UserReport r) => _clock().difference(r.createdAt) < _ttl;

  @override
  Stream<List<UserReport>> watchNearby(LatLng center, double radiusM) {
    late StreamController<List<UserReport>> out;
    StreamSubscription<void>? wake;
    Timer? timer;
    var last = const <UserReport>[];
    var busy = false;

    Future<void> tick() async {
      if (busy || out.isClosed) return;
      busy = true;
      try {
        await _flush();
        last = await _api.reports(center, radiusM);
      } catch (e) {
        debugPrint('Reports: keeping the last answer ($e)');
      } finally {
        busy = false;
      }
      if (out.isClosed) return;
      // The server only sends what is still in force; each kind lasts what
      // it lasts in the street.
      out.add([
        for (final r in [..._outbox.where(_fresh), ...last])
          if (GeoUtils.haversine(center, r.position) <= radiusM) r,
      ]);
    }

    out = StreamController(
      onListen: () {
        wake = _refresh.stream.listen((_) => tick());
        timer = Timer.periodic(poll, (_) => tick());
        tick();
      },
      onCancel: () {
        timer?.cancel();
        wake?.cancel();
        out.close();
      },
    );
    return out.stream;
  }

  Future<void> _flush() async {
    for (final r in [..._outbox]) {
      if (_fresh(r)) {
        try {
          await _api.submit(r);
        } on ApiException catch (e) {
          // The server understood and said no: asking again changes nothing.
          if (e.status >= 500) rethrow;
          debugPrint('Report rejected: $e');
        }
      }
      _outbox.remove(r);
    }
  }

  @override
  Future<void> submit(UserReport report) async {
    _outbox.add(report);
    try {
      await _flush();
    } catch (_) {
      // Stays in the outbox.
    }
    _refresh.add(null);
  }

  @override
  Future<void> vote(String id, int delta) async {}

  void dispose() => _refresh.close();
}
