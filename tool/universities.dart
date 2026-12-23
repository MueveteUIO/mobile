// How far one gets by bus from each university of Quito, for the site. Run it
// with `tool/universities`: it goes through `flutter test` because the app's
// code needs Flutter.

import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:muevete_uio/data/models/models.dart';
import 'package:muevete_uio/features/routing/application/reach_map.dart';
import 'package:muevete_uio/features/routing/domain/routing.dart';

/// Going home from class on an ordinary day, with the fares of 2027.
final _leaving = DateTime(2027, 1, 12, 17);

typedef _Campus = (String, String, String, double, double);

/// The campuses, where OpenStreetMap has them. The Internacional del Ecuador
/// is missing: no line we know stops within 600 metres of it, so the answer
/// would say more about our map than about its students.
const List<_Campus> _universities = [
  ('epn', 'Escuela Politécnica Nacional', 'EPN', -.21047, -78.48927),
  ('puce', 'Universidad Católica', 'PUCE', -.20986, -78.49131),
  ('central', 'Universidad Central', 'UCE', -.20005, -78.50614),
  ('salesiana', 'Salesiana, campus El Girón', 'UPS', -.20819, -78.48789),
  ('salesiana-sur', 'Salesiana, campus Sur', 'UPS Sur', -.28239, -78.55042),
  ('udla-granados', 'UDLA, campus Granados', 'UDLA', -.16760, -78.47271),
  ('udla-park', 'UDLA, campus Park', 'UDLA Park', -.16220, -78.45599),
  ('san-francisco', 'San Francisco de Quito', 'USFQ', -.19686, -78.43575),
  ('espe', 'Fuerzas Armadas, Sangolquí', 'ESPE', -.31537, -78.44508),
  ('ute', 'Universidad UTE', 'UTE', -.17964, -78.50647),
  ('hemisferios', 'De los Hemisferios', 'UHE', -.17686, -78.50396),
  ('sek', 'Internacional SEK', 'UISEK', -.09105, -78.48419),
  ('indoamerica', 'Tecnológica Indoamérica', 'UTI', -.12033, -78.49846),
  ('andina', 'Andina Simón Bolívar', 'UASB', -.21146, -78.48736),
];

/// Where people look for a room, from north to south and then the valleys.
const _neighbourhoods = [
  ('Carapungo', -.09836, -78.45312),
  ('Calderón', -.10337, -78.42376),
  ('Carcelén', -.08338, -78.46680),
  ('Ponciano', -.10297, -78.47937),
  ('El Condado', -.10496, -78.50001),
  ('Cotocollao', -.11475, -78.49774),
  ('La Ofelia', -.11827, -78.48537),
  ('Comité del Pueblo', -.12180, -78.46630),
  ('San Carlos', -.12544, -78.49586),
  ('La Kennedy', -.13914, -78.47815),
  ('San Isidro del Inca', -.14811, -78.46390),
  ('El Bosque', -.16027, -78.49818),
  ('Jipijapa', -.16478, -78.48060),
  ('Iñaquito', -.16943, -78.48173),
  ('El Batán', -.17884, -78.47529),
  ('Rumipamba', -.18163, -78.49219),
  ('Bellavista', -.18831, -78.47409),
  ('Las Casas', -.19023, -78.50660),
  ('González Suárez', -.19776, -78.47925),
  ('Miraflores', -.20187, -78.51044),
  ('La Mariscal', -.20416, -78.49121),
  ('La Floresta', -.20915, -78.48514),
  ('San Juan', -.21320, -78.51229),
  ('La Vicentina', -.21765, -78.48834),
  ('Centro Histórico', -.22365, -78.51559),
  ('Itchimbía', -.22437, -78.49756),
  ('La Tola', -.22523, -78.50652),
  ('Puengasí', -.24129, -78.49007),
  ('La Magdalena', -.24171, -78.52721),
  ('Chimbacalle', -.24233, -78.51233),
  ('Villaflora', -.24569, -78.52140),
  ('La Ferroviaria', -.25747, -78.51514),
  ('San Bartolo', -.25899, -78.53423),
  ('La Mena', -.26339, -78.55531),
  ('Solanda', -.26872, -78.53941),
  ('Chillogallo', -.27595, -78.55397),
  ('Argelia', -.28004, -78.52398),
  ('Quitumbe', -.29439, -78.55572),
  ('La Ecuatoriana', -.30794, -78.56821),
  ('Guamaní', -.32894, -78.55960),
  ('Nayón', -.15702, -78.43939),
  ('Cumbayá', -.20117, -78.42936),
  ('Tumbaco', -.21225, -78.40450),
  ('La Armenia', -.27521, -78.45777),
  ('Conocoto', -.29203, -78.47780),
  ('San Rafael', -.30941, -78.45577),
  ('Sangolquí', -.32888, -78.44835),
  ('Pomasqui', -.04780, -78.46002),
  ('San Antonio de Pichincha', -.00850, -78.44770),
];

