import 'package:latlong2/latlong.dart';

import 'json_utils.dart';

/// Kind of crowd-sourced report.
enum ReportType {
  /// Bus is full.
  lleno('lleno', 'Bus lleno'),

  /// Delay.
  demora('demora', 'Demora'),

  /// Route detour.
  desvio('desvio', 'Desvío'),

  /// Safety concern.
  inseguridad('inseguridad', 'Inseguridad'),

  /// "The bus just passed here".
  pasoBus('paso_bus', 'Pasó el bus'),

  /// "I have been waiting and it does not come".
  noPasa('no_pasa', 'No pasa'),

  /// Heavy traffic on the street (Waze-style road report).
  trafico('trafico', 'Tráfico pesado'),

  /// Crash on the road.
  accidente('accidente', 'Accidente'),

  /// Road closed (works, protest, event).
  viaCerrada('via_cerrada', 'Vía cerrada'),

  /// Other.
  otro('otro', 'Otro');

  const ReportType(this.key, this.label);

  /// Value used in JSON.
  final String key;

  /// Spanish display label.
  final String label;

  /// Parses a JSON value; unknown values map to [ReportType.otro].
  static ReportType fromJson(Object? v) {
    final s = v?.toString().toLowerCase();
    for (final t in values) {
      if (t.key == s || t.name.toLowerCase() == s) return t;
    }
    return ReportType.otro;
  }
}

/// An anonymous real-time report from a rider.
class UserReport {
  /// Creates a report.
  const UserReport({
    required this.id,
    required this.type,
    required this.position,
    required this.createdAt,
    this.lineId,
    this.stopId,
    this.waitedMin,
    this.votes = 0,
    this.comment,
  });

  /// Parses a report; returns `null` if id, position or date is missing.
  static UserReport? tryFromJson(Map<String, Object?> json) {
    final id = jsonString(json['id']);
    final position = jsonLatLng(json['position']) ?? jsonLatLng(json);
    final createdAt = jsonDate(json['createdAt']);
    if (id == null || position == null || createdAt == null) return null;
    return UserReport(
      id: id,
      type: ReportType.fromJson(json['type']),
      lineId: jsonString(json['lineId']),
      stopId: jsonString(json['stopId']),
      waitedMin: jsonDouble(json['waitedMin'])?.round(),
      position: position,
      createdAt: createdAt,
      votes: jsonDouble(json['votes'])?.round() ?? 0,
      comment: jsonString(json['comment']),
    );
  }

  /// Parses a report or throws [FormatException].
  factory UserReport.fromJson(Map<String, Object?> json) =>
      tryFromJson(json) ?? (throw FormatException('Reporte inválido: $json'));

  /// Unique id.
  final String id;

  /// Report kind.
  final ReportType type;

  /// Related line id, if any.
  final String? lineId;

  /// Related stop id, if any.
  final String? stopId;

  /// For [ReportType.noPasa]: minutes the rider had been waiting.
  final int? waitedMin;

  /// Where the report was made.
  final LatLng position;

  /// When it was created.
  final DateTime createdAt;

  /// Net community votes (confirmations minus denials).
  final int votes;

  /// Optional short comment.
  final String? comment;

  /// Age of the report relative to [now].
  Duration ageAt(DateTime now) => now.difference(createdAt);

  /// Copy with changes.
  UserReport copyWith({int? votes, String? comment}) => UserReport(
    id: id,
    type: type,
    lineId: lineId,
    stopId: stopId,
    waitedMin: waitedMin,
    position: position,
    createdAt: createdAt,
    votes: votes ?? this.votes,
    comment: comment ?? this.comment,
  );

  /// Serializes to JSON.
  Map<String, Object?> toJson() => {
    'id': id,
    'type': type.key,
    if (lineId != null) 'lineId': lineId,
    if (stopId != null) 'stopId': stopId,
    'waitedMin': ?waitedMin,
    'position': {'lat': position.latitude, 'lng': position.longitude},
    'createdAt': createdAt.toUtc().toIso8601String(),
    'votes': votes,
    if (comment != null) 'comment': comment,
  };

  @override
  bool operator ==(Object other) =>
      other is UserReport && other.id == id && other.votes == votes;

  @override
  int get hashCode => Object.hash(id, votes);
}
