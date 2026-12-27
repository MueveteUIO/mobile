import 'package:flutter/material.dart';

import '../domain/walk_steps.dart';

/// What to do at [step]: "Gira a la derecha en la Av. Colón".
String walkWords(WalkStep step) {
  final street = step.street == null ? null : streetWords(step.street!);
  final side = switch (step.turn) {
    WalkTurn.left => ' a la izquierda',
    WalkTurn.right => ' a la derecha',
    WalkTurn.start || WalkTurn.straight => '',
  };
  return switch (step.way) {
    WalkWay.crossing => 'Cruza la calle',
    WalkWay.footbridge => 'Cruza el puente peatonal$side',
    WalkWay.steps when step.rise >= 1 => 'Sube las gradas$side',
    WalkWay.steps when step.rise <= -1 => 'Baja las gradas$side',
    WalkWay.steps => 'Toma las gradas$side',
    WalkWay.street => switch (step.turn) {
      WalkTurn.start =>
        'Ve${street == null ? '' : ' por $street'} ${_towards(step)}',
      WalkTurn.straight => 'Sigue recto${street == null ? '' : ' por $street'}',
      WalkTurn.left || WalkTurn.right =>
        'Gira$side${switch (street) {
          null => '',
          _ when step.goesOn => ' y sigue por $street',
          _ => ' en $street',
        }}',
    },
  };
}

/// How to know the corner of [step]: "junto a la iglesia San Blas"; null when
/// there is nothing to go by.
String? besideWords(WalkStep step) => switch (step.landmark) {
  null => null,
  final place when place.startsWith('el ') => 'junto al ${place.substring(3)}',
  final place => 'junto a $place',
};

/// [walkWords] and [besideWords] in one sentence.
String cornerWords(WalkStep step) =>
    [walkWords(step), ?besideWords(step)].join(', ');

/// Drawn next to [walkWords].
IconData walkIcon(WalkStep step) => switch ((step.way, step.turn)) {
  (WalkWay.steps, _) => Icons.stairs,
  (_, WalkTurn.left) => Icons.turn_left,
  (_, WalkTurn.right) => Icons.turn_right,
  (_, WalkTurn.start || WalkTurn.straight) => Icons.straight,
};

/// Which way to start walking. Uphill or downhill anybody can see it; on the
/// flat, the city runs from south to north.
String _towards(WalkStep step) {
  final slope = step.rise / step.meters;
  if (step.meters <= 300 && step.rise.abs() >= 4 && slope.abs() >= .04) {
    return slope > 0 ? 'cuesta arriba' : 'cuesta abajo';
  }
  const ways = ['norte', 'este', 'sur', 'oeste'];
  return 'hacia el ${ways[(step.heading / 90).round() % 4]}';
}

/// The name of a street inside a sentence: "la Av. Colón", "el pasaje
/// Espejo", "la calle De los Cipreses", "Toledo".
String streetWords(String name) {
  final space = name.indexOf(' ');
  final first = space < 0 ? name : name.substring(0, space);
  final rest = name.substring(first.length);
  return switch (first) {
    'Av.' => 'la $name',
    'Calle' ||
    'Vía' ||
    'Autopista' ||
    'Panamericana' ||
    'Carretera' ||
    'Entrada' ||
    'Escalinata' ||
    'Plaza' ||
    'Plazoleta' ||
    'Ruta' => 'la ${first.toLowerCase()}$rest',
    'Pasaje' ||
    'Camino' ||
    'Sendero' ||
    'Puente' ||
    'Paseo' ||
    'Bulevar' ||
    'Callejón' ||
    'Redondel' ||
    'Ingreso' ||
    'Parque' => 'el ${first.toLowerCase()}$rest',
    _ when _needsCalle.hasMatch(name) => 'la calle $name',
    _ => name,
  };
}

/// "De los Cipreses", "9 de Octubre", "N44C Leonardo Tejada".
final _needsCalle = RegExp(r'^(?:Del? |\d|(?:Oe|[NSE])\d)');
