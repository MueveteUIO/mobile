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
    );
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
}
