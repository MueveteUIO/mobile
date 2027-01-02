import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:muevete_uio/core/geo/geo.dart';
import 'package:muevete_uio/core/widgets/formatters.dart';
import 'package:muevete_uio/data/providers.dart';
import 'package:muevete_uio/features/routing/application/places.dart';
import 'package:muevete_uio/features/routing/domain/routing.dart';
import 'package:muevete_uio/features/routing/domain/service_times.dart';

import 'fixtures/fixtures.dart';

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
      for (final id in line.stopIds.followedBy(line.returnStopIds)) {
        expect(stopIds, contains(id), reason: 'line ${line.id} -> $id');
      }
    }
  });

  test('the app covers every stop and the walk around it', () {
    for (final s in network.stops) {
      for (var a = 0; a < 360; a += 90) {
        final p = const Distance().offset(s.position, 2000, a);
        expect(QuitoGeo.contains(p), isTrue, reason: '${s.id} at $a°');
      }
    }
  });

  test('the circuits that rest on Sundays and holidays', () {
    // The first goes by Saturday's service, the second by Sunday's.
    final christmas = DateTime(2026, 12, 25, 12);
    final foundation = DateTime(2026, 12, 7, 12);
    for (final (id, onChristmas) in [
      ('trole_c2', false),
      ('eco_e1', true),
      ('eco_e2', true),
    ]) {
      final line = network.lineById[id]!;
      expect(line.isOperating(monday(12)), isTrue, reason: id);
      expect(line.isOperating(sunday(12)), isFalse, reason: id);
      expect(line.isOperating(foundation), isFalse, reason: id);
      expect(line.isOperating(christmas), onChristmas, reason: id);
    }
    for (final id in ['metro_l1', 'trole_c1', 'eco_e3']) {
      final line = network.lineById[id]!;
      expect(line.isOperating(christmas), isTrue, reason: id);
    }
    expect([
      for (final l in network.lines)
        if (l.notes?.isEmpty ?? true) l.id,
    ], isEmpty);
  });

  test('a sentence says what to take, as people say it', () {
    String of(String id) => network.lineById[id]!.withArticle;
    expect(of('metro_l1'), 'el Metro');
    expect(of('trole_c1'), 'el Trole C1');
    expect(of('eco_e1'), 'la Ecovía E1');
    for (final l in network.lines) {
      final name = l.withArticle;
      expect(name, matches(r'^(el|la) [^ ]'), reason: l.id);
      expect(
        RegExp(r'\bbus\b').allMatches(name).length,
        lessThan(2),
        reason: l.id,
      );
    }
  });

  test('a line goes where its sign says, not to a corner nobody knows', () {
    final byId = {for (final l in network.lines) l.id: l};
    final quinche = byId['inter_pichincha_quinche']!;
    expect(network.headingOf(quinche), 'El Quinche');
    expect(network.headingOf(quinche, back: true), 'La Ofelia');

    // The direction comes from the sign, so the sign has to be written in
    // the order the stops run.
    const common = {'la', 'el', 'de', 'los', 'las', 'del', 'y', 'av'};
    Set<String> words(String s) =>
        normalizeForSearch(s).split(RegExp('[^a-z0-9]+')).toSet()
          ..removeAll(common)
          ..remove('');
    for (final l in network.lines) {
      final to = l.headingOf(back: false), from = l.headingOf(back: true);
      if (to == null || from == null) continue;
      expect(to, isNot(from), reason: l.id);
      final stops = network.stopsOf(l);
      int same(String a, Stop b) =>
          words(a).intersection(words(b.name)).isEmpty ? 0 : 1;
      expect(
        same(from, stops.first) + same(to, stops.last),
        greaterThanOrEqualTo(same(to, stops.first) + same(from, stops.last)),
        reason: '${l.id}: the sign runs backwards',
      );
    }
  });

  test('buses show the company riders know, never a bare route number', () {
    final byId = {for (final l in network.lines) l.id: l};
    expect(byId['bus_guadalajara_pueblo_blanco']!.badgeLabel, 'Guadalajara');
    expect(
      byId['bus_guadalajara_pueblo_blanco']!.displayName,
      'Guadalajara: Pueblo Blanco – Asamblea',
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

  test('a bus is found by the name painted on it', () {
    List<String> find(String q) => [
      for (final l in searchLines(q, network)) l.id,
    ];
    expect(find('guadal'), ['bus_guadalajara_pueblo_blanco']);
    expect(find('ALBORADA'), ['bus_alborada_comite_marin']);
    expect(find('c4'), hasLength(1));
    // A neighbourhood on a sign is a place to go, not the name of a bus.
    expect(find('comité del pueblo'), isEmpty);
    expect(find('g'), isEmpty);
  });

  const recreo = LatLng(-0.2526, -78.5222);
  const epn = LatLng(-0.2105, -78.4891);

  test(
    'every option earns its place: best at something, or a plan B',
    () async {
      const places = [
        recreo,
        epn,
        LatLng(-0.2952, -78.5563), // Quitumbe
        LatLng(-0.0976, -78.4259), // Carapungo
        LatLng(-0.1760, -78.4790), // La Carolina
        LatLng(-0.2830, -78.5480), // Quitumbe norte
      ];
      var backups = 0;
      for (final a in places) {
        for (final b in places) {
          if (a == b) continue;
          final options = await planner.plan(
            origin: a,
            destination: b,
            departAt: DateTime(2026, 12, 14, 9),
          );
          for (final o in options) {
            expect(
              options.any((x) => x.outdoes(o) && x.sharesLineWith(o)),
              isFalse,
              reason: '${o.signature} is not worth the difference',
            );
            final better = options.where(
              (x) => x.dominates(o) && !o.sparesTheWalk(x),
            );
            expect(
              better.any((x) => x.sharesLineWith(o)),
              isFalse,
              reason:
                  '${o.signature} loses to ${better.map((x) => x.signature)}',
            );
            if (better.isNotEmpty) {
              backups++;
              final line = o.backupFor(options)!;
              expect(o.lines.map((l) => l.id), isNot(contains(line.id)));
            }
          }
        }
      }
      expect(backups, greaterThan(0));
    },
  );

  test('nobody is sent by bus to the next corner', () async {
    // Plaza Grande to San Francisco, 350 m away.
    final options = await planner.plan(
      origin: const LatLng(-0.2202, -78.5123),
      destination: const LatLng(-0.2204, -78.5154),
      departAt: DateTime(2026, 12, 14, 9),
    );
    expect(options.single.isWalkOnly, isTrue);
  });

  test('a bus takes you to the square of El Quinche, and back', () async {
    const square = LatLng(-0.1107, -78.2968);
    final ofelia = network.stops
        .firstWhere((s) => s.name == 'Terminal la Ofelia')
        .position;
    for (final (a, b) in [(ofelia, square), (square, ofelia)]) {
      final options = await planner.plan(
        origin: a,
        destination: b,
        departAt: DateTime(2026, 12, 14, 9),
      );
      expect(options.first.walkMeters, lessThan(700));
      expect(
        options.expand((o) => o.lines).map((l) => l.id),
        contains('inter_pichincha_quinche'),
      );
    }
  });

  test('the universities have their own buses to Los Chillos', () {
    const central = LatLng(-0.1995, -78.5050), espe = LatLng(-0.3148, -78.4425);
    const catolica = LatLng(-0.2105, -78.4895);
    bool direct(LatLng from, LatLng to, String line) => planner
        .planSync(origin: from, destination: to, departAt: monday(8))
        .any((o) => o.lines.length == 1 && o.lines.single.id.startsWith(line));
    expect(direct(central, espe, 'inter_condorvall'), isTrue);
    expect(direct(espe, central, 'inter_condorvall'), isTrue);
    expect(direct(catolica, espe, 'inter_vingala'), isTrue);
    expect(direct(espe, catolica, 'inter_vingala'), isTrue);
  });

  test('nobody pays twice to go on along the same street', () {
    // What is learned of each bus differs, and the search would leave one for
    // the next along the highway to gain five minutes.
    const conocoto = LatLng(-0.2938, -78.4790);
    const cotocollao = LatLng(-0.1270, -78.4938),
        espe = LatLng(-0.3148, -78.4425);
    const ejido = LatLng(-0.2085, -78.4960);
    for (var seed = 0; seed < 8; seed++) {
      final uneven = RaptorRoutePlanner(planner.graph, times: _Uneven(seed));
      for (final (from, to) in [
        (conocoto, cotocollao),
        (cotocollao, espe),
        (espe, ejido),
      ]) {
        final options = uneven.planSync(
          origin: from,
          destination: to,
          departAt: monday(8),
        );
        for (final o in options) {
          final rides = o.rides.toList();
          for (final (i, ride) in rides.indexed.skip(1)) {
            final last = rides[i - 1], line = last.line!;
            if (line.mode != ride.line!.mode) continue;
            final stays = [false, true].any((back) {
              final ids = line.stopIdsOf(back: back);
              final on = ids.indexOf(last.from.id);
              return on != -1 && ids.indexOf(ride.to.id, on + 1) != -1;
            });
            final slower = options.where(
              (p) =>
                  p.rides.length < rides.length &&
                  p.cost < o.cost &&
                  p.duration - o.duration < const Duration(minutes: 8),
            );
            expect(
              stays && slower.isNotEmpty,
              isFalse,
              reason: rides.map((r) => r.line!.shortName).join(' > '),
            );
          }
        }
      }
    }
  });

  test('the buses to Sangolquí cost what the ANT sets, not 50 cents', () {
    const central = LatLng(-0.1995, -78.5050), espe = LatLng(-0.3148, -78.4425);
    final trip = planner
        .planSync(origin: central, destination: espe, departAt: monday(8))
        .firstWhere((o) => o.lines.single.id.startsWith('inter_condorvall'));
    expect(trip.cost, closeTo(0.72, 1e-9));
    for (final line in network.lines) {
      if (line.badgeLabel.startsWith('Cóndorvall')) {
        expect(line.sections!.national, isTrue, reason: line.id);
      }
    }
    final own = network.lineById['inter_termas_san_francisco']!;
    expect(own.sections!.national, isFalse);
  });

  test('on weekdays by day, three go from Los Chillos up to the Metro', () {
    for (final id in ['termas', 'libvalle', 'expresantisana']) {
      final line = network.lineById['inter_${id}_san_francisco']!;
      expect(line.isOperating(monday(12)), isTrue, reason: id);
      expect(line.isOperating(monday(20)), isFalse, reason: id);
      expect(line.isOperating(sunday(12)), isFalse, reason: id);
    }
  });

  test('every line has a path, and most their own way back', () {
    expect(network.lines.where((l) => !l.hasExplicitShape), isEmpty);
    final own = network.lines.where((l) => l.hasOwnReturn).length;
    expect(own, greaterThan(network.lines.length * 0.8));
  });

  test('a path nobody has mapped is rare, and its line says so', () {
    final guessed = network.lines.where((l) => l.shapeInferred).toList();
    // The operator lists the streets of its feeders and the city prices lines
    // on Simón Bolívar and to Los Chillos that nobody maps.
    expect(guessed.length, lessThan(network.lines.length * 0.2));
    for (final line in guessed) {
      expect(line.notes, isNotNull, reason: line.id);
    }
  });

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

  // Two lines on one corridor, end to end.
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

/// Each line at its own pace, as the app learns it.
class _Uneven implements ServiceTimes {
  const _Uneven(this.seed);

  final int seed;

  double _pace(TransitLine line) =>
      0.8 +
      0.4 *
          math.Random(
            line.id.codeUnits.fold<int>(seed, (a, c) => a * 31 + c & 0xffffff),
          ).nextDouble();

  @override
  double waitSeconds(TransitLine line, DateTime at) =>
      const TimetableTimes().waitSeconds(line, at);

  @override
  double rideFactor(TransitLine line, DateTime at) =>
      const TimetableTimes().rideFactor(line, at) * _pace(line);
}
