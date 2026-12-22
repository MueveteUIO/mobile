import 'json_utils.dart';
import 'transit_mode.dart';

/// Fare for one transport mode (USD).
class Fare {
  /// Creates a fare.
  const Fare({
    required this.mode,
    required this.full,
    double? reduced,
    this.notes,
    this.integratesWith = const [],
    this.validFrom,
    this.validUntil,
    this.confirmed = true,
  }) : reduced = reduced ?? full;

  /// Parses a fare; returns `null` when `full` is missing.
  static Fare? tryFromJson(Map<String, Object?> json) {
    final full = jsonDouble(json['full'] ?? json['price']);
    if (full == null) return null;
    return Fare(
      mode: TransitMode.fromJson(json['mode']),
      full: full,
      reduced: jsonDouble(json['reduced']),
      notes: jsonString(json['notes']),
      integratesWith: [
        for (final m in jsonList(json['integratesWith']))
          TransitMode.fromJson(m),
      ],
      validFrom: _day(json['validFrom']),
      validUntil: _day(json['validUntil']),
      confirmed: json['confirmed'] != false,
    );
  }

  /// Parses `YYYY-MM-DD` as a local calendar day (fares change at midnight
  /// in Quito, not at a UTC instant).
  static DateTime? _day(Object? raw) {
    final parsed = DateTime.tryParse(jsonString(raw) ?? '');
    return parsed == null
        ? null
        : DateTime(parsed.year, parsed.month, parsed.day);
  }

  /// Parses a fare or throws [FormatException].
  factory Fare.fromJson(Map<String, Object?> json) =>
      tryFromJson(json) ?? (throw FormatException('Tarifa inválida: $json'));

  /// Mode this fare applies to.
  final TransitMode mode;

  /// Full (general) fare.
  final double full;

  /// Reduced fare (students, seniors, people with disabilities).
  final double reduced;

  /// Free-text notes from the source (may describe fare integration).
  final String? notes;

  /// Optional structured integration info: modes reachable with a free /
  /// differential transfer from this mode. Used by `FarePolicy.fromFares`.
  final List<TransitMode> integratesWith;

  /// Price to pay depending on [reducedFare].
  double price({bool reducedFare = false}) => reducedFare ? reduced : full;

  /// Serializes to the dataset schema.
  Map<String, Object?> toJson() => {
    'mode': mode.key,
    'full': full,
    'reduced': reduced,
    if (notes != null) 'notes': notes,
    if (integratesWith.isNotEmpty)
      'integratesWith': [for (final m in integratesWith) m.key],
  };

  /// First day this fare applies (inclusive); null = always applied.
  final DateTime? validFrom;

  /// Last day this fare applies (inclusive); null = no known end.
  final DateTime? validUntil;

  /// False while the amount has no official source; the UI must say so.
  final bool confirmed;

  /// Whether this fare applies on the calendar day of [at].
  bool appliesOn(DateTime at) {
    final day = DateTime(at.year, at.month, at.day);
    final from = validFrom, until = validUntil;
    return (from == null || !day.isBefore(from)) &&
        (until == null || !day.isAfter(until));
  }
}
