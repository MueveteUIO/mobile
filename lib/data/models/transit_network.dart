import 'dart:convert';

import 'fare.dart';
import 'json_utils.dart';
import 'stop.dart';
import 'transit_line.dart';
import 'transit_mode.dart';

/// A data source cited by the dataset.
class DataSource {
  /// Creates a source.
  const DataSource({required this.name, this.url, this.accessed});

  /// Parses a source object.
  factory DataSource.fromJson(Map<String, Object?> json) => DataSource(
    name: jsonString(json['name']) ?? 'Fuente',
    url: jsonString(json['url']),
    accessed: jsonString(json['accessed']),
  );

  /// Name.
  final String name;

  /// URL.
  final String? url;

  /// Access date (ISO).
  final String? accessed;
}

/// Dataset metadata.
class NetworkMeta {
  /// Creates metadata.
  const NetworkMeta({
    this.version = '0',
    this.generatedAt,
    this.coverage,
    this.currency = 'USD',
    this.sources = const [],
    this.disclaimer,
  });

  /// Parses metadata (all fields optional).
  factory NetworkMeta.fromJson(Map<String, Object?>? json) {
    if (json == null) return const NetworkMeta();
    return NetworkMeta(
      version: jsonString(json['version']) ?? '0',
      generatedAt: jsonString(json['generatedAt']),
      coverage: jsonString(json['coverage']),
      currency: jsonString(json['currency']) ?? 'USD',
      sources: [
        for (final s in jsonList(json['sources']))
          if (jsonMap(s) case final m?) DataSource.fromJson(m),
      ],
      disclaimer: jsonString(json['disclaimer']),
    );
  }

  /// Dataset version.
  final String version;

  /// Generation date (ISO).
  final String? generatedAt;

  /// Coverage description.
  final String? coverage;

  /// Currency code.
  final String currency;

  /// Cited sources.
  final List<DataSource> sources;

  /// Legal / accuracy disclaimer.
  final String? disclaimer;
}

/// The whole offline transit dataset (`assets/data/transit_uio.json`).
class TransitNetwork {
  /// Creates a network and builds lookup maps.
  TransitNetwork({
    this.meta = const NetworkMeta(),
    this.fares = const [],
    this.stops = const [],
    this.lines = const [],
  }) : stopById = {for (final s in stops) s.id: s},
       lineById = {for (final l in lines) l.id: l};

  /// Parses the dataset. Invalid stops / lines / fares are skipped, and
  /// lines with fewer than two valid stops are dropped.
  factory TransitNetwork.fromJson(Map<String, Object?> json) {
    final stops = <Stop>[];
    final seen = <String>{};
    for (final raw in jsonList(json['stops'])) {
      final m = jsonMap(raw);
      final stop = m == null ? null : Stop.tryFromJson(m);
      if (stop != null && seen.add(stop.id)) stops.add(stop);
    }
    final stopsById = {for (final s in stops) s.id: s};
    final lines = <TransitLine>[];
    for (final raw in jsonList(json['lines'])) {
      final m = jsonMap(raw);
      final line = m == null
          ? null
          : TransitLine.tryFromJson(m, stopsById: stopsById);
      if (line != null && line.stopIds.length >= 2) lines.add(line);
    }
    return TransitNetwork(
      meta: NetworkMeta.fromJson(jsonMap(json['meta'])),
      fares: [
        for (final raw in jsonList(json['fares']))
          if (jsonMap(raw) case final m?) ?Fare.tryFromJson(m),
      ],
      stops: stops,
      lines: lines,
    );
  }

  /// Parses a JSON string (top-level function friendly for `compute`).
  static TransitNetwork parse(String source) {
    final decoded = jsonDecode(source);
    final map = jsonMap(decoded);
    if (map == null) {
      throw const FormatException('transit_uio.json debe ser un objeto');
    }
    return TransitNetwork.fromJson(map);
  }

  /// Metadata.
  final NetworkMeta meta;

  /// Fares by mode.
  final List<Fare> fares;

  /// All stops.
  final List<Stop> stops;

  /// All lines.
  final List<TransitLine> lines;

  /// Stop lookup by id.
  final Map<String, Stop> stopById;

  /// Line lookup by id.
  final Map<String, TransitLine> lineById;

  /// Fare for [mode] on the day of [at] (default: today); falls back to the
  /// bus fare, then to any fare.
  Fare? fareFor(TransitMode mode, {DateTime? at}) {
    final when = at ?? DateTime.now();
    return _fareOf(mode, when) ??
        _fareOf(TransitMode.busUrbano, when) ??
        (fares.isEmpty ? null : fares.first);
  }

  /// The version in force on [when]. When the dataset has a gap, the last one
  /// that started before (an old price beats no price).
  Fare? _fareOf(TransitMode mode, DateTime when) {
    Fare? previous, first;
    for (final f in fares) {
      if (f.mode != mode) continue;
      if (f.appliesOn(when)) return f;
      first ??= f;
      final from = f.validFrom;
      if (from != null && from.isAfter(when)) continue;
      final best = previous?.validFrom;
      if (previous == null ||
          (from != null && (best == null || from.isAfter(best)))) {
        previous = f;
      }
    }
    return previous ?? first;
  }

  /// The next announced price change for [mode] after [at], or null.
  Fare? nextFareFor(TransitMode mode, {DateTime? at}) {
    final when = at ?? DateTime.now();
    final current = fareFor(mode, at: when);
    Fare? next;
    for (final f in fares) {
      final from = f.validFrom;
      if (f.mode != mode || from == null || !from.isAfter(when)) continue;
      if (f.full == current?.full && f.reduced == current?.reduced) continue;
      if (next == null || from.isBefore(next.validFrom!)) next = f;
    }
    return next;
  }

  /// Stops of [line] in travel order, there or [back].
  List<Stop> stopsOf(TransitLine line, {bool back = false}) => [
    for (final id in line.stopIdsOf(back: back)) ?stopById[id],
  ];

  /// The direction as a rider asks for it, there or [back]: what the sign
  /// says or, without one, the last stop.
  String headingOf(TransitLine line, {bool back = false}) =>
      line.headingOf(back: back) ??
      stopById[line.stopIdsOf(back: back).lastOrNull]?.name ??
      line.name;

  /// Lines serving the stop with id [stopId], in either direction.
  List<TransitLine> linesAt(String stopId) => _linesByStop[stopId] ?? const [];

  /// [linesAt] for someone waiting there at [time]: the lines running come
  /// first and, among them, the ones that pass most often.
  List<TransitLine> linesToCatchAt(String stopId, DateTime time) {
    int off(TransitLine l) => l.isOperating(time) ? 0 : 1;
    return [...linesAt(stopId)]..sort((a, b) {
      final running = off(a).compareTo(off(b));
      if (running != 0) return running;
      final often = a.headway
          .minutesAt(time)
          .compareTo(b.headway.minutesAt(time));
      return often != 0 ? often : a.name.compareTo(b.name);
    });
  }

  late final Map<String, List<TransitLine>> _linesByStop = () {
    final out = <String, List<TransitLine>>{};
    for (final l in lines) {
      for (final id in {...l.stopIds, ...l.returnStopIds}) {
        (out[id] ??= []).add(l);
      }
    }
    return out;
  }();
}