void main() {
  test('universities', () async {
    // Fifty trips each: as many universities at once as the computer takes.
    const workers = 5;
    final parts = await Future.wait([
      for (var w = 0; w < workers; w++)
        Isolate.run(() => _reach(w, step: workers)),
    ]);
    final network = jsonDecode(
      File('assets/data/transit_uio.json').readAsStringSync(),
    ) as Map<String, dynamic>;
    File(Platform.environment['OUT']!).writeAsStringSync(
      '${jsonEncode({
        'network': (network['meta'] as Map)['version'],
        'leaving': _leaving.toIso8601String(),
        'universities': [for (var i = 0; i < _universities.length; i++) parts[i % workers][i ~/ workers]],
      })}\n',
    );
  }, timeout: const Timeout(Duration(minutes: 5)));
}

/// One of every [step] universities, from the one at [first].
List<Map<String, Object>> _reach(int first, {required int step}) {
  final streets = StreetGraph.parse(
    File('assets/data/walk_uio.bin').readAsBytesSync(),
  );
  final graph = NetworkGraph.build(
    TransitNetwork.parse(
      File('assets/data/transit_uio.json').readAsStringSync(),
    ),
    config: const RoutingConfig(),
    streets: streets,
  );
  final planner = RaptorRoutePlanner(graph);
  return [
    for (var i = first; i < _universities.length; i += step)
      _from(_universities[i], graph, streets, planner),
  ];
}

Map<String, Object> _from(
  _Campus campus,
  NetworkGraph graph,
  StreetGraph streets,
  RaptorRoutePlanner planner,
) {
  final (id, name, short, lat, lng) = campus;
  final from = LatLng(lat, lng);
  final field = spread(
    reachStarts(
      graph,
      from: from,
      departAt: _leaving,
      limit: ReachMap.steps.last,
    ),
    streets: streets,
    limit: ReachMap.steps.last.inSeconds.toDouble(),
    pace: graph.config.walkPace,
    detour: graph.config.walkDetourFactor,
  );
  return {
    'id': id,
    'name': name,
    'short': short,
    'at': _point(from),
    'reach': [
      for (final step in ReachMap.steps)
        {
          'minutes': step.inMinutes,
          'areas': [
            for (final a in field.within(step))
              [
                for (final ring in [a.edge, ...a.holes])
                  [for (final p in ring) _point(p)],
              ],
          ],
        },
    ],
    'neighbourhoods': [
      for (final (name, lat, lng) in _neighbourhoods)
        _to(name, LatLng(lat, lng), from, planner),
    ],
  };
}

/// The quickest way to a neighbourhood, and the cheapest when it is another.
Map<String, Object> _to(
  String name,
  LatLng to,
  LatLng from,
  RaptorRoutePlanner planner,
) {
  final options = planner.planSync(
    origin: from,
    destination: to,
    departAt: _leaving,
  );
  final fastest = options.first;
  final cheapest = options.reduce((a, b) => a.cost - b.cost > .005 ? b : a);
  return {
    'name': name,
    'at': _point(to),
    'fastest': _way(fastest),
    if (fastest.cost - cheapest.cost > .005) 'cheapest': _way(cheapest),
  };
}

Map<String, Object> _way(Itinerary i) => {
  'minutes': (i.duration.inSeconds / 60).round(),
  'fare': (i.cost * 100).round() / 100,
  'lines': [for (final l in i.lines) l.id],
};

/// To ten metres: a drawing of the city shows no more.
List<double> _point(LatLng p) => [
  for (final d in [p.latitude, p.longitude]) (d * 1e4).round() / 1e4,
];
