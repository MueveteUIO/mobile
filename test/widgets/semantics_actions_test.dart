// TalkBack and VoiceOver activate a control through its semantics tap
// action, not through a pointer. `Semantics(excludeSemantics: true)` drops
// the action of the InkWell or GestureDetector it wraps, so a control can
// read "botón" and still do nothing on double tap. `tester.tap()` never
// notices: it sends a pointer. These tests walk the semantics tree instead.

// ignore_for_file: deprecated_member_use

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'harness.dart';
import 'screens_test.dart' show routesLocation;

/// Labels of enabled buttons that a screen reader cannot activate.
List<String> deadButtons(WidgetTester tester) {
  final dead = <String>[];
  void visit(SemanticsNode node) {
    final d = node.getSemanticsData();
    final disabled =
        d.hasFlag(SemanticsFlag.hasEnabledState) &&
        !d.hasFlag(SemanticsFlag.isEnabled);
    if (d.hasFlag(SemanticsFlag.isButton) &&
        !disabled &&
        !d.hasAction(SemanticsAction.tap)) {
      dead.add(d.label.isEmpty ? '(sin etiqueta) ${node.rect}' : d.label);
    }
    node.visitChildren((c) {
      visit(c);
      return true;
    });
  }

  for (final view in tester.binding.renderViews) {
    final root = view.owner?.semanticsOwner?.rootSemanticsNode;
    if (root != null) visit(root);
  }
  return dead;
}

void main() {
  group('Every enabled button can be activated by a screen reader', () {
    testWidgets('home map', (tester) async {
      final h = tester.ensureSemantics();
      await pumpApp(tester);
      expect(deadButtons(tester), isEmpty);
      h.dispose();
      await tearDownApp(tester);
    });

    testWidgets('report sheet', (tester) async {
      final h = tester.ensureSemantics();
      await pumpApp(tester);
      await tester.tap(find.byTooltip('Reportar lo que pasa con tu bus'));
      await settle(tester, 10);
      expect(find.bySemanticsLabel('Reportar Accidente'), findsOneWidget);
      expect(deadButtons(tester), isEmpty);
      h.dispose();
      await tearDownApp(tester);
    });

    testWidgets('layers sheet', (tester) async {
      final h = tester.ensureSemantics();
      await pumpApp(tester);
      await tester.tap(find.byTooltip('Capas y tipo de mapa'));
      await settle(tester, 10);
      expect(deadButtons(tester), isEmpty);
      h.dispose();
      await tearDownApp(tester);
    });

    testWidgets('results', (tester) async {
      final h = tester.ensureSemantics();
      final c = await pumpApp(tester);
      await pushTo(tester, c, routesLocation());
      expect(deadButtons(tester), isEmpty);
      h.dispose();
      await tearDownApp(tester);
    });

    testWidgets('trip mode', (tester) async {
      final h = tester.ensureSemantics();
      final c = await pumpApp(tester);
      await pushTo(tester, c, routesLocation('/0/trip'));
      expect(deadButtons(tester), isEmpty);
      h.dispose();
      await tearDownApp(tester);
    });

    testWidgets('place editor', (tester) async {
      final h = tester.ensureSemantics();
      final c = await pumpApp(tester);
      await pushTo(tester, c, '/planner/place/new');
      expect(deadButtons(tester), isEmpty);
      h.dispose();
      await tearDownApp(tester);
    });
  });

  testWidgets('semantics tap on the search pill opens search', (tester) async {
    final h = tester.ensureSemantics();
    await pumpApp(tester);
    final node = tester.getSemantics(
      find.bySemanticsLabel(RegExp('^Buscar destino')),
    );
    node.owner!.performAction(node.id, SemanticsAction.tap);
    await settle(tester);
    expect(find.text('Lugares conocidos'), findsOneWidget);
    h.dispose();
    await tearDownApp(tester);
  });
}
