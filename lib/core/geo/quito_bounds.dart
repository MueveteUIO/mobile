import 'package:latlong2/latlong.dart';

/// Reference coordinates for the Distrito Metropolitano de Quito.
abstract final class QuitoGeo {
  /// Historic center (Plaza Grande) – default map center.
  static const LatLng center = LatLng(-0.2201, -78.5123);

  /// South-west corner of the supported area (Guamaní / valleys).
  static const LatLng southWest = LatLng(-0.4200, -78.6200);

  /// North-east corner of the supported area (Calderón, Tumbaco and, past the equator, Pululahua / Mitad del Mundo).
  static const LatLng northEast = LatLng(0.0500, -78.3200);

  /// Whether [p] lies inside the supported bounding box.
  static bool contains(LatLng p) =>
      p.latitude >= southWest.latitude &&
      p.latitude <= northEast.latitude &&
      p.longitude >= southWest.longitude &&
      p.longitude <= northEast.longitude;
}
