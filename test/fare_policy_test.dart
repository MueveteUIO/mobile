import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:movilidad_uio/data/models/models.dart';
import 'package:movilidad_uio/features/routing/domain/fare_policy.dart';

/// Regressions for fare integration (QA audit):
/// * the Metro leaked into the Trolebús/Ecovía group through the note
///   "el Metro se paga aparte", so trole -> metro cost only the difference
///   and metro -> trole was free;
/// * integration was transitive (trole -> corredor free via alimentador).
void main() {
  late FarePolicy policy;
  late Map<TransitMode, Fare> fares;

  setUpAll(() {
    final network = TransitNetwork.parse(
      File('assets/data/transit_uio.json').readAsStringSync(),
    );
    // The 2026 prices; fare_versions_test.dart covers the 2027 change.
    final day = DateTime(2026, 12);
    fares = {
      for (final f in network.fares)
        if (f.appliesOn(day)) f.mode: f,
    };
    policy = FarePolicy.fromFares(network.fares);
  });

  double ride(List<TransitMode> modes) {
    var group = -1;
    var paid = 0.0;
    var total = 0.0;
    for (final m in modes) {
      final b = policy.board(
        mode: m,
        fare: fares[m],
        reducedFare: false,
        currentGroup: group,
        paidInGroup: paid,
      );
      total += b.cost;
      group = b.group;
      paid = b.paidInGroup;
    }
    return double.parse(total.toStringAsFixed(2));
  }

  test('metro has no fare integration in the real dataset', () {
    expect(policy.partnersOf(TransitMode.metro), isEmpty);
    expect(
      policy.partnersOf(TransitMode.trolebus),
      isNot(contains(TransitMode.metro)),
    );
  });

  test('trole -> metro and metro -> trole pay both fares', () {
    expect(ride([TransitMode.trolebus, TransitMode.metro]), 0.80);
    expect(ride([TransitMode.metro, TransitMode.trolebus]), 0.80);
  });

  test('trole -> ecovia is integrated (single fare)', () {
    expect(ride([TransitMode.trolebus, TransitMode.ecovia]), 0.35);
  });

  test('integration is pairwise, not transitive', () {
    // corredor integrates only with alimentador.
    expect(ride([TransitMode.trolebus, TransitMode.corredor]), 0.70);
    // A declared pair stays integrated.
    expect(ride([TransitMode.alimentador, TransitMode.corredor]), 0.35);
  });

  test('negated clauses in notes do not create integration', () {
    const f = Fare(
      mode: TransitMode.trolebus,
      full: 0.35,
      reduced: 0.17,
      notes: 'Transbordo gratis con Ecovía; el Metro se paga aparte.',
    );
    expect(FarePolicy.modesIntegratedByNotes(f), {TransitMode.ecovia});
  });
}
