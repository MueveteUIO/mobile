/// Tolerant JSON readers shared by the model `fromJson` factories.
///
/// They never throw on wrong types: they return the fallback instead, so a
/// partially filled dataset still loads.
library;

import 'package:latlong2/latlong.dart';

/// Reads a string (numbers are stringified).
String? jsonString(Object? v) => switch (v) {
  String s => s,
  num n => n.toString(),
  _ => null,
};

/// Reads a double (accepts numeric strings).
double? jsonDouble(Object? v) => switch (v) {
  num n => n.toDouble(),
  String s => double.tryParse(s.replaceAll(',', '.')),
  _ => null,
};

/// Reads a bool (accepts "true"/"false", 1/0).
bool? jsonBool(Object? v) => switch (v) {
  bool b => b,
  num n => n != 0,
  String s =>
    s.toLowerCase() == 'true'
        ? true
        : (s.toLowerCase() == 'false' ? false : null),
  _ => null,
};

/// Reads `YYYY-MM-DD` as a local calendar day (fares change at midnight in
/// Quito, not at a UTC instant).
DateTime? jsonDay(Object? v) {
  final parsed = DateTime.tryParse(jsonString(v) ?? '');
  return parsed == null
      ? null
      : DateTime(parsed.year, parsed.month, parsed.day);
}

/// Reads a JSON object.
Map<String, Object?>? jsonMap(Object? v) =>
    v is Map ? v.map((k, val) => MapEntry(k.toString(), val)) : null;

/// Reads a JSON array.
List<Object?> jsonList(Object? v) => v is List ? v : const [];

/// Reads a list of strings, skipping invalid entries.
List<String> jsonStringList(Object? v) => [
  for (final e in jsonList(v)) ?jsonString(e),
];

/// Reads a coordinate from `[lat, lng]` or `{lat, lng}` / `{latitude, longitude}`.
LatLng? jsonLatLng(Object? v) {
  double? lat, lng;
  if (v is List && v.length >= 2) {
    lat = jsonDouble(v[0]);
    lng = jsonDouble(v[1]);
  } else if (v is Map) {
    lat = jsonDouble(v['lat'] ?? v['latitude']);
    lng = jsonDouble(v['lng'] ?? v['lon'] ?? v['longitude']);
  }
  if (lat == null || lng == null) return null;
  if (lat.abs() > 90 || lng.abs() > 180) return null;
  return LatLng(lat, lng);
}

/// Reads a date / date-time (ISO 8601).
DateTime? jsonDate(Object? v) {
  final s = jsonString(v);
  return s == null ? null : DateTime.tryParse(s);
}
