import 'json_utils.dart';

/// Prices of a line that charges by the stretch ridden, not by the boarding:
/// the rural lines since 1 January 2027 (Ordenanza Metropolitana 127-2026).
///
/// The ordinance prices the trip between named points; every stop belongs to
/// one of them (its zone).
class SectionFares {
  /// Creates the prices.
  const SectionFares({
    required this.points,
    required this.stops,
    required this.full,
    required this.reduced,
    this.returnStops = const [],
    this.validFrom,
    this.source,
    this.sourceName,
  });

  /// Parses `sections` of a line. [stops] and [returnStops] are the zones of
  /// the stops the line kept. Null when a price could be read wrong: the fare
  /// of the mode is then the better guess.
  static SectionFares? tryFromJson(
    Object? raw, {
    required List<int>? stops,
    required List<int>? returnStops,
  }) {
    final json = jsonMap(raw);
    if (json == null || stops == null || returnStops == null) return null;
    final points = jsonStringList(json['points']);
    final n = points.length;
    if (n == 0 || [...stops, ...returnStops].any((z) => z < 0 || z >= n)) {
      return null;
    }
    List<List<double>>? prices(Object? raw) {
      final rows = [
        for (final row in jsonList(raw))
          [for (final v in jsonList(row)) ?jsonDouble(v)],
      ];
      final square = rows.length == n && rows.every((r) => r.length == n);
      return square ? rows : null;
    }

    final full = prices(json['full']);
    final reduced = prices(json['reduced']);
    if (full == null || reduced == null) return null;
    return SectionFares(
      points: points,
      stops: stops,
      returnStops: returnStops,
      full: full,
      reduced: reduced,
      validFrom: jsonDay(json['validFrom']),
      source: jsonString(json['source']),
      sourceName: jsonString(json['sourceName']),
    );
  }

  /// The points the ordinance names, in the order of the way there.
  final List<String> points;

  /// Zone (index in [points]) of each stop of the way there.
  final List<int> stops;

  /// Zone of each stop of the way back; empty when it has no stops of its own.
  final List<int> returnStops;

  /// General price in USD, `[from][to]`.
  final List<List<double>> full;

  /// Reduced price in USD, `[from][to]`.
  final List<List<double>> reduced;

  /// First day these prices apply (inclusive); null = always.
  final DateTime? validFrom;

  /// Source URL.
  final String? source;

  /// What the source is, to go after "Precios del".
  final String? sourceName;

  /// Whether the national agency set these prices: the city cannot act on a
  /// bus that leaves the district.
  bool get national => sourceName?.contains('ANT') ?? false;

  /// Whether every trip costs the same.
  bool get isFlat => points.length == 1;

  /// Whether these prices apply on the calendar day of [at].
  bool appliesOn(DateTime at) {
    final from = validFrom;
    return from == null || !DateTime(at.year, at.month, at.day).isBefore(from);
  }

  /// Zones in travel order, there or [back].
  List<int> zonesOf({required bool back}) => !back
      ? stops
      : returnStops.isNotEmpty
      ? returnStops
      : stops.reversed.toList();

  /// Price between two zones.
  double price(int from, int to, {bool reducedFare = false}) =>
      (reducedFare ? reduced : full)[from][to];

  /// Serializes to the dataset schema.
  Map<String, Object?> toJson() => {
    'validFrom': ?validFrom?.toIso8601String().substring(0, 10),
    'source': ?source,
    'sourceName': ?sourceName,
    'points': points,
    'stops': stops,
    if (returnStops.isNotEmpty) 'returnStops': returnStops,
    'full': full,
    'reduced': reduced,
  };
}
