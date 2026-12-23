import 'package:latlong2/latlong.dart';

/// Reference coordinates for the Distrito Metropolitano de Quito.
abstract final class QuitoGeo {
  /// Historic center (Plaza Grande) – default map center.
  static const LatLng center = LatLng(-0.2201, -78.5123);

  /// South-west corner of the supported area: past Píntag and Amaguaña.
  /// With [northEast], every stop and the 2 km around it that people walk.
  static const LatLng southWest = LatLng(-0.4300, -78.6200);

  /// North-east corner of the supported area: past El Quinche and, over the
  /// equator, Calacalí.
  static const LatLng northEast = LatLng(0.0500, -78.2600);

  /// Whether [p] lies inside the supported bounding box.
  static bool contains(LatLng p) =>
      p.latitude >= southWest.latitude &&
      p.latitude <= northEast.latitude &&
      p.longitude >= southWest.longitude &&
      p.longitude <= northEast.longitude;
}
