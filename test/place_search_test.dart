import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart' show Icons;
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:muevete_uio/data/models/models.dart';
import 'package:muevete_uio/features/map/traffic/road_network.dart';
import 'package:muevete_uio/features/routing/application/place_search.dart';
import 'package:muevete_uio/features/routing/application/places.dart';
import 'package:muevete_uio/features/routing/domain/routing.dart';

import 'fixtures/fixtures.dart';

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

    test('a word too many does not hide the place', () {
      final r = index.search(queryTokens('hornero quitumbe sucursal'));
      expect(r.first.place.name, 'El Hornero Quitumbe');
      // Whoever has every word leaves no room for whoever lacks one.
      final all = index.search(queryTokens('hornero quitumbe'));
      expect(all.single.place.name, 'El Hornero Quitumbe');
    });

    test('nothing in common finds nothing', () {
      expect(index.search(queryTokens('zapateria quitasueño')), isEmpty);
    });

    test('a word that starts the kind counts less than the name', () {
      final index = PlaceIndex.build(
        [
          poi('Urbanización Plaza del Sol', -0.20, -78.49),
          poi('Edificio Urban Plaza', -0.21, -78.48),
          poi('Conjunto Plaza Norte', -0.10, -78.47),
        ],
        kinds: const ['Urbanización', 'Edificio', 'Urbanización'],
      );
      // "Edificio", not said, does not push it down either.
      expect(
        index.search(queryTokens('urban plaza')).first.place.name,
        'Edificio Urban Plaza',
      );
      expect(
        index.search(queryTokens('urbanizacion plaza')).first.place.name,
        'Urbanización Plaza del Sol',
      );
    });

    test('says bulevar, boulevard or blvd', () {
      final index = PlaceIndex.build([
        poi('Bulevar de las Naciones Unidas', -0.176, -78.48),
        poi('Naciones', -0.18, -78.48),
      ]);
      for (final said in ['bulevar', 'boulevard', 'blvd']) {
        expect(
          index.search(queryTokens('$said naciones')).first.place.name,
          startsWith('Bulevar'),
          reason: said,
        );
      }
    });

    test('a business near a place named after it', () {
      final i = PlaceIndex.build(
        [
          Place(
            name: 'El Condado Shopping',
            subtitle: 'Centro comercial, norte de Quito',
            position: const LatLng(-0.1030, -78.4900),
            kind: PlaceKind.landmark,
          ),
          poi('Ferretería Clavito', -0.1085, -78.4925),
          poi('Ferretería Clavito', -0.2900, -78.5400),
          poi('Clavito Condado', -0.2000, -78.5000),
        ],
        priors: [90, 50, 50, 50],
      );
      final r = i.search(queryTokens('clavito condado'));
      // The one called so goes first, wherever it is; then the one nearby.
      expect(r.first.place.name, 'Clavito Condado');
      expect(r[1].place.position.latitude, closeTo(-0.1085, 1e-6));
      expect(r, hasLength(2));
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
      expect(c.name, '10 de Agosto y Cristóbal Colón');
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

  group('a kind of place', () {
    const here = LatLng(-0.2000, -78.4900);
    // Every pharmacy some 500 m further than the one before.
    final places = [
      for (var i = 0; i < 6; i++)
        poi('Botica $i', -0.2010 - i * 0.005, -78.4900, sub: 'Farmacia'),
      poi('Farmacia del Valle', -0.3000, -78.4500, sub: 'Farmacia'),
      poi('Parqueadero de la Farmacia', -0.2001, -78.4900, sub: 'Parqueadero'),
      const Place(
        name: 'Botica de Siempre',
        subtitle: 'Farmacia, centro de Quito',
        position: LatLng(-0.2100, -78.4900),
        kind: PlaceKind.landmark,
      ),
    ];
    final index = PlaceIndex.build(
      places,
      kinds: [for (final p in places) p.subtitle!.split(',').first],
    );
    List<String> found(String q) => [
      for (final h in index.search(queryTokens(q), near: here, limit: 4))
        h.place.name,
    ];

    test('is the nearest one, in the singular or the plural', () {
      for (final q in ['farmacia', 'farmacias', 'Farmácia']) {
        expect(found(q).take(2), ['Botica 0', 'Botica de Siempre'], reason: q);
        expect(found(q), isNot(contains('Farmacia del Valle')));
      }
    });

    test('has more than one word', () {
      // "ATM" and "cajero automático" are nobody's name: any bank will do.
      final banks = PlaceIndex.build(
        [
          for (var i = 0; i < 6; i++)
            poi('Ahorros $i', -0.2010 - i * 0.05, -78.4900, sub: 'Banco'),
          poi('Parque Aromático', -0.2005, -78.4900, sub: 'Parque'),
        ],
        kinds: [for (var i = 0; i < 6; i++) 'Banco', 'Parque'],
      );
      for (final q in ['cajero automático', 'Cajeros', 'atm']) {
        final hits = banks.search(queryTokens(q), near: here, limit: 6);
        // One after another, also where all are far.
        expect(hits.map((h) => h.place.name).take(6), [
          for (var i = 0; i < 6; i++) 'Ahorros $i',
        ], reason: q);
      }
    });

    test('of a stop is its bus: "metro" is the nearest station', () {
      final network = TransitNetwork.parse(
        File('assets/data/transit_uio.json').readAsStringSync(),
      );
      for (final (query, mode, name) in [
        ('metro', TransitMode.metro, 'El Ejido'),
        ('estación del metro', TransitMode.metro, 'El Ejido'),
        ('trole', TransitMode.trolebus, 'El Ejido'),
        ('ecovía', TransitMode.ecovia, 'De las Universidades'),
      ]) {
        final first = searchPlaces(
          query,
          network: network,
          near: const LatLng(-0.2105, -78.4891),
        ).first;
        expect((first.name, first.modes.contains(mode)), (name, true));
      }
      // Also before a landmark that carries the words in its name, far away.
      final landmark = PlaceIndex.build([
        poi('Metro estación Quitumbe', -0.2963, -78.5570, sub: 'Referencia'),
      ]);
      expect(
        searchPlaces(
          'estación del metro',
          network: network,
          pois: landmark,
          near: const LatLng(-0.2105, -78.4891),
        ).first.name,
        'El Ejido',
      );
    });

    test('a name is still a name, however far', () {
      expect(found('farmacia del valle').first, 'Farmacia del Valle');
    });

    test('the one the rider saved goes before any other', () {
      final mine = Place(
        name: 'Farmacia',
        position: const LatLng(-0.3300, -78.4500),
        kind: PlaceKind.saved,
      );
      final all = searchPlaces(
        'farmacia',
        network: miniNetwork(),
        saved: [mine],
        pois: index,
        near: here,
      );
      expect(all.first, same(mine));
    });
  });

  group('corners on the streets themselves', () {
    late final StreetGraph streets;
    setUpAll(() {
      streets = StreetGraph.parse(
        File('assets/data/walk_uio.bin').readAsBytesSync(),
      );
    });

    test('the famous ones, exact and with their accents', () {
      // The first is where the trolebús stops at La Colón.
      for (final (query, name, lat, lng) in [
        (
          '10 de agosto y colon',
          '10 de Agosto y Cristóbal Colón',
          -.1981,
          -78.4960,
        ),
        (
          'amazonas y naciones unidas',
          'Río Amazonas y Naciones Unidas',
          -.1764,
          -78.4853,
        ),
      ]) {
        final c = findIntersection(query, streets: streets)!;
        expect(c.name, name);
        expect(c.subtitle, 'Intersección');
        expect(
          const Distance()(c.position, LatLng(lat, lng)),
          lessThan(150),
          reason: '$query: ${c.position}',
        );
      }
    });

    test('two streets that never meet have none', () {
      expect(
        findIntersection('moran valverde y naciones unidas', streets: streets),
        isNull,
      );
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
        lists: (
          pois:
              '{"categories":["Universidad"],"groups":["educacion"],"places":['
              '["EPN",0,-21020,-7848900,"",80],["EPN",0,-30000,-7855000,"",80]]}',
          curated: null,
          known:
              '{"kinds":[["Universidad","educacion"]],"places":['
              '["Escuela Politécnica Nacional",0,-21000,-7848900,100,"centro de Quito","EPN"]]}',
          sites: null,
        ),
        now: DateTime(2026, 12, 22),
      ));
      final r = index.search(queryTokens('epn'));
      expect(r.first.place.name, 'Escuela Politécnica Nacional');
      expect(r.first.place.subtitle, 'Universidad, centro de Quito');
      // The other one is kilometres away: not the same place.
      expect(r.map((h) => h.place.position.latitude), [-0.21, -0.3]);
    });

    test('buildings: once each, by their initials and in two words', () {
      final index = buildPoiIndex((
        lists: (
          pois:
              '{"categories":["Oficina","Ferretería"],"groups":["servicios","compras"],"places":['
              '["Edificio Los Capulíes",0,-18000,-7848000,"",60],'
              '["MegaClavo",1,-19000,-7849000,"Av. Colón",60]]}',
          curated: null,
          known: null,
          sites:
              '{"kinds":[["Edificio","servicios"],["Oficina pública","gobierno"]],"places":['
              '["Los Capulíes",0,-18010,-7848010,48,"Av. de los Shyris"],'
              '["Instituto Nacional de Meteorología",1,-17000,-7848500,46,"","Inamhi"]]}',
        ),
        now: DateTime(2026, 12),
      ));
      Place first(String q) => index.search(queryTokens(q)).first.place;
      final one = index.search(queryTokens('edificio los capulies'));
      expect(one.single.place.subtitle, 'Edificio, Av. de los Shyris');
      expect(first('inamhi').name, 'Instituto Nacional de Meteorología');
      expect(first('INM').name, 'Instituto Nacional de Meteorología');
      expect(first('inamhi').subtitle, 'Oficina pública');
      expect(first('mega clavo').name, 'MegaClavo');
    });

    test('parses the compact asset and the curated openings', () {
      final index = buildPoiIndex((
        lists: (pois: pois, curated: curated, known: null, sites: null),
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
        lists: (
          pois: File('assets/data/places_uio.json').readAsStringSync(),
          curated: File('assets/data/places_curated_uio.json')
              .readAsStringSync(),
          known: File('assets/data/known_uio.json').readAsStringSync(),
          sites: File('assets/data/sites_uio.json').readAsStringSync(),
        ),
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
        'la y': 'La Y',
        'calle la ronda': 'La Ronda',
        'toctiuco': 'Toctiuco',
        'pisuli': 'Pisulí',
        'la colmena': 'La Colmena',
        'la lucha de los pobres': 'Lucha de los Pobres',
        'carcelen bajo': 'Carcelén Bajo',
        'quitumbe': 'Quitumbe',
      };
      const centre = LatLng(-0.19, -78.49);
      expect({
        for (final q in wanted.keys)
          q: searchPlaces(q, near: centre, pois: index).firstOrNull?.name,
      }, wanted);
    });

    test('of two neighbourhoods called the same, the one with buses', () {
      // Each name is also a hamlet in Calacalí, Lloa or the valleys.
      const wanted = {
        'la magdalena': LatLng(-0.244, -78.526),
        'san blas': LatLng(-0.219, -78.506),
        'rumipamba': LatLng(-0.181, -78.497),
        'san juan': LatLng(-0.216, -78.511),
        'santa clara': LatLng(-0.201, -78.500),
      };
      for (final MapEntry(:key, :value) in wanted.entries) {
        final found = searchPlaces(key, pois: index).first;
        final off = const Distance().as(
          LengthUnit.Kilometer,
          found.position,
          value,
        );
        expect(off, lessThan(1.5), reason: '$key: ${found.position}');
      }
    });

    test('concrete places, as people write them', () {
      const wanted = {
        'centro comercial atahualpa': 'Centro Comercial Atahualpa',
        'cc atahualpa': 'Centro Comercial Atahualpa',
        'placita de kirk': 'La Placita de Kirk',
        'edificio cuarzo': 'Edificio Cuarzo',
        'torre 1492': 'Torre 1492',
        'colegio mejia': 'Colegio Mejía',
        'cne': 'CNE - Consejo Nacional Electoral',
        'cancilleria': 'Cancillería',
        'prefectura': 'Prefectura de Pichincha',
        'teatro nacional': 'Casa de la Cultura Ecuatoriana',
        'el ciclista': 'Redondel del Ciclista',
        'universidad amawtay wasi': 'Universidad Amawtay Wasi',
        'uiniaw': 'Universidad Amawtay Wasi',
        'sendero escondido': 'Parque El Sendero Escondido',
        'administracion zonal quitumbe': 'Administración Zonal Quitumbe',
        'mercado mayorista': 'Mercado Mayorista',
        'banco central': 'Banco Central del Ecuador',
        'solca': 'Hospital de Solca',
        'aeropuerto viejo': 'Parque Bicentenario',
      };
      const centre = LatLng(-0.19, -78.49);
      expect({
        for (final q in wanted.keys)
          q: searchPlaces(q, near: centre, pois: index).firstOrNull?.name,
      }, wanted);
    });

    test('La Y is where 10 de Agosto, América and La Prensa meet', () {
      final p = searchPlaces('la y', pois: index).first;
      expect(p.subtitle, 'Sector, norte de Quito');
      expect(p.position.latitude, closeTo(-0.1675, 0.003));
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
