import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:muevete_uio/app.dart';
import 'package:muevete_uio/core/geo/geo.dart';
import 'package:muevete_uio/core/widgets/adaptive.dart';
import 'package:muevete_uio/core/widgets/formatters.dart';
import 'package:muevete_uio/data/repositories/transit_repository.dart';
import 'package:muevete_uio/features/map/application/location_controller.dart';
import 'package:muevete_uio/features/routing/application/places.dart';
import 'package:muevete_uio/features/routing/application/route_query.dart';
import 'package:muevete_uio/features/routing/application/trip_progress.dart';
import 'package:muevete_uio/features/routing/domain/itinerary.dart';
import 'package:muevete_uio/features/routing/presentation/trip_mode_screen.dart';
import 'package:muevete_uio/features/routing/presentation/widgets/live_trip_bar.dart';
import 'package:muevete_uio/features/tracking/application/live_trip.dart';
import 'package:muevete_uio/features/tracking/application/trip_follower.dart';

import '../fixtures/crossing.dart';
import '../fixtures/fixtures.dart';
import '../fixtures/straight_trip.dart';
import 'harness.dart';

/// The trip belongs to no screen: going back leaves it running.
void main() {
  late DateTime now;
  late FakeTripAlerts alerts;
  late FakeLocationService service;
  late StreamController<LocationFix> fixes;

  setUp(() {
    now = monday(10);
    alerts = FakeTripAlerts();
    fixes = StreamController<LocationFix>();
    service = FakeLocationService(
      current_: LocationStatus.granted,
      position: epn,
      fixes: fixes.stream,
    );
  });
  tearDown(() => fixes.close());

  final crossing = StaticTransitRepository(crossingNetwork());

  Future<ProviderContainer> open(
    WidgetTester tester, {
    Size? size,
    TransitRepository? repository,
    TextScaler? textScaler,
  }) => pumpApp(
    tester,
    textScaler: textScaler,
    size: size ?? const Size(360, 800),
    repository: repository,
    locationService: service,
    alerts: alerts,
    clock: () => now,
  );

  Future<void> at(WidgetTester tester, LatLng p) async {
    for (var i = 0; i < 4; i++) {
      now = now.add(const Duration(minutes: 1));
      fixes.add(LocationFix(p, accuracy: 5, time: now));
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  final bar = find.descendant(
    of: find.byType(LiveTripBar),
    matching: find.byType(InkWell),
  );

  testWidgets('back leaves the trip running, with its warnings', (
    tester,
  ) async {
    final c = await open(tester);
    expect(bar, findsNothing);
    final trip = await startTrip(tester, c);
    final ride = trip.itinerary.legs.firstWhere((l) => l.line != null);
    final stops = [ride.from, ...ride.intermediate, ride.to];
    await at(tester, stops.first.position);

    await tester.binding.handlePopRoute();
    await settle(tester);
    expect(find.byType(TripModeScreen), findsNothing);
    expect(currentLocation(c), '/');
    expect(c.read(liveTripProvider), same(trip));
    expect(service.keptAlive, isTrue);
    expect(bar, findsOneWidget);

    // On another tab, and behind a screen without the bar.
    await tester.tap(find.text('Líneas'));
    await settle(tester);
    expect(bar, findsOneWidget);
    await pushTo(tester, c, '/search');
    for (final s in stops.skip(1).take(stops.length - 2)) {
      await at(tester, s.position);
    }
    expect(alerts.shown.last, (TripCue.getOff, vibrate: true));

    c.read(routerProvider).pop();
    await settle(tester);
    expect(
      tester
          .widget<Material>(
            find
                .descendant(
                  of: find.byType(LiveTripBar),
                  matching: find.byType(Material),
                )
                .first,
          )
          .color,
      Theme.of(tester.element(bar)).colorScheme.secondaryContainer,
    );
    await tester.tap(bar);
    await settle(tester);
    expect(find.text('En la próxima parada'), findsOneWidget);
    expect(alerts.shown, isEmpty, reason: 'the card says it');

    // Back to the tab it was opened from.
    await tester.tap(find.byTooltip('Minimizar el viaje'));
    await settle(tester);
    expect(currentLocation(c), '/lines');
    expect(c.read(liveTripProvider), same(trip));
    await tearDownApp(tester);
  });

  group('A trip that has not begun', () {
    /// From El Recreo to the EPN, at [departAt].
    RouteQuery later(DateTime departAt) =>
        RouteQuery.fromParams(Uri.parse(routesLocation()).queryParameters)!
            .leavingAt(departAt);

    testWidgets('says when and how far, and guides once it is time', (
      tester,
    ) async {
      final c = await open(tester);
      // The rider is still where the trip ends.
      final trip = await startTrip(tester, c, later(monday(12)));
      await at(tester, epn);
      await settle(tester);
      final leaves = Fmt.when(trip.itinerary.departAt, now);
      expect(trip.early, isTrue);
      expect(find.text('Este viaje sale $leaves'), findsOneWidget);
      expect(find.textContaining('Empieza a '), findsOneWidget);
      expect(find.text('Ya estoy ahí'), findsNothing, reason: 'the GPS knows');
      expect(alerts.shown, isEmpty);
      final chosen = trip.itinerary;

      // The bar says the same.
      await tester.binding.handlePopRoute();
      await settle(tester);
      expect(
        find.descendant(
          of: find.byType(LiveTripBar),
          matching: find.text('Este viaje sale $leaves'),
        ),
        findsOneWidget,
      );
      expect(trip.itinerary, same(chosen), reason: 'nothing to plan again');

      // Where it begins, there is something to follow.
      await at(tester, ccElRecreo);
      await settle(tester);
      expect(trip.early, isFalse);
      expect(find.textContaining('Este viaje sale'), findsNothing);
      await tearDownApp(tester);
    });

    testWidgets('shown to somebody, it runs on its own route', (tester) async {
      final c = await open(tester);
      final trip = await startTrip(tester, c, later(monday(12)));
      await at(tester, epn);
      expect(trip.position, epn);

      trip.simulate(true);
      expect(trip.early, isFalse);
      expect(trip.position, trip.itinerary.legs.first.from.position);
      await at(tester, epn);
      await tester.pump(const Duration(seconds: 5));
      expect(trip.step, greaterThan(0));
      expect(trip.gps.value, isNull, reason: 'the phone is not on this trip');
      expect(trip.position, trip.plan.steps[trip.step - 1].target.position);

      trip.simulate(false);
      await at(tester, epn);
      expect(trip.gps.value, epn);
      await tearDownApp(tester);
    });

    testWidgets('without signal, its button begins it', (tester) async {
      final c = await open(tester);
      final trip = await startTrip(tester, c, later(monday(12)));
      await at(tester, epn);
      await settle(tester);
      now = now.add(const Duration(minutes: 2));
      await tester.pump(const Duration(seconds: 6));
      await tester.tap(find.text('Ya estoy ahí'));
      await settle(tester);
      expect(trip.early, isFalse);
      expect(find.textContaining('Este viaje sale'), findsNothing);
      await tearDownApp(tester);
    });

    testWidgets('who is already there reads when it leaves', (tester) async {
      final c = await open(tester);
      final trip = await startTrip(tester, c, later(monday(12)));
      await at(tester, ccElRecreo);
      await settle(tester);
      final leaves = Fmt.when(trip.itinerary.departAt, now);
      expect(trip.early, isFalse);
      expect(trip.leavesLater, 'Sale $leaves');
      expect(find.text('Sale $leaves'), findsOneWidget);
      await tearDownApp(tester);
    });

    testWidgets('fits with the largest letters', (tester) async {
      final c = await open(
        tester,
        size: const Size(320, 640),
        textScaler: const LargestAndroidText(),
      );
      await startTrip(tester, c, later(monday(12)));
      await at(tester, epn);
      await settle(tester);
      expectNoLayoutErrors(tester);
      await tester.binding.handlePopRoute();
      await settle(tester);
      expectNoLayoutErrors(tester);
      await tearDownApp(tester);
    });
  });

  testWidgets('only its button ends it', (tester) async {
    final c = await open(tester);
    await startTrip(tester, c);
    await tester.tap(find.text('Terminar viaje'));
    await settle(tester);
    expect(currentLocation(c), '/');
    expect(c.read(liveTripProvider), isNull);
    expect(service.keptAlive, isFalse);
    expect(bar, findsNothing);
    // Nothing to show any more.
    await goTo(tester, c, LiveTrip.link);
    expect(currentLocation(c), '/');
    await tearDownApp(tester);
  });

  testWidgets('its route offers to go back to it, another one replaces it', (
    tester,
  ) async {
    final c = await open(tester);
    final trip = await startTrip(tester, c);
    await tester.binding.handlePopRoute();
    await settle(tester);

    await pushTo(tester, c, trip.query.location('/0'));
    await tester.tap(find.text('Volver al viaje'));
    await settle(tester);
    expect(c.read(liveTripProvider), same(trip));
    expect(find.byType(TripModeScreen), findsOneWidget);

    final back = RouteQuery(
      origin: trip.query.destination,
      destination: trip.query.origin,
      departAt: trip.query.departAt,
    );
    await pushTo(tester, c, back.location('/0'));
    await tester.tap(find.text('Iniciar viaje'));
    await settle(tester);
    final next = c.read(liveTripProvider)!;
    expect(next, isNot(same(trip)));
    expect(service.keptAlive, isTrue);
    expect(find.textContaining(next.instruction.title), findsWidgets);
    await tester.binding.handlePopRoute();
    await settle(tester);
    expect(currentLocation(c), '/');
    await tearDownApp(tester);
  });

  testWidgets('back once there ends it', (tester) async {
    final c = await open(tester);
    final trip = await startTrip(tester, c);
    while (!trip.done) {
      trip.advance();
    }
    await settle(tester);
    expect(find.text('Llegaste a tu destino'), findsOneWidget);
    expect(trip.itinerary.cost, greaterThan(0));
    expect(
      find.textContaining('Pagaste ${Fmt.money(trip.itinerary.cost)} y camin'),
      findsOneWidget,
    );
    await tester.binding.handlePopRoute();
    await settle(tester);
    expect(c.read(liveTripProvider), isNull);
    expect(currentLocation(c), '/');
    await tearDownApp(tester);
  });

  testWidgets('forgotten in a pocket, it ends by itself', (tester) async {
    final c = await open(tester);
    await startTrip(tester, c);
    now = now.add(const Duration(hours: 1, minutes: 59));
    await tester.pump(const Duration(seconds: 6));
    expect(c.read(liveTripProvider), isNotNull);
    now = now.add(const Duration(minutes: 2));
    await tester.pump(const Duration(seconds: 6));
    expect(c.read(liveTripProvider), isNull);
    await settle(tester);
    expect(service.keptAlive, isFalse);
    expect(currentLocation(c), '/');
    await tearDownApp(tester);
  });

  testWidgets('past the stop to get off at, the card and the bar say so', (
    tester,
  ) async {
    final c = await open(tester);
    final trip = await startTrip(tester, c);
    final ride = trip.itinerary.legs.lastWhere((l) => l.line != null);
    final path = ride.path;
    LatLng beyond(double meters) {
      final a = path[path.length - 2], b = path.last;
      final k = 1 + meters / const Distance().as(LengthUnit.Meter, a, b);
      return LatLng(
        a.latitude + (b.latitude - a.latitude) * k,
        a.longitude + (b.longitude - a.longitude) * k,
      );
    }

    // Aboard to the end and on, at 10 m/s.
    while (trip.follower.current?.kind != TripStepKind.ride ||
        trip.follower.current!.legIndex != trip.itinerary.legs.indexOf(ride)) {
      trip.advance();
    }
    for (var d = -600.0; d < 420; d += 20) {
      now = now.add(const Duration(seconds: 2));
      fixes.add(LocationFix(beyond(d), accuracy: 5, time: now));
      await tester.pump(const Duration(milliseconds: 20));
    }
    await settle(tester, 3);
    expect(trip.follower.missed, isNotNull);
    expect(find.text('Bájate en la próxima parada'), findsOneWidget);
    expect(find.textContaining('Te pasaste de '), findsOneWidget);
    await tester.binding.handlePopRoute();
    await settle(tester, 6);
    expect(find.text('Bájate en la próxima parada'), findsOneWidget);
    await tearDownApp(tester);
  });

  testWidgets('on the bus that goes the other way, the plan begins on it', (
    tester,
  ) async {
    final c = await open(tester, repository: crossing);
    final way = RouteQuery(
      origin: Place.point(metres(-80, 3000), name: 'Casa'),
      destination: Place.point(metres(0, 6000), name: 'El norte'),
      departAt: now,
    ).location();
    final trip = await startTrip(
      tester,
      c,
      RouteQuery.fromParams(Uri.parse(way).queryParameters),
    );
    Future<void> go(LatLng a, LatLng b, double speed) async {
      final seconds = (GeoUtils.haversine(a, b) / speed).ceil();
      for (var s = 2; s <= seconds; s += 2) {
        now = now.add(const Duration(seconds: 2));
        fixes.add(
          LocationFix(GeoUtils.lerp(a, b, s / seconds), accuracy: 5, time: now),
        );
        await tester.pump(const Duration(milliseconds: 20));
      }
    }

    await go(metres(-80, 3000), metres(0, 3000), 1.3);
    expect(trip.follower.current?.kind, TripStepKind.board);
    await tester.binding.handlePopRoute();
    await settle(tester);
    final shown = <(String, String)>{};
    trip.addListener(() {
      final now = trip.instruction;
      shown.add((now.title, now.subtitle));
    });
    await go(metres(0, 3000), metres(0, 2650), 8);
    expect(
      shown,
      contains((
        'Bájate en la próxima parada',
        'Parece que vas en sentido contrario',
      )),
      reason: 'until there is a plan',
    );
    expect(trip.follower.wrongBus, TripCue.backwards);
    expect(trip.itinerary.startsAboard, isTrue);
    expect(alerts.shown.last.$1, TripCue.backwards);

    await tester.tap(bar);
    await settle(tester, 6);
    expect(tester.takeException(), isNull);
    expect(find.text('Bájate en n5'), findsOneWidget);
    expect(find.text('Parece que vas en sentido contrario'), findsOneWidget);
    expect(find.textContaining('Tu ubicación'), findsNothing);
    await tearDownApp(tester);
  });

  testWidgets('on a vehicle that is no bus, nobody is sent to walk until they '
      'get off', (tester) async {
    final c = await open(tester, repository: crossing);
    final way = RouteQuery(
      origin: Place.point(metres(-80, 3000), name: 'Casa'),
      destination: Place.point(metres(0, 6000), name: 'El norte'),
      departAt: now,
    ).location();
    final trip = await startTrip(
      tester,
      c,
      RouteQuery.fromParams(Uri.parse(way).queryParameters),
    );
    final planned = trip.itinerary;
    Future<void> go(LatLng a, LatLng b, double speed) async {
      final seconds = (GeoUtils.haversine(a, b) / speed).ceil();
      for (var s = 2; s <= seconds; s += 2) {
        now = now.add(const Duration(seconds: 2));
        fixes.add(
          LocationFix(GeoUtils.lerp(a, b, s / seconds), accuracy: 5, time: now),
        );
        await tester.pump(const Duration(milliseconds: 20));
      }
    }

    // A taxi, by a street without buses.
    await go(metres(-80, 3000), metres(-1500, 3000), 8);
    await go(metres(-1500, 3000), metres(-1500, 3400), 8);
    expect(trip.itinerary, same(planned));
    expect(trip.noWay, isTrue);
    await settle(tester, 3);
    expect(find.text('Te saliste de la ruta. Buscar otra'), findsOneWidget);

    await go(metres(-1500, 3400), metres(-1500, 3520), 1.3);
    expect(trip.itinerary, isNot(same(planned)));
    expect(trip.noWay, isFalse);
    expect(trip.itinerary.legs.first.type, LegType.walk);
    await tearDownApp(tester);
  });

  testWidgets('beside the rail on a wide screen', (tester) async {
    final c = await open(tester, size: const Size(1000, 700));
    await startTrip(tester, c);
    await tester.binding.handlePopRoute();
    await settle(tester);
    expect(AppBreakpoints.isWide(tester.element(bar)), isTrue);
    expect(bar, findsOneWidget);
    expectNoLayoutErrors(tester);
    await tearDownApp(tester);
  });
}
