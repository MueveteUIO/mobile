import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:muevete_uio/core/theme/app_theme.dart';
import 'package:muevete_uio/features/map/presentation/widgets/traffic_legend.dart';
import 'package:muevete_uio/features/map/widgets/map_widgets.dart';

import 'harness.dart';

const _line = '© OpenStreetMap';

/// What is seen of the credits.
Finder get _pill =>
    find.descendant(of: find.byType(CreditedMap), matching: find.byType(Ink));

/// What the finger can touch of them.
Finder get _button => find.descendant(
  of: find.byType(CreditedMap),
  matching: find.byType(InkWell),
);

Widget _map({
  List<MapCredit>? credits,
  Alignment corner = Alignment.topRight,
  Brightness theme = Brightness.light,
  double textScale = 1,
}) => MaterialApp(
  theme: theme == Brightness.light ? AppTheme.light() : AppTheme.dark(),
  home: MediaQuery(
    data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
    child: CreditedMap(
      credits: credits ?? MapSource.streets,
      corner: corner,
      margin: const EdgeInsets.all(16),
      map: const ColoredBox(color: Colors.white),
    ),
  ),
);

void main() {
  testWidgets('the credits are in sight when the map opens, for a while', (
    tester,
  ) async {
    await tester.pumpWidget(_map());
    expect(find.text(_line), findsOneWidget);

    await tester.pump(const Duration(seconds: 4));
    expect(find.text(_line), findsOneWidget);

    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(find.text(_line), findsNothing);
    expect(tester.getSize(_button), const Size(48, 48));
  });

  for (final corner in [Alignment.topRight, Alignment.bottomLeft]) {
    testWidgets('touching the map folds them where the "i" was ($corner)', (
      tester,
    ) async {
      await tester.pumpWidget(_map(corner: corner));
      final before = tester.getCenter(find.byIcon(Icons.info_outline));

      await tester.tapAt(const Offset(400, 300));
      await tester.pumpAndSettle();
      expect(find.text(_line), findsNothing);
      expect(tester.getCenter(find.byIcon(Icons.info_outline)), before);

      final map = tester.getRect(find.byType(CreditedMap)).deflate(16);
      final seen = tester.getRect(_pill);
      expect(
        corner.x > 0 ? seen.topRight : seen.bottomLeft,
        corner.x > 0 ? map.topRight : map.bottomLeft,
      );
    });
  }

  testWidgets('another map shows its own', (tester) async {
    await tester.pumpWidget(_map());
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();

    await tester.pumpWidget(
      _map(credits: const [MapSource.esri, MapSource.poweredByEsri]),
    );
    expect(find.text('© Esri, Vantor, Earthstar Geographics'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(find.textContaining('Esri'), findsNothing);
  });

  for (final theme in Brightness.values) {
    testWidgets('the list follows the app, not the phone (${theme.name})', (
      tester,
    ) async {
      await tester.pumpWidget(_map(theme: theme));
      await tester.tap(_button);
      await tester.pumpAndSettle();

      expect(find.text('Datos del mapa'), findsOneWidget);
      for (final c in MapSource.streets) {
        expect(find.text(c.label), findsOneWidget);
        expect(
          tester
              .getSize(find.widgetWithText(SimpleDialogOption, c.label))
              .height,
          greaterThanOrEqualTo(48),
        );
      }
      final dialog = tester.element(find.byType(SimpleDialog));
      expect(Theme.of(dialog).brightness, theme);
    });
  }

  testWidgets('with very large text on a small phone, nothing is cut', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      _map(
        credits: const [MapSource.esri, MapSource.osm, MapSource.tomTom],
        textScale: 2,
      ),
    );
    expect(tester.takeException(), isNull);
    final map = tester.getRect(find.byType(CreditedMap)).deflate(16);
    final seen = tester.getRect(_pill);
    expect(seen.left, greaterThanOrEqualTo(map.left));
    expect(seen.right, map.right);

    await tester.tap(_button);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('TalkBack finds one button that says what it is', (tester) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(_map());
    expect(
      tester.getSemantics(find.bySemanticsLabel(RegExp('Datos del mapa'))),
      matchesSemantics(
        label: 'Datos del mapa\n$_line',
        isButton: true,
        isFocusable: true,
        hasTapAction: true,
        hasFocusAction: true,
      ),
    );
    semantics.dispose();
  });

  for (final scale in [1.0, 2.0]) {
    testWidgets('on the home map they stay clear of the traffic (×$scale)', (
      tester,
    ) async {
      await pumpApp(
        tester,
        textScale: scale,
        prefs: {'map.traffic': true},
        // At a rush hour the legend is at its tallest.
        clock: () => DateTime(2026, 11, 16, 7, 30),
      );
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byType(TrafficLegendPill), findsOneWidget);
      expect(find.text(_line), findsOneWidget);
      final legend = tester.getRect(find.byType(TrafficLegendPill));
      expect(legend.overlaps(tester.getRect(_pill)), isFalse);
      expect(legend.right, lessThanOrEqualTo(360 - 16));
      await tearDownApp(tester);
    });
  }
}
