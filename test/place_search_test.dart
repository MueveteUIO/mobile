import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart' show Icons;
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:muevete_uio/features/map/traffic/road_network.dart';
import 'package:muevete_uio/features/routing/application/place_search.dart';
import 'package:muevete_uio/features/routing/application/places.dart';

Place poi(String name, double lat, double lng, {String? sub}) => Place(
  name: name,
  subtitle: sub,
  position: LatLng(lat, lng),
  kind: PlaceKind.poi,
);

RoadSegment road(int id, String name, List<LatLng> pts) => RoadSegment(
  id: id,
  name: name,
  roadClass: RoadClass.primary,
  oneway: false,
  weight: 1,
  points: pts,
);

void main() {
  group('tokens', () {
    test('drop stopwords and fold Quito abbreviations', () {
      expect(searchTokens('Av. Diez de Agosto'), ['10', 'agosto']);
      expect(searchTokens('CC El Recreo'), ['centro', 'comercial', 'recreo']);
      expect(searchTokens('Panadería Ñuñoa'), ['panaderia', 'nunoa']);
    });

    test('a stopword-only query still narrows', () {
      expect(queryTokens('la'), ['la']);
      expect(queryTokens('La Y'), ['la', 'y']);
      expect(queryTokens('  '), isEmpty);
    });

    test('prefix distance tolerates typos while typing', () {
      expect(prefixDistance('hornro', 'hornero', 1), 1);
      expect(prefixDistance('pizeria', 'pizzeria', 1), 1);
      expect(prefixDistance('amaz', 'amazonas', 1), 0);
      expect(prefixDistance('cafe', 'cfae', 1), 1); // transposition
      expect(prefixDistance('zzzxq', 'amazonas', 1), 2);
    });
  });

  group('PlaceIndex', () {
    final index = PlaceIndex.build(
      [
        poi(
          'El Hornero República',
          -0.1783,
          -78.4798,
          sub: 'Pizzería, Av. República de El Salvador',
        ),
        poi(
          'El Hornero Quitumbe',
          -0.2992,
          -78.5471,
          sub: 'Pizzería, Av. Llira Ñan',
        ),
        poi('Horno de leña Doña Rosa', -0.21, -78.50, sub: 'Panadería'),
        poi(
          'Farmacia Cruz Azul',
          -0.20,
          -78.49,
          sub: 'Farmacia, Av. 10 de Agosto y Colón',
        ),
        poi(
          'Heladería Pingüino',
          -0.201,
          -78.491,
          sub: 'Heladería, 10 de Agosto y Cristóbal Colón',
        ),
      ],
      priors: [80, 80, 40, 50, 50],
    );

    test('word prefix matches, name before address', () {
      final r = index.search(queryTokens('horn'));
      expect(r.first.place.name, startsWith('El Hornero'));
      expect(r.map((h) => h.place.name), contains('Horno de leña Doña Rosa'));
    });

    test('typo still finds the place', () {
      final r = index.search(queryTokens('hornro quitumbe'));
      expect(r.single.place.name, 'El Hornero Quitumbe');
    });

    test('category in the subtitle is searchable', () {
      final r = index.search(queryTokens('pizzeria'));
      expect(r, hasLength(2));
    });

    test('closest branch first when the rider position is known', () {
      final south = index.search(
        queryTokens('el hornero'),
        near: const LatLng(-0.30, -78.55),
      );
      expect(south.first.place.name, 'El Hornero Quitumbe');
      final north = index.search(
        queryTokens('el hornero'),
        near: const LatLng(-0.178, -78.48),
      );
      expect(north.first.place.name, 'El Hornero República');
    });

    test('a name made only of stopwords is still found', () {
      final i = PlaceIndex.build([
        poi('La Y', -0.1712, -78.4875),
        poi('Yaupi', -0.2, -78.5),
      ]);
      expect(i.search(queryTokens('la y')).single.place.name, 'La Y');
    });

    test('every word must match', () {
      expect(index.search(queryTokens('hornero farmacia')), isEmpty);
    });
  });

  group('street corners', () {
    // Two straight streets crossing at (-0.2, -78.49).
    final roads = RoadNetwork(
      version: 't',
      attribution: 't',
      segments: [
        road(0, 'Avenida 10 de Agosto', const [
          LatLng(-0.21, -78.49),
          LatLng(-0.19, -78.49),
        ]),
        road(1, 'Avenida Cristóbal Colón', const [
          LatLng(-0.20, -78.50),
          LatLng(-0.20, -78.48),
        ]),
      ],
    );

    test('crossing of two named roads', () {
      final c = findIntersection('10 de agosto y colon', roads: roads)!;
      expect(c.kind, PlaceKind.intersection);
      expect(c.name, 'Avenida 10 de Agosto y Avenida Cristóbal Colón');
      expect(
        const Distance().as(
          LengthUnit.Meter,
          c.position,
          const LatLng(-0.2, -78.49),
        ),
        lessThan(5),
      );
    });

    test('not a corner query', () {
      expect(findIntersection('amazonas', roads: roads), isNull);
      expect(findIntersection('10 de agosto y patria', roads: roads), isNull);
    });

    test('falls back to the addresses of nearby businesses', () {
      final pois = PlaceIndex.build([
        poi('A', -0.2000, -78.4900, sub: 'Av. 10 de Agosto N20-10 y Colón'),
        poi('B', -0.2004, -78.4903, sub: '10 de Agosto y Colón esquina'),
        poi('C', -0.3000, -78.5500, sub: 'Av. Colón y 10 de Agosto, Sangolquí'),
      ]);
      final c = findIntersection('diez de agosto y colon', pois: pois)!;
      expect(c.name, 'Diez de Agosto y Colon');
      expect(c.position.latitude, closeTo(-0.2002, 0.001));
    });
  });

  group('buildPoiIndex', () {
    const pois =
        '{"categories":["Pizzería"],"groups":["comida"],'
        '"places":[["El Hornero Bicentenario",0,-14506,-7849151,"avenida de la Prensa N51-20",90]]}';
    const curated =
        '{"places":[{"id":"cur_x","name":"Parqueadero La Magdalena","category":"Parqueadero",'
        '"group":"transporte","lat":-0.2379,"lng":-78.5254,"opened":"2026-11-23","approx":true,'
        '"aliases":["Estacionamiento Magdalena"]}]}';

    test('leaves out a business that repeats a known place', () {
      final index = buildPoiIndex((
        pois:
            '{"categories":["Universidad"],"groups":["educacion"],"places":['
            '["EPN",0,-21020,-7848900,"",80],["EPN",0,-30000,-7855000,"",80]]}',
        curated: null,
        known:
            '{"kinds":[["Universidad","educacion"]],"places":['
            '["Escuela Politécnica Nacional",0,-21000,-7848900,100,"centro de Quito","EPN"]]}',
        now: DateTime(2026, 12, 22),
      ));
      final r = index.search(queryTokens('epn'));
      expect(r.first.place.name, 'Escuela Politécnica Nacional');
      expect(r.first.place.subtitle, 'Universidad, centro de Quito');
      // The other one is kilometres away: not the same place.
      expect(r.map((h) => h.place.position.latitude), [-0.21, -0.3]);
    });

    test('parses the compact asset and the curated openings', () {
      final index = buildPoiIndex((
        pois: pois,
        curated: curated,
        known: null,
        now: DateTime(2026, 11, 19),
      ));
      expect(index.length, 2);
      final h = index.search(queryTokens('hornero')).single.place;
      expect(h.subtitle, 'Pizzería, avenida de la Prensa N51-20');
      expect(h.group, 'comida');
      expect(h.icon, isNotNull);
      final m = index.search(queryTokens('estacionamiento')).single.place;
      expect(m.subtitle, startsWith('Abre el 23/11/2026'));
      expect(m.subtitle, endsWith('ubicación aproximada'));
    });
  });

  test('searchPlaces drops a business duplicating a landmark', () {
    final pois = PlaceIndex.build([
      poi('Quicentro', -0.1762, -78.4797, sub: 'Centro comercial'),
      poi('Quicentro Sur', -0.2853, -78.5431, sub: 'Centro comercial'),
    ]);
    final r = searchPlaces('quicentro', pois: pois);
    expect(r.where((p) => p.name == 'Quicentro'), hasLength(1));
    expect(r.first.kind, PlaceKind.landmark);
    expect(r.map((p) => p.name), contains('Quicentro Sur'));
  });

  test('Place keeps its group through JSON', () {
    final p = poi('X', 0, 0).copyWith();
    final withGroup = Place.tryFromJson({...p.toJson(), 'group': 'salud'})!;
    expect(withGroup.group, 'salud');
    expect(withGroup.kind, PlaceKind.poi);
  });

  group('real Quito dataset', () {
    late PlaceIndex index;
    late RoadNetwork roads;
    setUpAll(() {
      index = buildPoiIndex((
        pois: File('assets/data/places_uio.json').readAsStringSync(),
        curated: File('assets/data/places_curated_uio.json').readAsStringSync(),
        known: File('assets/data/known_uio.json').readAsStringSync(),
        now: DateTime(2026, 11, 19),
      ));
      roads = RoadNetwork.parse(
        File('assets/data/roads_uio.json').readAsStringSync(),
      );
    });

    test('asset is sane', () {
      final j = jsonDecode(
        File('assets/data/places_uio.json').readAsStringSync(),
      ) as Map;
      expect(j['attribution'], contains('Overture'));
      expect(index.length, greaterThan(20000));
    });

    test('finds chains, typos and 2026 openings fast', () {
      final sw = Stopwatch()..start();
      final hornero = index.search(queryTokens('el hornero'), limit: 20);
      final typo = index.search(queryTokens('hornro'));
      final vista = index.search(queryTokens('vista valle'));
      final quitopia = index.search(queryTokens('quitopia'));
      final pizza = index.search(queryTokens('pizz'));
      final a = index.search(queryTokens('a'));
      sw.stop();
      expect(hornero.length, greaterThanOrEqualTo(8));
      expect(typo.first.place.name, contains('Hornero'));
      expect(vista.first.place.name, 'CC Vista Valle');
      expect(quitopia.first.place.subtitle, contains('Nuevo 2026'));
      expect(pizza, isNotEmpty);
      expect(a, isNotEmpty);
      // 6 queries, including the worst case (one letter).
      expect(sw.elapsedMilliseconds, lessThan(1500));
    });

    test('places people name in Quito come first', () {
      const wanted = {
        'quicentro norte': 'Quicentro Shopping',
        'ciudad comercial el recreo': 'Centro Comercial El Recreo',
        'cci': 'Centro Comercial Iñaquito',
        'aeropuerto': 'Aeropuerto de Quito',
        'tumbaco': 'Tumbaco',
        'conocoto': 'Conocoto',
        'sangolqui': 'Sangolquí',
        'calderon': 'Calderón',
        'la bota': 'La Bota',
        'san francisco': 'Plaza San Francisco',
        'plaza de la independencia': 'Plaza Grande',
        'panecillo': 'El Panecillo',
        'mitad del mundo': 'Mitad del Mundo',
        'hospital carlos andrade marin': 'Hospital Carlos Andrade Marín',
        'hospital militar': 'Hospital Militar',
        'epn': 'Escuela Politécnica Nacional',
        'espe': 'Universidad de las Fuerzas Armadas (ESPE)',
        'ups sur': 'Universidad Salesiana, campus Sur',
        'la marin': 'Playón de La Marín',
        'rio coca': 'Terminal Río Coca',
        'mercado central': 'Mercado Central',
      };
      const centre = LatLng(-0.19, -78.49);
      expect({
        for (final q in wanted.keys)
          q: searchPlaces(q, near: centre, pois: index).firstOrNull?.name,
      }, wanted);
    });

    test('the name on the sign comes before an old name', () {
      // The ESPE was the "Escuela Politécnica del Ejército".
      String? first(String q) => searchPlaces(q, pois: index).first.name;
      expect(first('escuela politecnica'), startsWith('Escuela Politécnica N'));
      expect(first('escuela politecnica del ejercito'), contains('(ESPE)'));
    });

    test('says where a neighbourhood is', () {
      final p = searchPlaces('solanda', pois: index).first;
      expect(p.kind, PlaceKind.landmark);
      expect(p.subtitle, 'Sector, sur de Quito');
      expect(p.icon, Icons.location_city_outlined);
    });

    test('corner on the main road network', () {
      final c = findIntersection(
        '10 de agosto y patria',
        roads: roads,
        pois: index,
      );
      expect(c, isNotNull);
      expect(c!.kind, PlaceKind.intersection);
      // Av. 10 de Agosto y Patria, near El Ejido.
      expect(
        const Distance().as(
          LengthUnit.Meter,
          c.position,
          const LatLng(-0.2076, -78.4985),
        ),
        lessThan(400),
      );
    });
  });
}
