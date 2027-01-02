import 'dart:ui' show Color;

import 'package:latlong2/latlong.dart';

import 'json_utils.dart';
import 'line_trust.dart';
import 'schedule.dart';
import 'section_fares.dart';
import 'stop.dart';
import 'transit_mode.dart';

/// A transit line (metro, BRT or bus route).
class TransitLine {
  /// Creates a line.
  const TransitLine({
    required this.id,
    required this.code,
    required this.name,
    required this.mode,
    required this.stopIds,
    required this.shape,
    this.returnStopIds = const [],
    this.returnShape = const [],
    this.operator,
    this.popularName,
    this.badge,
    this.sign,
    this.colorValue = 0xFF607D8B,
    this.oneWay = false,
    this.hasExplicitShape = true,
    this.shapeInferred = false,
    this.avgSpeedKmh = 18,
    this.headway = const Headway(peakMin: 10, offPeakMin: 15),
    this.schedule = Schedule.always,
    this.verified = false,
    this._trust,
    this.source,
    this.lastVerified,
    this.notes,
    this.sections,
  });

  /// Parses a line. When `shape` is missing or has fewer than two points the
  /// stop coordinates (looked up in [stopsById]) are joined instead.
  /// Unknown stop ids are dropped. Returns `null` if `id` is missing.
  static TransitLine? tryFromJson(
    Map<String, Object?> json, {
    Map<String, Stop> stopsById = const {},
  }) {
    final id = jsonString(json['id']);
    if (id == null || id.isEmpty) return null;
    List<String> known(Object? raw) => [
      for (final s in jsonStringList(raw))
        if (stopsById.isEmpty || stopsById.containsKey(s)) s,
    ];
    // Zones go one to one with the ids of the file: a stop that is dropped
    // takes its own along.
    List<int>? zones(Object? raw, Object? ids) {
      final zones = jsonList(raw), stops = jsonList(ids);
      if (zones.length != stops.length) return null;
      return [
        for (final (i, s) in stops.indexed)
          if (jsonString(s) case final id?
              when stopsById.isEmpty || stopsById.containsKey(id))
            jsonDouble(zones[i])?.toInt() ?? -1,
      ];
    }

    List<LatLng> points(Object? raw) => [
      for (final p in jsonList(raw)) ?jsonLatLng(p),
    ];
    final stopIds = known(json['stopIds'] ?? json['stops']);
    final returnStopIds = known(json['returnStopIds']);
    final returnShape = points(json['returnShape']);
    // Half a return is no return: the way there, backwards, is a better guess.
    final ownReturn = returnStopIds.length >= 2 && returnShape.length >= 2;
    var shape = points(json['shape']);
    final explicit = shape.length >= 2;
    if (!explicit) {
      shape = [for (final s in stopIds) ?stopsById[s]?.position];
    }
    final speed = jsonDouble(json['avgSpeedKmh']);
    final sections = jsonMap(json['sections']);
    return TransitLine(
      id: id,
      code: jsonString(json['code']) ?? id,
      name: jsonString(json['name']) ?? id,
      mode: TransitMode.fromJson(json['mode']),
      operator: jsonString(json['operator']),
      popularName: jsonString(json['popularName']),
      badge: jsonString(json['badge']),
      sign: jsonString(json['sign']),
      colorValue: parseColor(jsonString(json['color'])) ?? 0xFF607D8B,
      stopIds: stopIds,
      returnStopIds: ownReturn ? returnStopIds : const [],
      returnShape: ownReturn ? returnShape : const [],
      oneWay: jsonBool(json['oneWay']) ?? false,
      shape: shape,
      hasExplicitShape: explicit,
      shapeInferred: explicit && (jsonBool(json['shapeInferred']) ?? false),
      avgSpeedKmh: (speed == null || speed <= 0) ? 18 : speed,
      headway: Headway.fromJson(
        json['headwayMin'] ?? json['headway'],
        json['weekendHeadwayMin'],
      ),
      schedule: Schedule.fromJson(json['schedule']),
      verified: jsonBool(json['verified']) ?? false,
      trust: LineTrust.tryFromJson(jsonMap(json['trust'])),
      source: jsonString(json['source']),
      lastVerified: jsonString(json['lastVerified']),
      notes: jsonString(json['notes']),
      sections: SectionFares.tryFromJson(
        sections,
        stops: zones(sections?['stops'], json['stopIds'] ?? json['stops']),
        returnStops: ownReturn
            ? zones(sections?['returnStops'], json['returnStopIds'])
            : const [],
      ),
    );
  }

