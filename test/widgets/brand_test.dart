import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:muevete_uio/core/brand/brand_mark.dart';
import 'package:muevete_uio/core/theme/app_theme.dart';
import 'package:muevete_uio/core/theme/app_tokens.dart';
import 'package:muevete_uio/features/routing/presentation/widgets/arrival_card.dart';

import 'harness.dart';

double _contrast(Color a, Color b) {
  final x = a.computeLuminance() + 0.05, y = b.computeLuminance() + 0.05;
  return x > y ? x / y : y / x;
}

void main() {
  test('what is written on the blue of the mark is readable', () {
    final cs = AppTheme.brand().colorScheme;
    expect(cs.surface, AppBrandColors.blue);
    expect(_contrast(cs.onSurface, cs.surface), greaterThan(7));
    expect(_contrast(cs.onSurfaceVariant, cs.surface), greaterThan(6));
    expect(_contrast(cs.onPrimary, cs.primary), greaterThan(7));
    expect(_contrast(cs.primary, cs.surface), greaterThan(3));
    expect(
      _contrast(AppBrandColors.stop, AppBrandColors.route),
      greaterThan(3),
    );
  });

  testWidgets('the mark keeps its proportions and says nothing', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      const Center(child: BrandMark(height: 50, ink: Colors.black)),
    );
    expect(tester.getSize(find.byType(BrandMark)), const Size(69, 50));
    expect(tester.semantics.find(find.byType(BrandMark)).label, isEmpty);
    handle.dispose();
  });

  testWidgets('it draws itself once, and at once with less motion', (
    tester,
  ) async {
    Widget app({required bool still}) => MediaQuery(
      data: MediaQueryData(disableAnimations: still),
      child: const Center(child: BrandMark.drawn(height: 50)),
    );
    await tester.pumpWidget(app(still: false));
    expect(tester.hasRunningAnimations, isTrue);
    await tester.pumpAndSettle();
    expect(tester.hasRunningAnimations, isFalse);

    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(app(still: true));
    await tester.pump();
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets('arriving shows the mark and no progress to go', (tester) async {
    final c = await pumpApp(tester);
    final trip = await startTrip(tester, c);
    await settle(tester);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    expect(find.byType(ArrivalCard), findsNothing);
    while (!trip.done) {
      trip.advance();
    }
    await settle(tester);
    expect(find.byType(ArrivalCard), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsNothing);
    expectNoLayoutErrors(tester);
    await tearDownApp(tester);
  });

  testWidgets('arriving fits with the largest text', (tester) async {
    final c = await pumpApp(tester, textScaler: const LargestAndroidText());
    final trip = await startTrip(tester, c);
    while (!trip.done) {
      trip.advance();
    }
    await settle(tester);
    expect(find.byType(ArrivalCard), findsOneWidget);
    expectNoLayoutErrors(tester);
    await tearDownApp(tester);
  });
}
