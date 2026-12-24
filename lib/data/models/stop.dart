import 'package:latlong2/latlong.dart';

import 'json_utils.dart';
import 'transit_mode.dart';

/// A boarding point (station or bus stop).
class Stop {
  /// Creates a stop.
  const Stop({
    required this.id,
    required this.name,
    required this.position,
    this.modes = const [],
    this.parish,
  });

  /// Parses a stop; returns `null` when `id` or coordinates are missing.
  static final RegExp _sn = RegExp(
    r'^Parada s/n\s*(?:[–-]\s*(.+))?$',
    caseSensitive: false,
  );

  static final RegExp _unnamed = RegExp(
    r'^(?:NA|\d+|unknown|sin nombre|parada(?: sin nombre| de bus| buse?s?)?)$',
    caseSensitive: false,
  );

  /// The "Y" of a corner, not the one in "La Y" or "Y de Puembo".
  static final RegExp _corner = RegExp(
    r'(?<!\bla|,) Y (?=\S)',
    caseSensitive: false,
  );
  static final RegExp _heading = RegExp(r'\s+[NSEO]-([NSEO])$');
  static final RegExp _article = RegExp(r'^De (?=(Las|Los|La) )');
  static const _toward = {'N': 'norte', 'S': 'sur', 'E': 'este', 'O': 'oeste'};

  /// Turns OSM's "Parada s/n – Iñaquito" (sin nombre) into plain Spanish:
  /// "Parada en Iñaquito", or "Parada sin nombre" without a parish.
  ///
  /// A name that says nothing ("NA", "6", "Unknown") counts as no name, and the
  /// surveyor's "S-N" becomes where that bus goes: "hacia el norte". A
  /// leading "De" ("De Las Universidades") is left over from "Parada de…".
  static String readableName(String raw, [String? parish]) {
    final name = raw.trim();
    final m = _sn.firstMatch(name);
    if (m == null && !_unnamed.hasMatch(name)) {
      return name
          .replaceFirst(_article, '')
          .replaceAll(_corner, ' y ')
          .replaceFirstMapped(
            _heading,
            (h) => ' hacia el ${_toward[h.group(1)!.toUpperCase()]}',
          );
    }
    final where = m?.group(1) ?? parish;
    return where == null || where.isEmpty
        ? 'Parada sin nombre'
        : 'Parada en $where';
  }

  static Stop? tryFromJson(Map<String, Object?> json) {
    final id = jsonString(json['id']);
    final position = jsonLatLng(json) ?? jsonLatLng(json['position']);
    if (id == null || id.isEmpty || position == null) return null;
    return Stop(
      id: id,
      name: readableName(
        jsonString(json['name']) ?? id,
        jsonString(json['parish']),
      ),
      position: position,
      modes: [for (final m in jsonList(json['modes'])) TransitMode.fromJson(m)],
      parish: jsonString(json['parish']),
    );
  }

  /// Parses a stop or throws [FormatException].
  factory Stop.fromJson(Map<String, Object?> json) =>
      tryFromJson(json) ?? (throw FormatException('Parada inválida: $json'));

  /// Stable identifier, e.g. `metro_el_recreo`.
  final String id;

  /// Display name.
  final String name;

  /// Whether people call it something. Otherwise [name] only says where it
  /// is (see [readableName]), and the map already shows that.
  bool get hasName =>
      !name.startsWith('Parada en ') && name != 'Parada sin nombre';

  /// Coordinate.
  final LatLng position;

  /// Modes serving this stop.
  final List<TransitMode> modes;

  /// Parish (parroquia), if known.
  final String? parish;

  /// Serializes to the dataset schema.
  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'lat': position.latitude,
    'lng': position.longitude,
    'modes': [for (final m in modes) m.key],
    if (parish != null) 'parish': parish,
  };

  @override
  bool operator ==(Object other) => other is Stop && other.id == id;

  @override
  int get hashCode => id.hashCode;

  @override
  String toString() => 'Stop($id)';
}
