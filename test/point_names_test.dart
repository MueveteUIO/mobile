import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:muevete_uio/data/models/models.dart';
import 'package:muevete_uio/features/map/traffic/road_network.dart';
import 'package:muevete_uio/features/routing/application/places.dart';
import 'package:muevete_uio/features/routing/application/point_names.dart';

RoadSegment _road(String name, RoadClass c, List<LatLng> points) => RoadSegment(
  id: 0,
  name: name,
  roadClass: c,
  oneway: false,
  weight: 1,
  points: points,
);

Place _known(String name, LatLng at, {String group = 'cultura'}) =>
    Place(name: name, position: at, kind: PlaceKind.landmark, group: group);

void main() {
  // 0.001 degrees: about 110 m.
  final roads = RoadNetwork(
    version: 't',
    attribution: 't',
    segments: [
      _road('Avenida la Gasca', RoadClass.secondary, const [
        LatLng(-0.20, -78.50),
        LatLng(-0.20, -78.48),
      ]),
      _road('Avenida América', RoadClass.primary, const [
        LatLng(-0.21, -78.49),
        LatLng(-0.19, -78.49),
      ]),
      // Beside the América, never crossing it.
      _road('Calle Ulloa', RoadClass.secondary, const [
        LatLng(-0.199, -78.4897),
        LatLng(-0.190, -78.4897),
      ]),
    ],
  );
  const corner = LatLng(-0.2002, -78.4902);

  test('a corner is its two streets, the main one first', () {
    final p = placeAtPoint(corner, roads: roads);
    expect(p.name, 'América y La Gasca');
    expect(p.subtitle, 'Punto en el mapa');
    expect(p.kind, PlaceKind.mapPoint);
    expect(p.position, corner);
  });

  test('two streets side by side are not a corner', () {
    const between = LatLng(-0.195, -78.4899);
    expect(placeAtPoint(between, roads: roads).unnamed, isTrue);
  });

  test('else a known place, a stop or the neighbourhood', () {
    const p = LatLng(-0.25, -78.52);
    final theatre = _known('Teatro México', const LatLng(-0.2505, -78.52));
    final barrio = _known(
      'Chimbacalle',
      const LatLng(-0.2502, -78.52),
      group: 'barrio',
    );
    final stop = Stop.fromJson(const {
      'id': 's',
      'name': 'La Magdalena',
      'lat': -0.2515,
      'lng': -78.52,
      'modes': ['bus'],
    });
    String name(List<Place> known, List<Stop> stops) =>
        placeAtPoint(p, roads: roads, known: known, stops: stops).name;
    expect(name([barrio, theatre], [stop]), 'Cerca de Teatro México');
    expect(name([barrio], [stop]), 'Cerca de La Magdalena');
    expect(name([barrio], const []), 'Cerca de Chimbacalle');
    expect(name(const [], const []), 'Punto en el mapa');
  });

  test('a campus is named before the stop past its fence', () {
    const p = LatLng(-0.25, -78.52);
    Place campus(double lat) => Place(
      name: 'Escuela Politécnica Nacional',
      subtitle: 'Universidad, La Floresta',
      position: LatLng(lat, -78.52),
      kind: PlaceKind.landmark,
      group: 'educacion',
    );
    final stop = Stop.fromJson(const {
      'id': 's',
      'name': 'La Magdalena',
      'lat': -0.2515,
      'lng': -78.52,
      'modes': ['bus'],
    });
    String name(double lat) =>
        placeAtPoint(p, known: [campus(lat)], stops: [stop]).name;
    // 200 m from its mark, against a stop at 165 m.
    expect(name(-0.2482), 'Cerca de Escuela Politécnica Nacional');
    // Past the campus, the stop.
    expect(name(-0.2470), 'Cerca de La Magdalena');
  });

  test('inside a sentence it is still a point', () {
    final p = Place.near(corner, 'El Recreo');
    expect(p.spoken, 'un punto cerca de El Recreo');
    expect(p.nameForOthers, 'un punto cerca de El Recreo');
    expect(Place.point(corner).nameForOthers, isNull);
  });
}