  /// Parses a line or throws [FormatException].
  factory TransitLine.fromJson(
    Map<String, Object?> json, {
    Map<String, Stop> stopsById = const {},
  }) =>
      tryFromJson(json, stopsById: stopsById) ??
      (throw FormatException('Línea inválida: $json'));

  /// Parses `#RRGGBB` / `#AARRGGBB` into an ARGB int.
  static int? parseColor(String? hex) {
    if (hex == null) return null;
    var h = hex.trim().replaceFirst('#', '').replaceFirst('0x', '');
    if (h.length == 3) h = h.split('').map((c) => '$c$c').join();
    if (h.length == 6) h = 'FF$h';
    if (h.length != 8) return null;
    return int.tryParse(h, radix: 16);
  }

  /// Stable id, e.g. `metro_l1`.
  final String id;

  /// Short code shown on badges ("L1", "E", "C4").
  final String code;

  /// Full name.
  final String name;

  /// Transport mode.
  final TransitMode mode;

  /// Operator, if known.
  final String? operator;

  /// Name riders use: the company painted on the bus ("Guadalajara",
  /// "CATAR") or the system ("Trole", "Ecovía").
  final String? popularName;

  /// Short chip label when it differs from [code] (buses: company plus a
  /// differentiator, e.g. "CATAR Marín").
  final String? badge;

  /// Windshield sign (letrero): "Pueblo Blanco – Asamblea".
  final String? sign;

  /// Label for badges/chips: [badge] for buses, otherwise the official code.
  String get badgeLabel => badge ?? code;

  /// What its sign says, on the map and in lists. The colour and the pictogram
  /// already tell it is a feeder, so only where it goes: "Calderón".
  String get signLabel => badgeLabel.replaceFirst('Alimentador ', '');

  /// The whole name: "Guadalajara: Pueblo Blanco – Asamblea", "Trole C4:
  /// Quitumbe – La Colón". A company has many routes, and nobody waits for the
  /// bus by its company alone.
  String get displayName => sign == null ? shortName : '$_called: $sign';

  /// Before a [sign] the company is enough: what the [badge] adds to tell its
  /// routes apart is in the sign.
  String get _called => switch (mode) {
    TransitMode.busUrbano ||
    TransitMode.interparroquial => popularName ?? shortName,
    _ => shortName,
  };

  /// What a rider calls it inside a sentence: "Guadalajara", "Trole C4".
  String get shortName => badge ?? '${popularName ?? mode.label} $code';

  /// The same with its article, and what it is when the name does not say so:
  /// "el Metro", "la Ecovía E1", "el bus Guadalajara".
  String get withArticle => _the(shortName);

  /// The same beside its [sign], which tells the routes of a company apart:
  /// "el bus Disutran" and not "el bus Disutran Khon hacia Khon".
  String get withArticleBesideSign =>
      sign == null ? withArticle : _the(_called);

  String _the(String name) => switch (mode) {
    TransitMode.metro => 'el Metro',
    TransitMode.ecovia => 'la $name',
    TransitMode.busUrbano ||
    TransitMode.interparroquial ||
    TransitMode.other => 'el bus $name',
    TransitMode.trolebus ||
    TransitMode.corredor ||
    TransitMode.alimentador => 'el $name',
  };

  /// ARGB color value.
  final int colorValue;

  /// Ordered stop ids (direction A→B).
  final List<String> stopIds;

  /// If false the line also runs B→A: over [returnStopIds] when somebody
  /// mapped them, otherwise back over the same stops.
  final bool oneWay;

  /// Ordered stop ids of the way back (B→A); empty when nobody mapped it.
  final List<String> returnStopIds;

  /// Polyline of the way back (B→A); empty like [returnStopIds].
  final List<LatLng> returnShape;

  /// Whether the way back has its own streets and stops. In Quito most do:
  /// the centre is one-way streets, and across an avenue is another stop.
  bool get hasOwnReturn => returnStopIds.isNotEmpty;

