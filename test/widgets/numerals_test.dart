// The Numerals Rule (DESIGN.md): Atkinson Hyperlegible draws a slashed zero
// that reads as "Ø" in "05:30" or "$0.45". Every digit run must be set in
// Barlow Condensed (NumText / Numerals.span). This walks every painted
// paragraph and reports a "0" that would still render in Atkinson.

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:movilidad_uio/core/theme/app_tokens.dart';

import 'harness.dart';
import 'screens_test.dart' show routesLocation;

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
  final screens = <String, String?>{
    'home': null,
    'search': '/search',
    'results': routesLocation(),
    'detail': routesLocation('/0'),
    'trip': routesLocation('/0/trip'),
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
  });
}
