import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:muevete_uio/data/models/models.dart';
import 'package:muevete_uio/features/map/widgets/map_widgets.dart';

import 'fixtures/fixtures.dart';

void main() {
  final network = miniNetwork();
  final metro = network.lineById['metro_l1']!;

  Widget host(List<Widget> layers, {bool disableAnimations = false}) =>
      MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(disableAnimations: disableAnimations),
          child: Scaffold(
            body: UioMap(
              showTiles: false, // no network in tests
              initialZoom: 14,
              initialCenter: ccElRecreo,
              children: layers,
            ),
          ),
        ),
      );

  testWidgets('UioMap renders layers and the OSM attribution', (tester) async {
    await tester.pumpWidget(
      host([
        TransitLineLayer(lines: network.lines, highlightedLineId: 'metro_l1'),
        StopMarkersLayer(stops: network.stops, color: Colors.teal, minZoom: 0),
        ReportHeatLayer(
          now: monday(10),
          reports: [
            UserReport(
              id: 'r',
              type: ReportType.demora,
              position: ccElRecreo,
              createdAt: monday(10),
            ),
          ],
          colorForType: (_) => Colors.orange,
        ),
      ]),
    );
    await tester.pump();
    expect(find.byType(FlutterMap), findsOneWidget);
    expect(find.bySemanticsLabel('Parada El Recreo'), findsOneWidget);

    expect(find.textContaining('OpenStreetMap'), findsNothing);
    final credits = find.widgetWithIcon(IconButton, Icons.info_outline);
    expect(find.byTooltip('Créditos del mapa'), findsOneWidget);
    expect(tester.getSize(credits).shortestSide, greaterThanOrEqualTo(48));
    await tester.tap(credits);
    await tester.pump();
    expect(find.textContaining('© OpenStreetMap'), findsOneWidget);
    await tester.drag(find.byType(FlutterMap), const Offset(80, 80));
    await tester.pumpAndSettle();
    expect(find.textContaining('OpenStreetMap'), findsNothing);
  });

  testWidgets('AnimatedRoutePolyline animates progressively', (tester) async {
    var done = false;
    await tester.pumpWidget(
      host([
        AnimatedRoutePolyline(
          points: metro.shape,
          color: metro.color,
          duration: const Duration(milliseconds: 500),
          onCompleted: () => done = true,
        ),
      ]),
    );
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byType(CircleLayer), findsOneWidget); // moving head
    await tester.pumpAndSettle();
    expect(done, isTrue);
    expect(find.byType(CircleLayer), findsNothing);
    expect(find.byType(PolylineLayer), findsOneWidget);
  });

  testWidgets('AnimatedRoutePolyline respects disableAnimations', (
    tester,
  ) async {
    await tester.pumpWidget(
      host([
        AnimatedRoutePolyline(points: metro.shape, color: metro.color),
      ], disableAnimations: true),
    );
    await tester.pump();
    expect(find.byType(PolylineLayer), findsOneWidget);
    expect(find.byType(CircleLayer), findsNothing);
    expect(tester.hasRunningAnimations, isFalse);
  });
}
