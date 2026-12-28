// The Numerals Rule (DESIGN.md): Atkinson Hyperlegible draws a slashed zero
// that reads as "Ø" in "05:30" or "$0.45". Every digit run must be set in
// Barlow Condensed (NumText / Numerals.span). This walks every painted
// paragraph and reports a "0" that would still render in Atkinson.

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:muevete_uio/core/theme/app_tokens.dart';
import 'package:muevete_uio/core/widgets/widgets.dart';

import 'harness.dart';

/// Text runs containing a zero set in the body face.
List<String> slashedZeros(WidgetTester tester) {
  final hits = <String>{};
  void visitSpan(InlineSpan span, TextStyle inherited) {
    final style = inherited.merge(span.style);
    if (span is TextSpan) {
      final t = span.text;
      if (t != null &&
          t.contains('0') &&
          style.fontFamily == AppTypography.bodyFamily) {
        hits.add(t);
      }
      for (final c in span.children ?? const <InlineSpan>[]) {
        visitSpan(c, style);
      }
    }
  }

  for (final p in tester.renderObjectList<RenderParagraph>(
    find.byType(RichText),
  )) {
    visitSpan(p.text, const TextStyle());
  }
  return hits.toList();
}

void main() {
  test('A number is set together with what is read as part of it', () {
    List<String> runs(String text) => [
      for (final s in Numerals.span(text, const TextStyle()).children!)
        if (s.style?.fontFamily == AppTypography.displayFamily)
          (s as TextSpan).text!,
    ];
    expect(runs(r'Pagas $0.35, 810 m a pie'), [r'$0.35', '810']);
    expect(runs('Toma Ecovía E1 y espera ~6 min'), ['E1', '~6']);
    expect(runs('Las líneas 044A, E1R y Q017'), ['044A', 'E1R', 'Q017']);
    expect(runs('De 05:30 a 21:00. Son 4.'), ['05:30', '21:00', '4']);
    expect(runs('S31c y Oe13g, a 4,3 km'), ['S31c', 'Oe13g', '4,3']);
  });

  final screens = <String, String?>{
    'home': null,
    'search': '/search',
    'results': routesLocation(),
    'detail': routesLocation('/0'),
    'lines': '/lines',
    'line detail': '/lines/metro_l1',
    'planner': '/planner',
    'profile': '/profile',
    'data sources': '/profile/sources',
  };
  group('No slashed zeros (Numerals Rule)', () {
    for (final e in screens.entries) {
      testWidgets(e.key, (tester) async {
        final c = await pumpApp(tester);
        if (e.value != null) await pushTo(tester, c, e.value!);
        expect(slashedZeros(tester), isEmpty);
        await tearDownApp(tester);
      });
    }

    testWidgets('trip and its bar', (tester) async {
      final c = await pumpApp(tester);
      await startTrip(tester, c);
      expect(slashedZeros(tester), isEmpty);
      await goTo(tester, c, '/lines');
      expect(slashedZeros(tester), isEmpty);
      await tearDownApp(tester);
    });
  });
}
