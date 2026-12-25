import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:muevete_uio/core/theme/app_theme.dart';
import 'package:muevete_uio/core/widgets/map_sheet.dart';

/// What is left of [under] behind the phone's clock.
Color _behindTheClock(WidgetTester tester, Color under) {
  final veil = tester
      .widgetList<DecoratedBox>(
        find.descendant(
          of: find.byType(MapSheetLayout),
          matching: find.byType(DecoratedBox),
        ),
      )
      .map((b) => (b.decoration as BoxDecoration).gradient)
      .whereType<LinearGradient>()
      .single;
  return Color.alphaBlend(veil.colors[1], under);
}

double _contrast(Color a, Color b) {
  final l = [a.computeLuminance(), b.computeLuminance()]..sort();
  return (l[1] + .05) / (l[0] + .05);
}

Future<void> _pump(
  WidgetTester tester, {
  bool? darkMap,
  List<Widget> children = const [Text('Hoja')],
}) => tester.pumpWidget(
  MaterialApp(
    theme: AppTheme.light(),
    home: MediaQuery(
      data: const MediaQueryData(padding: EdgeInsets.only(top: 48)),
      child: Scaffold(
        body: MapSheetLayout(
          map: const ColoredBox(color: Colors.white),
          darkMap: darkMap,
          sheetChildren: children,
        ),
      ),
    ),
  ),
);

void main() {
  testWidgets('the clock of the phone reads over any map', (tester) async {
    await _pump(tester);
    // The darkest thing a light map draws: a line or a street name.
    expect(
      _contrast(_behindTheClock(tester, Colors.black), Colors.black),
      greaterThan(4.5),
    );

    // An aerial photo in the light theme: white clock, white roofs.
    await _pump(tester, darkMap: true);
    expect(
      _contrast(_behindTheClock(tester, Colors.white), Colors.white),
      greaterThan(4.5),
    );
  });

  testWidgets('folding brings the handle back', (tester) async {
    await _pump(tester, children: const [SizedBox(height: 2000)]);
    final handle = find.byType(InkWell);
    final folded = tester.getRect(handle);
    await tester.tap(handle);
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView), const Offset(0, -28));
    await tester.pumpAndSettle();
    // What is left of it to tap.
    final list = tester.getRect(find.byType(ListView));
    expect(tester.getRect(handle).top, lessThan(list.top));
    await tester.tapAt(Offset(list.center.dx, list.top + 2));
    await tester.pumpAndSettle();
    expect(tester.getRect(handle), folded);
  });
}
