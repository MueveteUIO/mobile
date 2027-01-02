import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

import '../models/models.dart';

/// Whether a line is running, as far as anybody can tell.
enum ServiceState {
  running('pasando'),
  unknown('sin_noticias'),
  suspected('posible_corte'),
  closed('fuera_de_horario');

  const ServiceState(this.key);

  final String key;

  static ServiceState fromJson(Object? v) =>
      values.firstWhere((s) => s.key == v, orElse: () => unknown);
}

/// Answer to "¿está pasando mi bus?".
@immutable
class LineStatus {
  const LineStatus(
    this.lineId,
    this.state, {
    this.probability,
    this.lastSeen,
    this.witnesses = 0,
  });

  factory LineStatus.fromJson(Map<String, Object?> j) => LineStatus(
    j['line_id']! as String,
    ServiceState.fromJson(j['status']),
    probability: (j['probability'] as num?)?.toDouble(),
    lastSeen: DateTime.tryParse('${j['last_seen']}')?.toLocal(),
    witnesses: (j['witnesses'] as num?)?.toInt() ?? 0,
  );

  final String lineId;
  final ServiceState state;

  /// Chance that the line is stopped; null when nobody waited in vain.
  final double? probability;
  final DateTime? lastSeen;

  /// People who waited and did not see it.
  final int witnesses;
}

/// What a line really takes at a time of the week, from everybody's rides.
typedef LineTime = ({
  String lineId,
  String bucket,
  int rides,
  double rideFactor,
  double? waitFactor,
});

/// A notice about the service with its source.
typedef ServiceAlert = ({
  String id,
  String title,
  String body,
  DateTime? startsAt,
  List<String> lineIds,
  List<String> modes,
  Uri? source,
});

class ApiException implements Exception {
  const ApiException(this.status, this.detail);

  final int status;
  final String detail;

  @override
  String toString() => 'ApiException($status): $detail';
}

/// Client of the MuéveteUIO API (repository `api`, contract `openapi.json`).
class MueveteApi {
  MueveteApi(this.base, {required this.installId, http.Client? client})
    : _http = client ?? http.Client();

  /// `--dart-define=MUEVETE_API_URL=https://…`. Empty: the app works alone.
  static const configuredUrl = String.fromEnvironment('MUEVETE_API_URL');

  final Uri base;

  /// Random id of this installation: it only tells apart two people reporting
  /// the same thing. The server keeps a hash that changes every day.
  final String installId;
  final http.Client _http;

  static const _timeout = Duration(seconds: 8);

  Uri _uri(String path, [Map<String, Object>? query]) =>
      base.replace(path: '${base.path}$path', queryParameters: query);

  Object? _body(http.Response r) {
    final text = utf8.decode(r.bodyBytes);
    if (r.statusCode >= 200 && r.statusCode < 300) {
      return text.isEmpty ? null : jsonDecode(text);
    }
    var detail = '';
    try {
      detail = '${(jsonDecode(text) as Map)['detail']}';
    } catch (_) {}
    throw ApiException(r.statusCode, detail);
  }

  Future<List<Map<String, Object?>>> _list(
    String path, [
    Map<String, Object>? query,
  ]) async {
    final r = await _http.get(_uri(path, query)).timeout(_timeout);
    return (_body(r)! as List).cast<Map<String, Object?>>();
  }

  Future<Object?> _post(String path, Map<String, Object?> json) async {
    final r = await _http
        .post(
          _uri(path),
          headers: {
            'Content-Type': 'application/json',
            'X-Install-Id': installId,
          },
          body: jsonEncode(json),
        )
        .timeout(_timeout);
    return _body(r);
  }

  /// At most 30 lines.
  Future<List<LineStatus>> lineStatus(Iterable<String> ids) async => [
    for (final j in await _list('/v1/lines/status', {
      'id': ids.take(30).toList(),
    }))
      LineStatus.fromJson(j),
  ];

