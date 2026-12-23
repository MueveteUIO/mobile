import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:muevete_uio/data/models/models.dart';

void main() {
  final network = TransitNetwork.parse(
    File('assets/data/transit_uio.json').readAsStringSync(),
  );
  final lastDay2026 = DateTime(2026, 12, 31, 23, 59);
  final firstDay2027 = DateTime(2027, 1, 1);

  test('urban bus and Metrobús-Q fares change at midnight on 1 Jan 2027', () {
    for (final mode in [
      TransitMode.busUrbano,
      TransitMode.trolebus,
      TransitMode.ecovia,
      TransitMode.corredor,
      TransitMode.alimentador,
    ]) {
      final before = network.fareFor(mode, at: lastDay2026)!;
      final after = network.fareFor(mode, at: firstDay2027)!;
      expect((before.full, before.reduced), (0.35, 0.17), reason: mode.label);
      expect((after.full, after.reduced), (0.40, 0.20), reason: mode.label);
      expect(after.integratesWith, before.integratesWith);
    }
  });

  test('the next change is announced before it happens, not after', () {
    final next = network.nextFareFor(TransitMode.busUrbano, at: lastDay2026);
    expect(next?.validFrom, firstDay2027);
    expect(
      network.nextFareFor(TransitMode.busUrbano, at: firstDay2027),
      isNull,
    );
  });

  test('fares without an official source are flagged', () {
    expect(
      network.fareFor(TransitMode.metro, at: firstDay2027)!.confirmed,
      isFalse,
    );
    expect(
      network.fareFor(TransitMode.interparroquial, at: firstDay2027)!.confirmed,
      isFalse,
    );
    expect(
      network.fareFor(TransitMode.busUrbano, at: firstDay2027)!.confirmed,
      isTrue,
    );
  });

  test('a gap between versions keeps the last known price', () {
    final net = TransitNetwork(
      fares: [
        Fare(
          mode: TransitMode.metro,
          full: 1,
          validUntil: DateTime(2026, 1, 31),
        ),
        Fare(mode: TransitMode.metro, full: 2, validFrom: DateTime(2026, 3)),
      ],
    );
    expect(net.fareFor(TransitMode.metro, at: DateTime(2026, 2))!.full, 1);
    expect(net.fareFor(TransitMode.metro, at: DateTime(2026, 3))!.full, 2);
  });
}
