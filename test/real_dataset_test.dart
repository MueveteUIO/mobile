import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:movilidad_uio/data/providers.dart';
import 'package:movilidad_uio/features/routing/domain/routing.dart';

/// Integration test: the real Quito dataset must parse and solve the
/// reference trip CC El Recreo -> EPN (docs/ARCHITECTURE.md).
void main() {
  late TransitNetwork network;
  late RaptorRoutePlanner planner;

  setUpAll(() {
    final raw = File('assets/data/transit_uio.json').readAsStringSync();
    network = TransitNetwork.parse(raw);
    planner = RaptorRoutePlanner.fromNetwork(network);
  });

  test('dataset is consistent', () {
    expect(network.stops.length, greaterThan(100));
    expect(network.lines.length, greaterThan(10));
    final stopIds = network.stops.map((s) => s.id).toSet();
    for (final line in network.lines) {
      for (final id in line.stopIds) {
        expect(stopIds, contains(id), reason: 'line ${line.id} -> $id');
      }
    }
  });

  test('buses show the company riders know, never a bare route number', () {
    final byId = {for (final l in network.lines) l.id: l};
    expect(byId['bus_guadalajara_pueblo_blanco']!.badgeLabel, 'Guadalajara');
    expect(
      byId['bus_guadalajara_pueblo_blanco']!.displayName,
      'Guadalajara · Pueblo Blanco – Asamblea',
    );
    expect(byId['bus_catar_carcelen_marin']!.badgeLabel, 'CATAR Marín');
    expect(byId['metro_l1']!.badgeLabel, 'L1');

    final badges = <String>{};
    for (final l in network.lines) {
      expect(l.popularName, isNotNull, reason: l.id);
      expect(l.sign, isNotNull, reason: l.id);
      if (l.mode == TransitMode.busUrbano ||
          l.mode == TransitMode.interparroquial) {
        expect(l.badge, isNotNull, reason: '${l.id} needs a company badge');
      }
      // Several CATAR / Libertadores lines: every chip must be unique
      // within its mode so riders can tell them apart.
      expect(
        badges.add('${l.mode.key}:${l.badgeLabel}'),
        isTrue,
        reason: 'duplicate badge ${l.badgeLabel} (${l.id})',
      );
    }
  });

  const recreo = LatLng(-0.2526, -78.5222);
  const epn = LatLng(-0.2105, -78.4891);
  // Tuesday 07:00, typical morning commute.
  final departAt = DateTime(2026, 11, 17, 7);

  for (final criterion in RouteCriterion.values) {
    test('El Recreo -> EPN by ${criterion.name}', () async {
      final sw = Stopwatch()..start();
      final result = await planner.plan(
        origin: recreo,
        destination: epn,
        departAt: departAt,
        criterion: criterion,
      );
      sw.stop();
      // ignore: avoid_print
      print(
        '[${criterion.name}] ${result.length} itineraries in '
        '${sw.elapsedMilliseconds} ms',
      );
      for (final it in result.take(3)) {
        final rides = it.legs
            .where((l) => l.type == LegType.ride)
            .map((l) => l.line!.code)
            .join(' > ');
        // ignore: avoid_print
        print(
          '  ${it.duration.inMinutes} min  \$${it.cost.toStringAsFixed(2)}'
          '  ${it.transfers} transb.  ${it.walkMeters.round()} m a pie  '
          '[$rides]',
        );
      }
      expect(result, isNotEmpty);
      expect(
        result.any((i) => i.legs.any((l) => l.type == LegType.ride)),
        isTrue,
      );
      expect(sw.elapsedMilliseconds, lessThan(1000));
    });
  }

  test('reference trip offers Metro and a surface alternative', () async {
    final result = await planner.plan(
      origin: recreo,
      destination: epn,
      departAt: departAt,
    );
    final modes = result
        .expand((i) => i.legs)
        .where((l) => l.type == LegType.ride)
        .map((l) => l.line!.mode)
        .toSet();
    expect(modes, contains(TransitMode.metro));
    expect(modes.difference({TransitMode.metro}), isNotEmpty);
  });

  // A key user: "I take the Alborada from Comité del Pueblo to the EPN".
  test('Comité del Pueblo -> EPN offers the Alborada bus', () async {
    // Alborada terminal in Comité del Pueblo (OSM relation 6426000).
    const comite = LatLng(-0.1215, -78.4660);
    final byId = {for (final l in network.lines) l.id: l};
    final alborada = byId['bus_alborada_comite_marin']!;
    expect(alborada.badgeLabel, 'Alborada');
    expect(alborada.sign, 'Comité del Pueblo – La Marín');
    expect(alborada.hasExplicitShape, isTrue);

    final result = <Itinerary>[];
    for (final c in RouteCriterion.values) {
      result.addAll(
        await planner.plan(
          origin: comite,
          destination: epn,
          departAt: departAt,
          criterion: c,
        ),
      );
    }
    for (final it in result.take(6)) {
      final rides = it.legs
          .where((l) => l.type == LegType.ride)
          .map(
            (l) => [
              l.line!,
              ...l.alternatives,
            ].map((x) => x.badgeLabel).join(' / '),
          )
          .join(' > ');
      // ignore: avoid_print
      print(
        '  Comité ${it.duration.inMinutes} min  ${it.transfers} transb.  '
        '${it.walkMeters.round()} m a pie  [$rides]',
      );
    }
    expect(result, isNotEmpty);
    // Alborada and Quiteño Libre 119 share the corridor: whichever the
    // planner picks, the other must be offered on the same leg.
    final lineIds = {
      for (final l in result.expand((i) => i.legs))
        if (l.type == LegType.ride) ...[
          l.line!.id,
          for (final a in l.alternatives) a.id,
        ],
    };
    expect(lineIds, contains('bus_alborada_comite_marin'));
  });
}
