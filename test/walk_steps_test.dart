import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:muevete_uio/features/routing/application/walk_words.dart';
import 'package:muevete_uio/features/routing/domain/routing.dart';

import 'fixtures/streets.dart';

/// From one spot to another, both [north] and [east] steps from the origin.
WalkPiece _piece(
  (num, num) from,
  (num, num) to, {
  String? street,
  StreetKind kind = StreetKind.street,
  double rise = 0,
  bool footbridge = false,
  bool crossing = false,
  bool choice = true,
  String? landmark,
}) => WalkPiece(
  [spot(from.$1, from.$2), spot(to.$1, to.$2)],
  street: street,
  kind: kind,
  rise: rise,
  footbridge: footbridge,
  crossing: crossing,
  choice: choice,
  landmark: landmark,
);

List<String> _words(List<WalkPiece> pieces) => [
  for (final step in walkSteps(pieces)) walkWords(step),
];

/// Metres climbed where the ground goes up and down by [rises].
double _climb(List<double> rises) => climbOf([
  for (final (i, rise) in rises.indexed)
    _piece((i * 20, 0), (i * 20 + 20, 0), rise: rise),
]);

void main() {
  group('climb', () {
    test('ups and downs of a flat street are not a hill', () {
      expect(_climb([4, -3, 5, -6, 7, -5, 4, -4]), 0);
      expect(_climb([]), 0);
    });

    test('a hill counts whole, also in small pieces', () {
      expect(_climb([3, 3, 3, 3, 3, 3]), closeTo(18, .01));
      expect(_climb([-8, 3, 4, -2, 6, 5]), closeTo(16, .01));
    });

    test('a dip on the way up is not climbed twice', () {
      expect(_climb([12, -6, 6, 10]), closeTo(22, .01));
    });

    test('two hills count both, going down counts nothing', () {
      expect(_climb([20, -15, 18]), closeTo(38, .01));
      expect(_climb([-30, -12]), 0);
    });
  });

  group('corners', () {
    test('a turn is told by the street it goes into', () {
      final steps = walkSteps([
        _piece((0, 0), (200, 0), street: 'Toledo'),
        _piece((200, 0), (200, 300), street: 'Av. Colón'),
        _piece((200, 300), (500, 300), street: 'Pasaje Espejo'),
      ]);
      expect(steps.map(walkWords), [
        'Ve por Toledo hacia el norte',
        'Gira a la derecha en la Av. Colón',
        'Gira a la izquierda en el pasaje Espejo',
      ]);
      expect(steps[1].along, closeTo(222, 2));
      expect(steps[1].meters, closeTo(334, 2));
      expect(steps.last.along + steps.last.meters, closeTo(890, 5));
    });

    test('the pieces of one street are one step', () {
      expect(
        _words([
          _piece((0, 0), (0, 100), street: 'Toledo'),
          _piece((0, 100), (0, 200), street: 'Toledo'),
          _piece((0, 200), (10, 300), street: 'Toledo'),
        ]),
        ['Ve por Toledo hacia el este'],
      );
    });

    test('one street written in two ways is one step', () {
      expect(
        _words([
          _piece((0, 0), (0, 300), street: 'Ladrón de Guevara'),
          _piece((0, 300), (0, 600), street: 'Av. Ladrón de Guevara'),
          _piece((0, 600), (300, 600), street: 'Calle E15b'),
          _piece((300, 600), (600, 600), street: 'Calle E15B'),
        ]),
        [
          'Ve por Ladrón de Guevara hacia el este',
          'Gira a la izquierda en la calle E15b',
        ],
      );
    });

    test('a corner without a name joins two streets', () {
      expect(
        _words([
          _piece((0, 0), (200, 0), street: 'Toledo'),
          _piece((200, 0), (210, 10)),
          _piece((210, 10), (210, 300), street: 'Madrid'),
        ]),
        ['Ve por Toledo hacia el norte', 'Gira a la derecha en Madrid'],
      );
    });

    test('crossing an avenue is not walking along it', () {
      expect(
        _words([
          _piece((0, 0), (200, 0), street: 'Toledo'),
          _piece((200, 0), (212, 0), street: 'Av. Colón'),
          _piece((212, 0), (400, 0), street: 'Toledo'),
        ]),
        ['Ve por Toledo hacia el norte'],
      );
    });

    test('a street that bends says so only where there is a choice', () {
      List<WalkPiece> bend({required bool choice}) => [
        _piece((0, 0), (200, 0), street: 'Toledo'),
        _piece((200, 0), (200, 200), street: 'Toledo', choice: choice),
      ];
      expect(_words(bend(choice: true)), [
        'Ve por Toledo hacia el norte',
        'Gira a la derecha y sigue por Toledo',
      ]);
      expect(_words(bend(choice: false)), ['Ve por Toledo hacia el norte']);
    });

    test('going to the other sidewalk is not turning', () {
      expect(
        _words([
          _piece((0, 0), (200, 0), street: 'Av. Patria'),
          _piece((200, 0), (200, 28), street: 'Av. Patria'),
          _piece((200, 28), (400, 28), street: 'Av. Patria'),
        ]),
        ['Ve por la Av. Patria hacia el norte'],
      );
    });

    test('a street with a new name is news only when it lasts', () {
      List<String> then(int to) => _words([
        _piece((0, 0), (200, 0), street: 'Av. Patria'),
        _piece((200, 0), (to, 0), street: 'Queseras del Medio'),
      ]);
      expect(then(260), ['Ve por la Av. Patria hacia el norte']);
      expect(then(500), [
        'Ve por la Av. Patria hacia el norte',
        'Sigue recto por Queseras del Medio',
      ]);
    });

    test('nothing to tell along a line without streets', () {
      expect(walkSteps(const []), isEmpty);
      expect(_words([_piece((0, 0), (300, 0))]), isEmpty);
    });
  });

  group('landmarks', () {
    /// North along Toledo, and to the right at the end of it.
    List<String?> at(List<String?> corners) => [
      for (final step in walkSteps([
        for (final (i, words) in corners.indexed)
          i < corners.length - 1
              ? _piece(
                  (i * 90, 0),
                  (i * 90 + 90, 0),
                  street: 'Toledo',
                  landmark: words,
                )
              : _piece(
                  (i * 90, 0),
                  (i * 90, 200),
                  street: 'Pasaje Espejo',
                  landmark: words,
                ),
      ]))
        besideWords(step),
    ];

    test('a turn is known by what is at its corner', () {
      expect(at([null, null, 'la iglesia San Blas']), [
        null,
        'junto a la iglesia San Blas',
      ]);
      expect(at([null, 'la UPC', 'el mercado']), [null, 'junto al mercado']);
      expect(at([null, 'la UPC', null]), [null, null], reason: 'a block away');
    });

    test('not by what is passed on the way there', () {
      expect(at([null, 'el parque', 'el parque']), [null, null]);
      expect(at(['el parque', null, 'el parque']), [null, null]);
    });

    test('what was before the last turn does not matter', () {
      final steps = walkSteps([
        _piece((0, 0), (90, 0), street: 'Toledo'),
        _piece((90, 0), (180, 0), street: 'Toledo', landmark: 'el parque'),
        _piece((180, 0), (180, 200), street: 'Av. Colón'),
        _piece((180, 200), (300, 200), street: 'Lugo', landmark: 'el parque'),
      ]);
      expect(steps.map(cornerWords), [
        'Ve por Toledo hacia el norte',
        'Gira a la derecha en la Av. Colón',
        'Gira a la izquierda en Lugo, junto al parque',
      ]);
    });
  });

  group('words', () {
    test('steps, footbridges and the far side of an avenue', () {
      expect(
        _words([
          _piece((0, 0), (200, 0), street: 'Oriente'),
          _piece(
            (200, 0),
            (200, 60),
            kind: StreetKind.steps,
            rise: 18,
            street: 'Oriente',
          ),
          _piece((200, 60), (400, 60), street: 'Valparaíso'),
          _piece((400, 60), (400, 100), footbridge: true),
          _piece((400, 100), (600, 100), street: 'Oriente'),
          _piece((600, 100), (630, 100), crossing: true),
        ]),
        [
          'Ve por Oriente hacia el norte',
          'Sube las gradas a la derecha',
          'Gira a la izquierda en Valparaíso',
          'Cruza el puente peatonal a la derecha',
          'Gira a la izquierda en Oriente',
          'Cruza la calle',
        ],
      );
    });

    test('three steps at a door are not worth a word', () {
      expect(
        _words([
          _piece((0, 0), (200, 0), street: 'Oriente'),
          _piece((200, 0), (205, 0), kind: StreetKind.steps, rise: .6),
          _piece((205, 0), (400, 0), street: 'Oriente'),
        ]),
        ['Ve por Oriente hacia el norte'],
      );
    });

    test('a slope says where to start better than the north', () {
      List<String> up(double rise) =>
          _words([_piece((0, 0), (0, -150), street: 'Oriente', rise: rise)]);
      expect(up(12), ['Ve por Oriente cuesta arriba']);
      expect(up(-12), ['Ve por Oriente cuesta abajo']);
      expect(up(2), ['Ve por Oriente hacia el oeste']);
    });

    test('streets are named as inside a sentence', () {
      expect(
        [
          'Toledo',
          'Av. Colón',
          'Calle Larga',
          'Pasaje Espejo',
          'De los Cipreses',
          'Del Establo',
          '9 de Octubre',
          'N44C Leonardo Tejada',
          'Plaza Foch',
          'Delfín Treviño',
          'Oeste',
        ].map(streetWords),
        [
          'Toledo',
          'la Av. Colón',
          'la calle Larga',
          'el pasaje Espejo',
          'la calle De los Cipreses',
          'la calle Del Establo',
          'la calle 9 de Octubre',
          'la calle N44C Leonardo Tejada',
          'la plaza Foch',
          'Delfín Treviño',
          'Oeste',
        ],
      );
    });
  });

  test('a walk through the streets knows what they are called', () {
    final graph = streets(
      [
        (north: 0, east: 0, height: 2800),
        (north: 0, east: 200, height: 2800),
        (north: 200, east: 200, height: 2800),
        (north: 0, east: 400, height: 2800),
        (north: 240, east: 200, height: 2800),
      ],
      [
        (a: 0, b: 1, kind: StreetKind.street),
        (a: 1, b: 2, kind: StreetKind.street),
        (a: 1, b: 3, kind: StreetKind.street),
        (a: 2, b: 4, kind: StreetKind.street),
      ],
      names: {0: 'Toledo', 1: 'Av. Colón', 2: 'Toledo'},
      landmarks: {1: 'el mercado', 2: 'la UPC'},
      footbridges: {3},
    );
    final walk = StreetWalks(graph).from(spot(0, 0), reach: 1000);
    final steps = walkSteps(walk.pieces(spot(240, 200)));
    expect(steps.map(cornerWords), [
      'Ve por Toledo hacia el este',
      'Gira a la izquierda en la Av. Colón, junto al mercado',
      'Cruza el puente peatonal',
    ]);
    expect(
      lineOf(walk.pieces(spot(240, 200))),
      walk.path(spot(240, 200)),
      reason: 'the steps are measured along the line that is drawn',
    );
    // There and back along the same streets.
    final back = StreetWalks(graph).from(spot(240, 200), reach: 1000);
    expect(walkSteps(back.pieces(const LatLng(-.2, -78.5))).map(cornerWords), [
      'Cruza el puente peatonal',
      'Sigue recto por la Av. Colón',
      'Gira a la derecha en Toledo, junto al mercado',
    ]);
  });
}
