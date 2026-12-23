import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:muevete_uio/features/map/application/puck_gate.dart';
import 'package:muevete_uio/features/map/vector/home_layers.dart';

void main() {
  const at = LatLng(-0.2, -78.5);
  final t0 = DateTime(2026, 12, 22, 8);
  LatLng east(double m) => const Distance().offset(at, m, 90);
  DateTime after(int s) => t0.add(Duration(seconds: s));

  group('PuckGate', () {
    test('a phone lying still sends almost nothing', () {
      final gate = PuckGate();
      final rng = math.Random(7);
      var sent = 0;
      for (var s = 0; s < 120; s++) {
        // What the filter leaves of the noise: under a metre, a few degrees.
        if (gate.admits(
          east(rng.nextDouble()),
          accuracy: 6 + rng.nextDouble(),
          heading: 90 + 4 * rng.nextDouble(),
          now: after(s),
        )) {
          sent++;
        }
      }
      // The first one, and one every 20 s so the map does not grey it out.
      expect(sent, 6);
    });

    test('a slow walk adds up and is never more than a step behind', () {
      final gate = PuckGate();
      var shown = 0.0;
      for (var s = 0; s < 60; s++) {
        final m = s * 0.7;
        if (gate.admits(east(m), now: after(s))) shown = m;
        expect(m - shown, lessThan(2));
      }
      expect(shown, greaterThan(39));
    });

    test('turning on the spot goes through, also across north', () {
      final gate = PuckGate()..admits(at, heading: 358, now: t0);
      expect(gate.admits(at, heading: 1, now: after(1)), isFalse);
      expect(gate.admits(at, heading: 4, now: after(2)), isTrue);
    });

    test('a position that gets much better or worse goes through', () {
      final gate = PuckGate()..admits(at, accuracy: 40, now: t0);
      expect(gate.admits(at, accuracy: 36, now: after(1)), isFalse);
      expect(gate.admits(at, accuracy: 12, now: after(2)), isTrue);
    });

    test('after a new style the next fix goes through', () {
      final gate = PuckGate()..admits(at, now: t0);
      expect(gate.admits(at, now: after(1)), isFalse);
      gate.reset();
      expect(gate.admits(at, now: after(2)), isTrue);
    });
  });

  test('the area of a poor position is a closed ring of that size', () {
    expect(accuracyArea(at, null)['features'], isEmpty);
    expect(accuracyArea(at, 8)['features'], isEmpty);
    final f = (accuracyArea(at, 60)['features']! as List).single as Map;
    final ring = ((f['geometry'] as Map)['coordinates'] as List).single as List;
    expect(ring.first, ring.last);
    for (final c in ring.cast<List<double>>()) {
      expect(
        const Distance(roundResult: false).distance(at, LatLng(c[1], c[0])),
        closeTo(60, 1),
      );
    }
  });
}