  /// Reports near [center], which leaves the phone rounded to about 1 km.
  Future<List<UserReport>> reports(LatLng center, double radiusM) async => [
    for (final j in await _list('/v1/reports', {
      'lat': center.latitude.toStringAsFixed(2),
      'lng': center.longitude.toStringAsFixed(2),
      'radius_m': '${(radiusM + 800).round().clamp(100, 20000)}',
    }))
      UserReport(
        id: j['id']! as String,
        type: ReportType.fromJson(j['kind']),
        lineId: j['line_id'] as String?,
        stopId: j['stop_id'] as String?,
        position: LatLng(
          (j['lat']! as num).toDouble(),
          (j['lng']! as num).toDouble(),
        ),
        createdAt: DateTime.parse(j['reported_at']! as String).toLocal(),
      ),
  ];

  Future<void> submit(UserReport r) => _post('/v1/reports', {
    'kind': r.type.key,
    'lat': r.position.latitude,
    'lng': r.position.longitude,
    'line_id': r.lineId,
    'stop_id': r.stopId,
    if (r.waitedMin != null) 'waited_min': r.waitedMin!.clamp(1, 240),
  });

  /// What the map has wrong. Never where the rider is.
  Future<void> correct({
    required String kind,
    String? stopId,
    String? lineId,
    String? sign,
  }) => _post('/v1/corrections', {
    'kind': kind,
    'stop_id': ?stopId,
    'line_id': ?lineId,
    'sign': ?sign,
  });

  Future<List<LineTime>> times() async => [
    for (final j in await _list('/v1/times'))
      (
        lineId: j['line_id']! as String,
        bucket: j['bucket']! as String,
        rides: (j['rides']! as num).toInt(),
        rideFactor: (j['ride_factor']! as num).toDouble(),
        waitFactor: (j['wait_factor'] as num?)?.toDouble(),
      ),
  ];

  /// A finished ride: how long, on which line and at what time of the week.
  /// Never where nor when exactly.
  Future<void> ride({
    required String lineId,
    required String bucket,
    required Duration planned,
    required Duration observed,
    Duration? plannedWait,
    Duration? waited,
  }) => _post('/v1/rides', {
    'line_id': lineId,
    'bucket': bucket,
    'planned_s': planned.inSeconds,
    'observed_s': observed.inSeconds,
    if (waited != null && plannedWait != null) ...{
      'planned_wait_s': plannedWait.inSeconds,
      'waited_s': waited.inSeconds,
    },
  });

  Future<List<ServiceAlert>> alerts() async => [
    for (final j in await _list('/v1/alerts'))
      (
        id: j['id']! as String,
        title: j['title']! as String,
        body: j['body']! as String,
        startsAt: DateTime.tryParse('${j['starts_at']}')?.toLocal(),
        lineIds: (j['line_ids']! as List).cast<String>(),
        modes: (j['modes']! as List).cast<String>(),
        source: Uri.tryParse(j['source_url']! as String),
      ),
  ];

  /// The network when it differs from the one tagged [etag]; null when the
  /// phone already has it.
  Future<({String json, String? etag})?> network(String? etag) async {
    final r = await _http
        .get(_uri('/v1/network'), headers: {'If-None-Match': ?etag})
        .timeout(const Duration(seconds: 30));
    if (r.statusCode == 304) return null;
    if (r.statusCode != 200) throw ApiException(r.statusCode, 'network');
    return (json: utf8.decode(r.bodyBytes), etag: r.headers['etag']);
  }

  void close() => _http.close();

  /// Random UUID v4.
  static String newInstallId([math.Random? random]) {
    final rnd = random ?? math.Random.secure();
    final b = [for (var i = 0; i < 16; i++) rnd.nextInt(256)];
    b[6] = (b[6] & 0x0f) | 0x40;
    b[8] = (b[8] & 0x3f) | 0x80;
    final h = [for (final x in b) x.toRadixString(16).padLeft(2, '0')].join();
    return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-'
        '${h.substring(16, 20)}-${h.substring(20)}';
  }
}