  /// Stop ids in travel order, there or [back].
  List<String> stopIdsOf({required bool back}) => !back
      ? stopIds
      : hasOwnReturn
      ? returnStopIds
      : stopIds.reversed.toList();

  /// Polyline in travel order, there or [back].
  List<LatLng> shapeOf({required bool back}) => !back
      ? shape
      : hasOwnReturn
      ? returnShape
      : shape.reversed.toList();

  /// Where the bus says it goes, there or [back]: the end of its [sign]. The
  /// last stop is often a corner nobody asks for ("Av. Pichincha y N4c" for
  /// "La Marín"). Null when the sign does not name both ends.
  String? headingOf({required bool back}) {
    final ends = sign?.split(' – ') ?? const [];
    if (ends.length < 2) return null;
    return (back ? ends.first : ends.last).trim();
  }

  /// Polyline (A→B). Falls back to stop coordinates when absent.
  final List<LatLng> shape;

  /// Whether [shape] came from the dataset (false = joined stop coordinates).
  final bool hasExplicitShape;

  /// The route was rebuilt from its stops over the street network: likely,
  /// not surveyed.
  final bool shapeInferred;

  /// Average commercial speed, km/h (includes dwell time).
  final double avgSpeedKmh;

  /// Peak / off-peak headways.
  final Headway headway;

  /// Weekly operating hours.
  final Schedule schedule;

  /// Whether the city or its operator says it runs.
  final bool verified;

  final LineTrust? _trust;

  /// Who says it runs, and how sure it is.
  LineTrust get trust =>
      _trust ??
      (verified
          ? const LineTrust(
              level: TrustLevel.confirmed,
              hours: HoursSource.city,
            )
          : const LineTrust());

  /// Too few say it runs to send somebody to wait for it without a warning.
  bool get isWeak => trust.level == TrustLevel.weak;

  /// Source URL.
  final String? source;

  /// Date of last verification (ISO string).
  final String? lastVerified;

  /// How sure the route and the hours are, written for whoever rides it.
  final String? notes;

  /// Prices by stretch, on the lines that do not charge the fare of [mode].
  final SectionFares? sections;

  /// Line color.
  Color get color => Color(colorValue);

  /// A special service before dawn whose hours nobody publishes. It is listed,
  /// but no trip counts on it: nobody should wait at three in the morning for
  /// a guess.
  bool get runsBeforeDawnOnly {
    final day = schedule.weekday ?? schedule.saturday ?? schedule.sunday;
    return trust.hours == HoursSource.estimated &&
        day != null &&
        day.endMinute <= 8 * 60;
  }

  /// Whether the line is in service at [time].
  bool isOperating(DateTime time) => schedule.isOperating(time);

  /// Serializes to the dataset schema.
  Map<String, Object?> toJson() => {
    'id': id,
    'code': code,
    'name': name,
    'mode': mode.key,
    if (operator != null) 'operator': operator,
    'popularName': ?popularName,
    'badge': ?badge,
    'sign': ?sign,
    'color':
        '#${(colorValue & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}',
    'stopIds': stopIds,
    'oneWay': oneWay,
    if (hasExplicitShape)
      'shape': [
        for (final p in shape) [p.latitude, p.longitude],
      ],
    if (hasOwnReturn) ...{
      'returnStopIds': returnStopIds,
      'returnShape': [
        for (final p in returnShape) [p.latitude, p.longitude],
      ],
    },
    if (shapeInferred) 'shapeInferred': true,
    'avgSpeedKmh': avgSpeedKmh,
    'headwayMin': headway.toJson(),
    'weekendHeadwayMin': ?headway.weekendToJson(),
    'schedule': schedule.toJson(),
    'verified': verified,
    'trust': ?_trust?.toJson(),
    if (source != null) 'source': source,
    if (lastVerified != null) 'lastVerified': lastVerified,
    'notes': ?notes,
    'sections': ?sections?.toJson(),
  };

  @override
  bool operator ==(Object other) => other is TransitLine && other.id == id;

  @override
  int get hashCode => id.hashCode;

  @override
  String toString() => 'TransitLine($id)';
}
