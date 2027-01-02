import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:muevete_uio/core/theme/app_theme.dart';
import 'package:muevete_uio/core/widgets/widgets.dart';
import 'package:muevete_uio/data/providers.dart';
import 'package:muevete_uio/features/lines/presentation/line_detail_screen.dart';
import 'package:muevete_uio/features/map/application/compass.dart';
import 'package:muevete_uio/features/map/application/location_controller.dart';
import 'package:muevete_uio/features/map/application/map_layers.dart';
import 'package:muevete_uio/features/map/presentation/widgets/map_layers.dart';
import 'package:muevete_uio/features/map/traffic/traffic_layer.dart';
import 'package:muevete_uio/features/map/widgets/map_credits.dart';
import 'package:muevete_uio/features/onboarding/presentation/network_poster.dart';
import 'package:muevete_uio/features/profile/application/settings_controller.dart';
import 'package:muevete_uio/features/profile/presentation/data_sources_screen.dart';
import 'package:muevete_uio/features/reports/application/reports_controller.dart';
import 'package:muevete_uio/features/reports/presentation/report_widgets.dart';
import 'package:muevete_uio/features/routing/application/places.dart';
import 'package:muevete_uio/features/routing/application/route_query.dart';
import 'package:muevete_uio/features/routing/domain/routing.dart';
import 'package:muevete_uio/features/routing/presentation/search_screen.dart';
import 'package:muevete_uio/features/lines/presentation/lines_screen.dart';
import 'package:muevete_uio/features/routing/presentation/widgets/leg_timeline.dart';
import 'package:muevete_uio/features/routing/presentation/widgets/live_trip_bar.dart';
import 'package:muevete_uio/features/routing/presentation/widgets/route_card.dart';

import '../fixtures/fixtures.dart';
import 'harness.dart';

/// The mini network with a first line that charges by the stretch.
Map<String, dynamic> _ruralJson() {
  final json = jsonDecode(miniNetworkJson()) as Map<String, dynamic>;
  final line = (json['lines'] as List).first as Map<String, dynamic>;
  final count = (line['stopIds'] as List).length;
  line['sections'] = {
    'validFrom': '2027-01-01',
    'points': ['La Marín', 'Conocoto'],
    'stops': [for (var i = 0; i < count; i++) i == 0 ? 0 : 1],
    'full': [
      [0.4, 0.65],
      [0.65, 0.4],
    ],
    'reduced': [
      [0.2, 0.32],
      [0.32, 0.2],
    ],
  };
  return json;
}

final _ruralLine = '/lines/${miniNetwork().lines.first.id}';

void main() {
  group('ReportType ↔ ReportTypeStyle', () {
    testWidgets('every enum value has a style and a label', (tester) async {
      late BuildContext ctx;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Builder(
            builder: (c) {
              ctx = c;
              return const SizedBox();
            },
          ),
        ),
      );
      for (final t in ReportType.values) {
        final s = t.style(ctx);
        expect(s.label, isNotEmpty, reason: '$t');
        expect(t.chipLabel, isNotEmpty);
        if (t != ReportType.otro) {
          expect(ReportTypeStyle.types, contains(t.styleKey), reason: '$t');
        }
      }
      expect(ReportType.otro.style(ctx).icon, Icons.more_horiz);
      expect(ReportType.lleno.styleKey, 'bus_lleno');
      expect(ReportType.pasoBus.styleKey, 'bus_paso');
    });
  });

  group('Onboarding (S0)', () {
    testWidgets('first launch asks one thing and opens the map', (
      tester,
    ) async {
      final c = await pumpApp(tester, onboarded: false);
      expect(find.byType(NetworkPoster), findsOneWidget);
      await tester.tap(find.text('Pago tarifa reducida'));
      await settle(tester, 5);
      expect(c.read(settingsProvider).reducedFare, isTrue);
      await tester.tap(find.text('Empezar'));
      await settle(tester);
      expect(c.read(settingsProvider).onboardingDone, isTrue);
      expect(find.text('¿A dónde vas?'), findsOneWidget);
      expectNoLayoutErrors(tester);
      await tearDownApp(tester);
    });

    testWidgets('it still fits with text at 200 %', (tester) async {
      await pumpApp(tester, onboarded: false, textScale: 2);
      await tester.ensureVisible(find.text('Empezar'));
      expectNoLayoutErrors(tester);
      await tearDownApp(tester);
    });

    testWidgets('on its side the button is in sight too', (tester) async {
      await loadBodyFont(tester);
      final c = await pumpApp(
        tester,
        onboarded: false,
        size: const Size(800, 360),
      );
      await tester.tap(find.text('Empezar'));
      await settle(tester);
      expect(currentLocation(c), '/');
      expectNoLayoutErrors(tester);
      await tearDownApp(tester);
    });
  });

  group('Home map (S1)', () {
    testWidgets('renders search pill, FABs and bottom navigation', (
      tester,
    ) async {
      await pumpApp(tester);
      expect(find.text('¿A dónde vas?'), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp('Buscar destino')), findsWidgets);
      expect(find.text('Reportar'), findsWidgets);
      for (final l in ['Mapa', 'Líneas', 'Mis viajes']) {
        expect(find.text(l), findsOneWidget);
      }
      expectNoLayoutErrors(tester);
      await tearDownApp(tester);
    });

    testWidgets('dataset error shows a friendly banner', (tester) async {
      await pumpApp(tester, repository: FailingTransitRepository());
      expect(find.textContaining('No pudimos leer los datos'), findsWidgets);
      expect(find.text('Reintentar'), findsWidgets);
      await tearDownApp(tester);
    });

    testWidgets('granted location shows nearby stops', (tester) async {
      await pumpApp(
        tester,
        locationService: FakeLocationService(
          current_: LocationStatus.granted,
          position: ccElRecreo,
        ),
      );
      await settle(tester, 20);
      expect(find.text('Cerca de ti'), findsOneWidget);
      expect(find.textContaining('El Recreo'), findsWidgets);
      await tearDownApp(tester);
    });
  });

  group('Reports (S6) and location permission', () {
    testWidgets('1-tap report shows thanks snackbar and can be undone', (
      tester,
    ) async {
      final c = await pumpApp(tester);
      await tester.tap(find.byTooltip('Reportar lo que pasa con tu bus'));
      await settle(tester, 10);
      expect(find.text('¿Qué está pasando?'), findsOneWidget);
      // Real help stays at hand, below the report grid.
      expect(find.textContaining('911', skipOffstage: false), findsWidgets);
      await tester.tap(find.text('Bus lleno').last);
      await settle(tester, 5);
      expect(find.textContaining('¡Gracias, pana!'), findsOneWidget);
      expect(c.read(reportsControllerProvider).pending, hasLength(1));
      await tester.tap(find.text('Deshacer'));
      await settle(tester, 5);
      expect(c.read(reportsControllerProvider).pending, isEmpty);
      await tearDownApp(tester);
    });

    testWidgets('no word under a report button is cut in two', (tester) async {
      for (final scale in [1.0, 1.25, 1.5, 2.0]) {
        await pumpApp(tester, size: const Size(360, 1400), textScale: scale);
        await tester.tap(find.byTooltip('Reportar lo que pasa con tu bus'));
        await settle(tester, 10);
        for (final word in ['Accidente', 'Inseguridad']) {
          final text = tester.renderObject<RenderParagraph>(
            find.descendant(
              of: find.text(word),
              matching: find.byType(RichText),
            ),
          );
          final lines = text.getBoxesForSelection(
            TextSelection(baseOffset: 0, extentOffset: word.length),
          );
          expect(lines, hasLength(1), reason: '$word at $scale');
        }
        await tearDownApp(tester);
      }
    });

    testWidgets('locate FAB explains before asking, then falls back', (
      tester,
    ) async {
      final loc = FakeLocationService();
      await pumpApp(tester, locationService: loc);
      await tester.tap(
        find.byTooltip(RegExp('ubicación', caseSensitive: false)).first,
      );
      await settle(tester, 10);
      expect(find.text('¿Usamos tu ubicación?'), findsOneWidget);
      expect(loc.requests, 0);
      await tester.tap(find.text('Permitir'));
      await settle(tester, 10);
      expect(loc.requests, 1);
      await tearDownApp(tester);
    });

    testWidgets('denied forever offers settings', (tester) async {
      await pumpApp(
        tester,
        locationService: FakeLocationService(
          current_: LocationStatus.deniedForever,
        ),
      );
      await tester.tap(
        find.byTooltip(RegExp('ubicación', caseSensitive: false)).first,
      );
      await settle(tester, 10);
      expect(find.text('Permiso de ubicación bloqueado'), findsOneWidget);
      expect(find.text('Abrir ajustes'), findsOneWidget);
      await tearDownApp(tester);
    });
  });

  group('Search (S2)', () {
    testWidgets('finds landmarks and stops', (tester) async {
      final c = await pumpApp(tester);
      await pushTo(tester, c, '/search');
      expect(find.text('Elegir en el mapa'), findsOneWidget);
      final fields = find.byType(TextField);
      await tester.enterText(fields.last, 'politec');
      await settle(tester, 5);
      expect(find.textContaining('Escuela Politécnica Nacional'), findsWidgets);
      await tester.enterText(fields.last, 'magdalena');
      await settle(tester, 5);
      expect(find.text('La Magdalena'), findsWidgets);
      await tester.enterText(fields.last, 'zzzxq');
      await settle(tester, 5);
      expect(find.textContaining('No encontramos'), findsOneWidget);
      expect(find.text('Elegir en el mapa'), findsOneWidget);
      // The name of a bus leads to its line.
      final line = c
          .read(transitNetworkProvider)
          .requireValue
          .lines
          .firstWhere((l) => l.badge != null);
      await tester.enterText(fields.last, line.shortName);
      await settle(tester, 5);
      final bus = find.widgetWithText(ListTile, line.shortName);
      expect(bus, findsOneWidget);
      await tester.tap(bus);
      await settle(tester, 5);
      expect(find.byType(LineDetailScreen), findsOneWidget);
      // The bar says its name once.
      expect(
        find.descendant(
          of: find.byType(AppBar),
          matching: find.textContaining(line.badgeLabel, findRichText: true),
        ),
        findsOneWidget,
      );
      await tearDownApp(tester);
    });

    testWidgets('typing over a chosen place replaces it', (tester) async {
      final c = await pumpApp(tester);
      c
          .read(tripDraftProvider.notifier)
          .setOrigin(
            Place(
              name: 'El Ejido',
              kind: PlaceKind.values.first,
              position: const LatLng(-.2, -78.5),
            ),
          );
      await pushTo(tester, c, '/search');
      final from = find.byType(TextField).first;
      TextSelection selection() =>
          tester.widget<TextField>(from).controller!.selection;
      await tester.tap(from);
      await settle(tester, 2);
      expect(selection().textInside('El Ejido'), 'El Ejido');
      // A second tap leaves the cursor where the finger is.
      await tester.pump(const Duration(seconds: 1));
      await tester.tap(from);
      await settle(tester, 2);
      expect(selection().isCollapsed, isTrue);
      await tearDownApp(tester);
    });

    testWidgets('a place cannot be both ends of the trip', (tester) async {
      final c = await pumpApp(tester);
      await pushTo(tester, c, '/search');
      final fields = find.byType(TextField);
      for (final field in [fields.last, fields.first]) {
        await tester.enterText(field, 'politec');
        await settle(tester, 5);
        await tester.tap(
          find.textContaining('Escuela Politécnica Nacional').last,
        );
        await settle(tester, 5);
      }
      expect(find.byType(RouteCard), findsNothing);
      expect(c.read(tripDraftProvider).origin?.name, contains('Politécnica'));
      expect(c.read(tripDraftProvider).destination, isNull);
      await tearDownApp(tester);
    });
  });

  group('Results (S3) and detail (S4)', () {
    testWidgets('shows route cards and sorts them', (tester) async {
      final c = await pumpApp(tester);
      await pushTo(tester, c, routesLocation());
      expect(find.byType(RouteCard), findsWidgets);
      expect(find.text('Menos buses'), findsWidgets);
      await tester.tap(find.widgetWithText(ChoiceChip, 'Más barata'));
      await settle(tester, 5);
      expect(find.bySemanticsLabel('Ordenado por más barata'), findsOneWidget);
      // Tapping it again goes back to the rider's own order.
      await tester.tap(find.widgetWithText(ChoiceChip, 'Más barata'));
      await settle(tester, 5);
      expect(find.bySemanticsLabel('Ordenado para ti'), findsOneWidget);
      await tester.tap(find.byType(RouteCard).first);
      await settle(tester);
      expect(find.text('Iniciar viaje'), findsOneWidget);
      expect(find.byType(LegTimeline), findsOneWidget);
      expectNoLayoutErrors(tester);
      await tearDownApp(tester);
    });

    testWidgets('a holiday says why the hours are other ones', (tester) async {
      Future<void> check(DateTime leave, DateTime now, Matcher said) async {
        final c = await pumpApp(tester, clock: () => now);
        await pushTo(
          tester,
          c,
          RouteQuery(
            origin: Place.point(ccElRecreo, name: 'CC El Recreo'),
            destination: Place.point(epn, name: 'EPN'),
            departAt: leave,
          ).location(),
        );
        expect(find.byType(RouteCard), findsWidgets);
        expect(find.textContaining('horario de domingo'), said);
        if (said == findsOneWidget) {
          final day = DateUtils.isSameDay(leave, now) ? 'Hoy' : 'Ese día';
          expect(find.textContaining('$day es feriado'), findsOneWidget);
        }
        await tearDownApp(tester);
      }

      final christmas = DateTime(2026, 12, 25, 10);
      final eve = DateTime(2026, 12, 24, 10);
      await check(christmas, christmas, findsOneWidget);
      await check(christmas, eve, findsOneWidget);
      await check(eve, eve, findsNothing);
    });

    testWidgets('the route sheet opens under the way back', (tester) async {
      final c = await pumpApp(tester);
      // A phone with a status bar.
      tester.view.padding = const FakeViewPadding(top: 40 * 3);
      await pushTo(tester, c, routesLocation('/0'));
      await tester.tap(find.bySemanticsLabel('Expandir detalles'));
      await settle(tester, 5);
      final handle = find.bySemanticsLabel('Contraer detalles');
      final back = find.byTooltip('Volver');
      expect(
        tester.getRect(handle).top,
        greaterThanOrEqualTo(tester.getRect(back).bottom),
      );
      await tearDownApp(tester);
    });

    testWidgets('a walk says how much it climbs only when it is felt', (
      tester,
    ) async {
      Itinerary walk(double climb) {
        Stop at(double lat) =>
            Stop(id: '$lat', name: '$lat', position: LatLng(lat, -78.5));
        final leg =
            Leg(
              type: LegType.walk,
              from: at(-.21),
              to: at(-.215),
              path: const [],
              duration: const Duration(minutes: 10),
              startTime: DateTime(2026, 12, 22),
              distanceMeters: 600,
            ).copyWith(
              path: const [LatLng(-.21, -78.5), LatLng(-.215, -78.5)],
              climbMeters: climb,
            );
        return Itinerary(
          legs: [leg],
          duration: leg.duration,
          cost: 0,
          transfers: 0,
          walkMeters: 600,
          departAt: leg.startTime,
        );
      }

      Future<void> show(double climb) => tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: LegTimeline(
              itinerary: walk(climb),
              originName: 'tu casa',
              destinationName: 'la loma',
            ),
          ),
        ),
      );
      await show(60);
      expect(find.textContaining('Subes 60 m'), findsOneWidget);
      await show(12);
      expect(find.textContaining('Subes'), findsNothing);
    });

    testWidgets('a walk tells its streets, and then only those ahead', (
      tester,
    ) async {
      WalkStep step(
        String street,
        double along,
        double meters, [
        WalkTurn turn = WalkTurn.left,
      ]) => WalkStep(
        turn: turn,
        way: WalkWay.street,
        street: street,
        along: along,
        meters: meters,
        heading: 180,
      );
      final stop = miniNetwork().stops.first;
      final walk = Leg(
        type: LegType.walk,
        from: const Stop(id: 'origin', name: 'A', position: epn),
        to: stop,
        path: [epn, stop.position],
        duration: const Duration(minutes: 8),
        startTime: DateTime(2026, 12, 22, 10),
        distanceMeters: 500,
        steps: [
          step('Venezuela', 0, 120, WalkTurn.start),
          step('Carchi', 120, 80),
          step('García Moreno', 200, 300),
        ],
      );
      final ride = Leg(
        type: LegType.ride,
        line: miniNetwork().lines.first,
        from: stop,
        to: const Stop(id: 'destination', name: 'B', position: ccElRecreo),
        path: [stop.position, ccElRecreo],
        duration: const Duration(minutes: 10),
        startTime: DateTime(2026, 12, 22, 10, 8),
        cost: .35,
      );
      Future<void> show(List<Leg> legs, {int? current, double along = 0}) =>
          tester.pumpWidget(
            MaterialApp(
              theme: AppTheme.light(),
              home: Scaffold(
                body: SingleChildScrollView(
                  child: LegTimeline(
                    // Another trip: what was unfolded is not kept.
                    key: UniqueKey(),
                    itinerary: Itinerary(
                      legs: legs,
                      duration: const Duration(minutes: 18),
                      cost: .35,
                      transfers: 0,
                      walkMeters: 500,
                      departAt: walk.startTime,
                    ),
                    originName: 'tu casa',
                    destinationName: 'el centro',
                    currentLeg: current,
                    along: along,
                  ),
                ),
              ),
            ),
          );

      // With a bus to take, the streets wait to be asked for.
      await show([walk, ride]);
      expect(find.textContaining('Carchi'), findsNothing);
      await tester.tap(find.text('Ver calles'));
      await tester.pumpAndSettle();
      expect(find.text('Ve por Venezuela hacia el sur'), findsOneWidget);
      expect(find.text('Gira a la izquierda en Carchi'), findsOneWidget);
      expect(find.text('Gira a la izquierda en García Moreno'), findsOneWidget);
      await tester.tap(find.text('Ocultar calles'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Carchi'), findsNothing);

      // A trip only on foot is its streets.
      await show([walk]);
      expect(find.text('Gira a la izquierda en Carchi'), findsOneWidget);

      // On the way, what is behind is not told again.
      await show([walk], current: 0, along: 130);
      expect(find.textContaining('Venezuela'), findsNothing);
      expect(find.text('Gira a la izquierda en Carchi'), findsOneWidget);
    });

    testWidgets('only a path nobody has mapped is labelled as a guess', (
      tester,
    ) async {
      Future<void> show({required bool mapped}) {
        final line = TransitLine.fromJson({
          'id': 'x',
          'mode': 'interparroquial',
          'code': 'X',
          'name': 'X',
          'stopIds': ['a', 'b'],
          'shape': [
            [epn.latitude, epn.longitude],
            [ccElRecreo.latitude, ccElRecreo.longitude],
          ],
          'shapeInferred': !mapped,
        });
        final trip = Itinerary(
          legs: [
            Leg(
              type: LegType.ride,
              line: line,
              from: const Stop(id: 'a', name: 'A', position: epn),
              to: const Stop(id: 'b', name: 'B', position: ccElRecreo),
              path: const [epn, ccElRecreo],
              duration: const Duration(minutes: 20),
              startTime: DateTime(2027, 1, 4, 10),
              cost: .5,
            ),
          ],
          duration: const Duration(minutes: 20),
          cost: .5,
          transfers: 0,
          walkMeters: 0,
          departAt: DateTime(2027, 1, 4, 10),
        );
        return tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: Scaffold(
              body: RouteCard(
                itinerary: trip,
                position: 1,
                total: 1,
                onTap: () {},
              ),
            ),
          ),
        );
      }

      await show(mapped: true);
      expect(find.textContaining('estimado'), findsNothing);
      await show(mapped: false);
      expect(find.textContaining('recorrido estimado'), findsOneWidget);
    });

    testWidgets('a route says how many other buses will do', (tester) async {
      final lines = miniNetwork().lines;
      Future<void> show(List<TransitLine> others) => tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: RouteCard(
              itinerary: Itinerary(
                legs: [
                  Leg(
                    type: LegType.ride,
                    line: lines.first,
                    alternatives: others,
                    from: const Stop(id: 'a', name: 'A', position: epn),
                    to: const Stop(id: 'b', name: 'B', position: ccElRecreo),
                    path: const [epn, ccElRecreo],
                    duration: const Duration(minutes: 20),
                    startTime: DateTime(2026, 12, 22, 10),
                    cost: .35,
                  ),
                ],
                duration: const Duration(minutes: 20),
                cost: .35,
                transfers: 0,
                walkMeters: 0,
                departAt: DateTime(2026, 12, 22, 10),
              ),
              position: 1,
              total: 1,
              onTap: () {},
            ),
          ),
        ),
      );
      final handle = tester.ensureSemantics();
      await show(lines.sublist(1, 3));
      expect(find.text('o 2 más'), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp('o 2 buses más')), findsOneWidget);
      await show([lines.last]);
      expect(find.bySemanticsLabel(RegExp('o 1 bus más')), findsOneWidget);
      await show(const []);
      expect(find.textContaining('más'), findsNothing);
      handle.dispose();
    });

    testWidgets('on board, only the stops ahead are listed', (tester) async {
      Stop stop(String name) => Stop(id: name, name: name, position: epn);
      final leg = Leg(
        type: LegType.ride,
        line: miniNetwork().lines.first,
        alternatives: [miniNetwork().lines.last],
        from: stop('La subida'),
        intermediate: [stop('Una'), stop('Dos'), stop('Tres')],
        to: stop('La bajada'),
        path: const [epn, ccElRecreo],
        duration: const Duration(minutes: 20),
        wait: const Duration(minutes: 5),
        startTime: DateTime(2026, 12, 22, 10),
        cost: .35,
      );
      Future<void> show({int? left}) => tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: SingleChildScrollView(
              child: LegTimeline(
                itinerary: Itinerary(
                  legs: [leg],
                  duration: leg.duration,
                  cost: .35,
                  transfers: 0,
                  walkMeters: 0,
                  departAt: leg.startTime,
                ),
                originName: 'tu casa',
                destinationName: 'el centro',
                currentLeg: 0,
                stopsLeft: left,
              ),
            ),
          ),
        ),
      );
      Finder says(String words) =>
          find.textContaining(words, findRichText: true);

      // At the stop: which bus, how often, and any other that will do.
      await show();
      expect(says('Pasa cada'), findsOneWidget);
      expect(find.text('También te sirve'), findsOneWidget);
      await tester.tap(find.text('Ver paradas'));
      await tester.pumpAndSettle();
      expect(find.text('Una'), findsOneWidget);

      // On board none of it matters, and what was unfolded stays unfolded.
      await show(left: 2);
      expect(says('Sigue en'), findsOneWidget);
      expect(says('Pasa cada'), findsNothing);
      expect(find.text('También te sirve'), findsNothing);
      expect(find.text('Dos'), findsNothing);
      expect(find.text('Tres'), findsOneWidget);

      // The next one is to get off.
      await show(left: 1);
      expect(find.text('Tres'), findsNothing);
      expect(find.textContaining('paradas'), findsNothing);
      expect(says('Bájate en La bajada'), findsOneWidget);
    });

    testWidgets('with two buses, each says whether it is paid again', (
      tester,
    ) async {
      final line = miniNetwork().lines.first;
      Leg ride(double cost) => Leg(
        type: LegType.ride,
        line: line,
        from: Stop(id: 'a$cost', name: 'A', position: epn),
        to: Stop(id: 'b$cost', name: 'B', position: ccElRecreo),
        path: const [epn, ccElRecreo],
        duration: const Duration(minutes: 10),
        startTime: DateTime(2026, 12, 22, 10),
        cost: cost,
      );
      Future<void> show(List<Leg> legs) => tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: SingleChildScrollView(
              child: LegTimeline(
                itinerary: Itinerary(
                  legs: legs,
                  duration: const Duration(minutes: 20),
                  cost: legs.fold(0, (sum, l) => sum + l.cost),
                  transfers: legs.length - 1,
                  walkMeters: 0,
                  departAt: legs.first.startTime,
                ),
                originName: 'tu casa',
                destinationName: 'el centro',
              ),
            ),
          ),
        ),
      );
      await show([ride(.35), ride(0)]);
      expect(find.text('Pagas ${Fmt.money(.35)}'), findsOneWidget);
      expect(find.text('No vuelves a pagar'), findsOneWidget);
      // With one bus the total already says it.
      await show([ride(.35)]);
      expect(find.textContaining('Pagas'), findsNothing);
    });

    testWidgets('setting off asks the phone for its permission as it is now', (
      tester,
    ) async {
      final phone = FakeLocationService(position: ccElRecreo);
      final c = await pumpApp(tester, locationService: phone);
      await pushTo(tester, c, routesLocation('/0'));
      // Allowed since the app last looked.
      phone.current_ = LocationStatus.granted;
      await tester.tap(find.text('Iniciar viaje'));
      await settle(tester, 5);
      expect(find.text('Viaje sin ubicación'), findsNothing);
      expect(currentLocation(c), '/trip');
      await tearDownApp(tester);
    });

    testWidgets('the map closes with its compass on', (tester) async {
      final c = await pumpApp(
        tester,
        locationService: FakeLocationService(
          current_: LocationStatus.granted,
          position: ccElRecreo,
        ),
        compass: FakeCompassService(Stream.value(90)),
      );
      expect(c.read(compassProvider), isNotNull);
      await goTo(tester, c, routesLocation('/0'));
      expect(tester.takeException(), isNull);
      expect(c.read(compassProvider), isNull);
      await tearDownApp(tester);
    });

    testWidgets('trip mode advances manually', (tester) async {
      final c = await pumpApp(tester);
      await startTrip(tester, c);
      expect(tripStep(tester), startsWith('Paso 1 de '));
      await tester.tap(find.byType(FilledButton).last);
      await settle(tester, 5);
      expect(tripStep(tester), startsWith('Paso 2 de '));
      expect(find.byTooltip('Terminar viaje'), findsOneWidget);
      await tearDownApp(tester);
    });

    testWidgets('the trip sheet opens under what to do now', (tester) async {
      final c = await pumpApp(tester);
      await startTrip(tester, c);
      final step = tester.getRect(find.textContaining('Camina hasta').first);
      final folded = tester.getRect(find.bySemanticsLabel('Expandir detalles'));
      await tester.tap(find.bySemanticsLabel('Expandir detalles'));
      await settle(tester, 5);
      final handle = find.bySemanticsLabel('Contraer detalles');
      expect(tester.getRect(handle).top, greaterThan(step.bottom));
      // What is ahead, without the start it left behind.
      expect(find.textContaining('Llegas a '), findsOneWidget);
      expect(find.textContaining('Sal de '), findsNothing);
      // And back to what a trip needs, no less.
      await tester.tap(handle);
      await settle(tester, 5);
      expect(
        tester.getRect(find.bySemanticsLabel('Expandir detalles')),
        folded,
      );
      await tearDownApp(tester);
    });

    testWidgets('invalid itinerary index shows an error', (tester) async {
      final c = await pumpApp(tester);
      await pushTo(tester, c, routesLocation('/99'));
      expect(find.text('Esta ruta ya no está disponible.'), findsOneWidget);
      await tearDownApp(tester);
    });
  });

  group('Lines (S7/S8)', () {
    testWidgets('list filters by mode and opens detail', (tester) async {
      final c = await pumpApp(tester);
      await goTo(tester, c, '/lines');
      expect(find.text('El Recreo – Universidad Central'), findsOneWidget);
      await tester.ensureVisible(find.widgetWithText(FilterChip, 'Ecovía'));
      await settle(tester, 3);
      await tester.tap(find.widgetWithText(FilterChip, 'Ecovía'));
      await settle(tester, 5);
      expect(find.text('El Recreo – Universidad Central'), findsNothing);
      await tester.ensureVisible(find.widgetWithText(FilterChip, 'Todas'));
      await settle(tester, 3);
      await tester.tap(find.widgetWithText(FilterChip, 'Todas'));
      await settle(tester, 5);
      await tester.tap(find.text('El Recreo – Universidad Central'));
      await settle(tester);
      expect(find.text('Paradas'), findsOneWidget);
      expect(find.text('Horarios'), findsOneWidget);
      expect(find.text('Tarifas'), findsOneWidget);
      await tearDownApp(tester);
    });

    testWidgets('a rural line says what each stretch costs', (tester) async {
      final json = _ruralJson();
      for (final (day, announced) in [
        (DateTime(2026, 12, 31), findsOneWidget),
        (DateTime(2027), findsNothing),
      ]) {
        final c = await pumpApp(
          tester,
          repository: StaticTransitRepository(TransitNetwork.fromJson(json)),
          clock: () => day,
          size: const Size(360, 1600),
        );
        await goTo(tester, c, _ruralLine);
        await tester.tap(find.text('Tarifas'));
        await settle(tester, 5);
        // Until then, what is paid today comes first.
        expect(find.text('Tarifa general'), announced);
        expect(find.text('Desde el 1 de enero'), announced);
        expect(find.text('Subes en'), findsOneWidget);
        expect(
          find.bySemanticsLabel('Conocoto: 65 centavos, reducida 32 centavos'),
          findsOneWidget,
        );
        await tearDownApp(tester);
      }
    });

    testWidgets(
      'lines called like the search go before those that stop there',
      (tester) async {
        final c = await pumpApp(tester, size: const Size(360, 1600));
        await goTo(tester, c, '/lines');
        await tester.enterText(find.byType(TextField), 'ejido');
        await settle(tester, 3);
        final trolley = find.byWidgetPredicate(
          (w) => w is LineTile && w.line.mode == TransitMode.trolebus,
        );
        final byStop = find.text('Por sus paradas');
        expect(
          tester.getTopLeft(trolley).dy,
          lessThan(tester.getTopLeft(byStop).dy),
        );
        expect(find.text('Para en El Ejido'), findsOneWidget);
      },
    );

    testWidgets('a price by stretch says who set it and who to tell', (
      tester,
    ) async {
      final json = _ruralJson();
      for (final l in json['lines'] as List) {
        ((l as Map)['sections'] as Map?)
          ?..['source'] = 'https://example.org/anexo'
          ..['sourceName'] = 'anexo de la ordenanza';
      }
      for (final (day, now) in [
        // A guess is nothing to complain over.
        (DateTime(2026, 12, 31), findsNothing),
        (DateTime(2027), findsOneWidget),
      ]) {
        final c = await pumpApp(
          tester,
          repository: StaticTransitRepository(TransitNetwork.fromJson(json)),
          clock: () => day,
          size: const Size(360, 1600),
        );
        await goTo(tester, c, _ruralLine);
        await tester.tap(find.text('Tarifas'));
        await settle(tester, 5);
        expect(find.text('Precios del anexo de la ordenanza.'), now);
        expect(find.text('Ver los precios publicados'), now);
        await tearDownApp(tester);
      }
    });

    testWidgets('an overcharge goes to whoever set the price', (tester) async {
      for (final (source, where) in const [
        ('anexo de la ordenanza', 'llama a la AMT'),
        ('anexo 1 de la Resolución 020-DIR-2026-ANT', 'escribe a la ANT'),
      ]) {
        final json = _ruralJson();
        final line = (json['lines'] as List).first as Map<String, dynamic>;
        line['mode'] = 'interparroquial';
        (line['sections'] as Map<String, dynamic>)['sourceName'] = source;
        final c = await pumpApp(
          tester,
          repository: StaticTransitRepository(TransitNetwork.fromJson(json)),
          clock: () => DateTime(2027),
          size: const Size(360, 1600),
        );
        await goTo(tester, c, _ruralLine);
        await tester.tap(find.text('Tarifas'));
        await settle(tester, 5);
        expect(find.textContaining(where, findRichText: true), findsOneWidget);
        await tearDownApp(tester);
      }
    });

    testWidgets('the prices by stretch are whole with larger text', (
      tester,
    ) async {
      await loadBodyFont(tester);
      final json = _ruralJson();
      for (final scaler in const [
        TextScaler.noScaling,
        TextScaler.linear(1.25),
        TextScaler.linear(2),
        LargestAndroidText(),
      ]) {
        final c = await pumpApp(
          tester,
          repository: StaticTransitRepository(TransitNetwork.fromJson(json)),
          clock: () => DateTime(2027),
          size: const Size(360, 1600),
          textScaler: scaler,
        );
        await goTo(tester, c, _ruralLine);
        await tester.tap(find.text('Tarifas'));
        await settle(tester, 5);
        for (final text in ['Bajas en', 'General', 'Reducida', 'Conocoto']) {
          expectOneLine(
            tester,
            find.text(text, findRichText: true).last,
            reason: '$text at $scaler',
          );
        }
        expectNoLayoutErrors(tester);
        await tearDownApp(tester);
      }
    });

    testWidgets('says how sure its data is, in its own words', (tester) async {
      final json = jsonDecode(miniNetworkJson()) as Map<String, dynamic>;
      final line = (json['lines'] as List).first as Map<String, dynamic>;
      const notes = 'Recorrido de OpenStreetMap. Horario aproximado.';
      line['notes'] = notes;
      final c = await pumpApp(
        tester,
        repository: StaticTransitRepository(TransitNetwork.fromJson(json)),
        size: const Size(360, 1600),
      );
      await goTo(tester, c, '/lines/${line['id']}');
      await tester.tap(find.text('Horarios'));
      await settle(tester, 5);
      expect(find.text(notes), findsOneWidget);
      expect(find.text('Ver la fuente'), findsOneWidget);
      expect(find.textContaining('https://'), findsNothing);
      await tearDownApp(tester);
    });

    testWidgets('unknown line shows an error', (tester) async {
      final c = await pumpApp(tester);
      await goTo(tester, c, '/lines/nope');
      expect(find.text('Esta línea no existe en los datos.'), findsOneWidget);
      await tearDownApp(tester);
    });
  });

  group('Planner (S9) and profile (S11)', () {
    testWidgets('planner shows saved place and recurring trip', (tester) async {
      final home = Place.point(ccElRecreo, name: 'CC El Recreo');
      final uni = Place.point(epn, name: 'EPN');
      final c = await pumpApp(
        tester,
        prefs: {
          'planner.savedPlaces': jsonEncode([
            {
              'id': 'p1',
              'kind': 'home',
              'label': 'Casa',
              'place': home.toJson(),
            },
          ]),
          'planner.trips': jsonEncode([
            {
              'id': 't1',
              'from': home.toJson(),
              'to': uni.toJson(),
              'days': [1, 2, 3, 4, 5, 6, 7],
              'arriveBy': 8 * 60,
              'criterion': 'fastest',
              'notify': false,
            },
          ]),
        },
      );
      await goTo(tester, c, '/planner');
      expect(find.text('Lugares'), findsOneWidget);
      expect(find.text('Casa'), findsOneWidget);
      expect(find.text('Añadir universidad'), findsOneWidget);
      expect(find.text('CC El Recreo → EPN'), findsOneWidget);
      // "Sal a las …", "Sal mañana …" or "Sal ya" depending on the clock.
      expect(find.textContaining(RegExp(r'^Sal ')), findsOneWidget);
      await tearDownApp(tester);
    });

    testWidgets('long press asks before deleting a saved place', (
      tester,
    ) async {
      final home = Place.point(ccElRecreo, name: 'CC El Recreo');
      final c = await pumpApp(
        tester,
        prefs: {
          'planner.savedPlaces': jsonEncode([
            {
              'id': 'p1',
              'kind': 'home',
              'label': 'Casa',
              'place': home.toJson(),
            },
          ]),
        },
      );
      await goTo(tester, c, '/planner');
      expect(find.text('Nuevo viaje'), findsOneWidget); // FAB → create
      await tester.longPress(find.text('Casa'));
      await settle(tester);
      expect(find.text('¿Eliminar «Casa»?'), findsOneWidget);
      await tester.tap(find.text('Cancelar'));
      await settle(tester);
      expect(find.text('Casa'), findsOneWidget);
      await tester.longPress(find.text('Casa'));
      await settle(tester);
      await tester.tap(find.text('Eliminar'));
      await settle(tester);
      expect(find.text('Casa'), findsNothing);
      expect(find.text('Añadir casa'), findsOneWidget);
      await tearDownApp(tester);
    });

    testWidgets('empty planner shows guidance', (tester) async {
      final c = await pumpApp(tester);
      await goTo(tester, c, '/planner');
      expect(find.textContaining('Guarda un viaje'), findsOneWidget);
      await tearDownApp(tester);
    });

    testWidgets('profile toggles theme and opens data sources', (tester) async {
      final c = await pumpApp(tester);
      await goTo(tester, c, '/profile');
      await tester.tap(find.text('Oscuro'));
      await settle(tester, 5);
      expect(c.read(settingsProvider).themeMode, ThemeMode.dark);
      await tester.scrollUntilVisible(
        find.text('Fuentes de datos y licencias'),
        200,
      );
      await tester.ensureVisible(find.text('Fuentes de datos y licencias'));
      await settle(tester, 5);
      await tester.tap(find.text('Fuentes de datos y licencias'));
      await settle(tester);
      final page = find
          .descendant(
            of: find.byType(DataSourcesScreen),
            matching: find.byType(Scrollable),
          )
          .first;
      for (final t in [
        // Whose map it is, before the long list of the press.
        MapSource.openMapTiles.label,
        MapSource.esri.label,
        'Fixture manual',
        'example.org, consultado el 16\u00A0nov\u00A02026',
      ]) {
        await tester.scrollUntilVisible(find.text(t), 120, scrollable: page);
        expect(find.text(t), findsOneWidget);
      }
      await tearDownApp(tester);
    });

    testWidgets('the real sources name the site, not its address', (
      tester,
    ) async {
      final net = TransitNetwork.fromJson(
        jsonDecode(File('assets/data/transit_uio.json').readAsStringSync())
            as Map<String, Object?>,
      );
      final c = await pumpApp(tester, repository: StaticTransitRepository(net));
      await goTo(tester, c, '/profile/sources');
      final page = find.byType(Scrollable).last;
      for (final s in net.meta.sources) {
        final row = find.widgetWithText(ListTile, s.name);
        await tester.scrollUntilVisible(row, 200, scrollable: page);
        // Its numbers are read well, too.
        await settle(tester, 1);
        expect(find.textContaining('://'), findsNothing);
        expect(
          find.descendant(
            of: row,
            matching: find.textContaining(
              RegExp(r'^[a-z.-]+\.[a-z]+, consultado el \d'),
            ),
          ),
          findsOneWidget,
          reason: s.name,
        );
      }
      await tearDownApp(tester);
    });
  });

  group('Accessibility & themes', () {
    const screens = [
      '/',
      '/lines',
      '/lines/metro_l1',
      '/planner',
      '/profile',
      '/profile/sources',
    ];

    for (final loc in screens) {
      testWidgets('no overflow at textScaler 2.0 on 360×800: $loc', (
        tester,
      ) async {
        final c = await pumpApp(tester, textScale: 2);
        await goTo(tester, c, loc);
        expectNoLayoutErrors(tester);
        await tearDownApp(tester);
      });
    }

    for (final loc in ['/search', '/onboarding']) {
      testWidgets('no overflow at textScaler 2.0 on 360×800: $loc', (
        tester,
      ) async {
        final c = await pumpApp(tester, textScale: 2);
        await pushTo(tester, c, loc);
        expectNoLayoutErrors(tester);
        await tearDownApp(tester);
      });
    }

    for (final suffix in ['', '/0']) {
      testWidgets('no overflow at textScaler 2.0: routes$suffix', (
        tester,
      ) async {
        final c = await pumpApp(tester, textScale: 2);
        await pushTo(tester, c, routesLocation(suffix));
        expectNoLayoutErrors(tester);
        await tearDownApp(tester);
      });
    }

    for (final loc in [
      ...screens,
      '/search',
      '/onboarding',
      routesLocation(),
      routesLocation('/0'),
    ]) {
      final name = Uri.parse(loc).path;
      testWidgets('no overflow with the largest text of Android: $name', (
        tester,
      ) async {
        final c = await pumpApp(tester, textScaler: const LargestAndroidText());
        await (screens.contains(loc) ? goTo : pushTo)(tester, c, loc);
        expectNoLayoutErrors(tester);
        await tearDownApp(tester);
      });
    }

    testWidgets('the help of the search is read whole with the largest text', (
      tester,
    ) async {
      final c = await pumpApp(
        tester,
        size: const Size(360, 760),
        textScaler: const LargestAndroidText(),
      );
      await loadBodyFont(tester);
      await pushTo(tester, c, '/search');
      final help = tester.renderObject<RenderParagraph>(
        find.descendant(
          of: find.text('Escribe desde dónde sales'),
          matching: find.byType(RichText),
        ),
      );
      expect(help.didExceedMaxLines, isFalse);
      await tearDownApp(tester);
    });

    testWidgets('the results keep their room with the largest text', (
      tester,
    ) async {
      final c = await pumpApp(tester, textScale: 2);
      await pushTo(tester, c, routesLocation());
      expect(tester.getSize(find.byType(AppBar).last).height, lessThan(81));
      expectNoLayoutErrors(tester);
      await tearDownApp(tester);
    });

    testWidgets('from a line to another, the page starts over', (tester) async {
      final [first, ..., last] = miniNetwork().lines;
      final c = await pumpApp(tester);
      await goTo(tester, c, '/lines/${first.id}');
      await tester.tap(find.text('Tarifas'));
      await settle(tester);
      await goTo(tester, c, '/lines/${last.id}');
      final page = find.byType(LineDetailScreen);
      final tabs = DefaultTabController.of(
        tester.element(
          find.descendant(of: page, matching: find.byType(TabBar)),
        ),
      );
      expect(tabs.index, 0);
      final map = MapCamera.of(
        tester.element(
          find.descendant(of: page, matching: find.byType(ModeLinesLayer)),
        ),
      );
      expect(last.shape, isNotEmpty);
      expect(last.shape.every(map.visibleBounds.contains), isTrue);
      await tearDownApp(tester);
    });

    testWidgets('the tabs of a line keep their whole names', (tester) async {
      await loadBodyFont(tester);
      final c = await pumpApp(tester, textScale: 2);
      await goTo(tester, c, _ruralLine);
      for (final tab in ['Paradas', 'Horarios', 'Tarifas']) {
        final name = tester.renderObject<RenderParagraph>(
          find.descendant(of: find.byType(Tab), matching: find.text(tab)),
        );
        expect(
          name.size.width,
          greaterThanOrEqualTo(name.getMaxIntrinsicWidth(double.infinity)),
          reason: tab,
        );
      }
      await tearDownApp(tester);
    });

    testWidgets('no overflow at textScaler 2.0: trip and its bar', (
      tester,
    ) async {
      final c = await pumpApp(tester, textScale: 2);
      await startTrip(tester, c);
      expectNoLayoutErrors(tester);
      await tester.binding.handlePopRoute();
      await settle(tester);
      expect(find.byType(LiveTripBar), findsOneWidget);
      expectNoLayoutErrors(tester);
      await tearDownApp(tester);
    });

    testWidgets('dark mode renders home and results', (tester) async {
      final c = await pumpApp(tester, themeMode: ThemeMode.dark);
      final ctx = tester.element(find.text('¿A dónde vas?'));
      expect(Theme.of(ctx).brightness, Brightness.dark);
      await pushTo(tester, c, routesLocation());
      expect(find.byType(RouteCard), findsWidgets);
      expectNoLayoutErrors(tester);
      await tearDownApp(tester);
    });

    testWidgets('main tap targets are at least 48dp', (tester) async {
      await pumpApp(tester);
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await tearDownApp(tester);
    });
  });

  group('Map UX (Google Maps / Waze)', () {
    testWidgets('the layers sheet toggles the traffic layer and persists', (
      tester,
    ) async {
      final c = await pumpApp(tester);
      expect(c.read(mapLayersProvider).traffic, isFalse);
      await tester.tap(find.byTooltip('Capas y tipo de mapa'));
      await settle(tester, 10);
      // The other layers stay where they are, for the next tap.
      final stops = tester.getCenter(find.text('Paradas'));
      await tester.tap(find.text('Tráfico'));
      await settle(tester, 10);
      expect(tester.getCenter(find.text('Paradas')), stops);
      await tester.tapAt(const Offset(20, 20)); // closes the sheet
      await settle(tester, 10);
      expect(c.read(mapLayersProvider).traffic, isTrue);
      expect(find.byType(EstimatedTrafficLayer), findsOneWidget);
      expect(find.textContaining('Tráfico estimado'), findsOneWidget);
      expect(find.text('Tráfico ahora'), findsOneWidget);
      final sp = c.read(sharedPreferencesProvider);
      expect(sp.getBool('map.traffic'), isTrue);
      expectNoLayoutErrors(tester);
      await tearDownApp(tester);
    });

    testWidgets('the map types keep their whole name with larger text', (
      tester,
    ) async {
      await loadBodyFont(tester);
      for (final scale in [1.0, 1.25, 1.6, 2.0]) {
        await pumpApp(tester, textScale: scale);
        await tester.tap(find.byTooltip('Capas y tipo de mapa'));
        await settle(tester, 10);
        for (final type in MapBaseType.values) {
          expectOneLine(
            tester,
            find.text(type.label),
            reason: '$type at $scale',
          );
        }
        expectNoLayoutErrors(tester);
        await tearDownApp(tester);
      }
    });

    testWidgets('layers sheet switches map type', (tester) async {
      final c = await pumpApp(tester);
      await tester.tap(find.byTooltip('Capas y tipo de mapa'));
      await settle(tester, 10);
      expect(find.text('Tipo de mapa'), findsOneWidget);
      expect(find.text('Detalles del mapa'), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('Mapa Satélite'));
      await settle(tester, 5);
      expect(c.read(mapLayersProvider).base, MapBaseType.satelite);
      await tester.tap(find.bySemanticsLabel(RegExp('^Paradas')));
      await settle(tester, 5);
      expect(c.read(mapLayersProvider).stops, isFalse);
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      expectNoLayoutErrors(tester);
      await tearDownApp(tester);
    });

    testWidgets('the clock of the phone reads over the satellite photo', (
      tester,
    ) async {
      Brightness? icons() => SystemChrome.latestStyle?.statusBarIconBrightness;
      final c = await pumpApp(tester);
      expect(icons(), Brightness.dark);
      c.read(mapLayersProvider.notifier).setBase(MapBaseType.satelite);
      await settle(tester);
      expect(icons(), Brightness.light);
      await pushTo(tester, c, '/profile');
      expect(icons(), Brightness.dark);
      await tearDownApp(tester);
    });

    testWidgets('a route for another day says which one', (tester) async {
      final link = RouteQuery(
        origin: Place.point(ccElRecreo, name: 'CC El Recreo'),
        destination: Place.point(epn, name: 'EPN'),
        departAt: DateTime(2026, 3, 9, 7, 9),
      );
      final c = await pumpApp(tester, clock: () => DateTime(2026, 3, 6, 20));
      await pushTo(tester, c, link.location());
      expect(
        find.text('El lunes a las 07:09 desde CC El Recreo'),
        findsOneWidget,
      );
      await pushTo(tester, c, link.location('/0'));
      expect(
        find.textContaining(RegExp(r'^Llegas el lunes a las 0[78]:')),
        findsOneWidget,
      );
      await tearDownApp(tester);
    });

    testWidgets('a route from here waits for the GPS, and says so without it', (
      tester,
    ) async {
      const link = '/routes?from=here&to=-0.2985,-78.5553&toName=Quitumbe';
      var c = await pumpApp(
        tester,
        locationService: FakeLocationService(
          current_: LocationStatus.granted,
          position: ccElRecreo,
        ),
      );
      await pushTo(tester, c, link);
      expect(find.textContaining('Desde tu ubicación'), findsOneWidget);
      await tearDownApp(tester);

      c = await pumpApp(
        tester,
        locationService: FakeLocationService(
          current_: LocationStatus.granted,
          failCurrent: true,
        ),
      );
      await pushTo(tester, c, link);
      await settle(tester, 80);
      expect(find.text('No encontramos tu ubicación.'), findsOneWidget);
      await tester.tap(find.text('Escribir desde dónde salgo'));
      await settle(tester);
      expect(find.byType(SearchScreen), findsOneWidget);
      final draft = c.read(tripDraftProvider);
      expect(draft.origin, isNull);
      expect(draft.destination?.name, 'Quitumbe');
      expectNoLayoutErrors(tester);
      await tearDownApp(tester);
    });

    testWidgets('locate button follows the rider after the first fix', (
      tester,
    ) async {
      await pumpApp(
        tester,
        locationService: FakeLocationService(
          current_: LocationStatus.granted,
          position: ccElRecreo,
        ),
      );
      await settle(tester, 20);
      expect(find.byTooltip('Siguiendo tu ubicación'), findsOneWidget);
      expect(find.bySemanticsLabel('Tu ubicación'), findsOneWidget);
      await tearDownApp(tester);
    });

    testWidgets('"No pasa" asks which line where several stop', (tester) async {
      final net = miniNetwork();
      final metro = net.lineById['metro_l1']!;
      final json = miniNetworkJson().replaceAll('"metro_l1"', '"otra"');
      final stop = net.stopsOf(metro).first;
      final c = await pumpApp(
        tester,
        repository: StaticTransitRepository(
          TransitNetwork(
            stops: net.stops,
            lines: [metro, TransitNetwork.parse(json).lineById['otra']!],
          ),
        ),
      );
      final context = tester.element(find.byType(NavigationBar));
      unawaited(showReportSheet(context, position: stop.position));
      await settle(tester, 10);
      await tester.tap(find.text('No pasa'));
      await settle(tester, 5);
      expect(find.text('¿Cuál es la que no pasa?'), findsOneWidget);
      expect(c.read(reportsControllerProvider).pending, isEmpty);
      await tearDownApp(tester);
    });

    testWidgets('"No pasa" asks how long the rider has waited', (tester) async {
      await pumpApp(tester);
      await tester.tap(find.byTooltip('Reportar lo que pasa con tu bus'));
      await settle(tester, 10);
      expect(find.bySemanticsLabel('Reportar Accidente'), findsOneWidget);
      expect(find.bySemanticsLabel('Reportar Vía cerrada'), findsOneWidget);
      await tester.tap(find.text('No pasa'));
      await settle(tester, 5);
      // Only one line stops here, so there is nothing else to ask.
      expect(find.text('¿Cuánto llevas esperando?'), findsOneWidget);
      expectNoLayoutErrors(tester);
      await tearDownApp(tester);
    });
  });
}
