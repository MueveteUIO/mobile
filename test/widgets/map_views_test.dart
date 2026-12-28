import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:muevete_uio/core/geo/geo.dart';
import 'package:muevete_uio/data/models/models.dart';
import 'package:muevete_uio/features/lines/presentation/line_map_screen.dart';
import 'package:muevete_uio/features/map/vector/map_style.dart';
import 'package:muevete_uio/features/planner/application/saved_places.dart';
import 'package:muevete_uio/features/routing/application/other_ways.dart';
import 'package:muevete_uio/features/routing/application/places.dart';
import 'package:muevete_uio/features/routing/application/route_query.dart';
import 'package:muevete_uio/features/routing/presentation/itinerary_detail_screen.dart';

import '../fixtures/fixtures.dart';
import 'fake_map_engine.dart';
import 'harness.dart';

/// The maps of a phone in every page that has one.

final _library = SavedPlace(
  id: 'p1',
  kind: SavedPlaceKind.other,
  label: 'Biblioteca',
  place: Place.point(epn, name: 'EPN'),
);

/// The images of the map are drawn outside the clock of the tests, one after
/// the other: waits until what is expected of them is [there].
Future<void> _draw(WidgetTester tester, bool Function() there) async {
  for (var i = 0; i < 600 && !there(); i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 5)),
    );
    await tester.pump(const Duration(milliseconds: 20));
  }
  expect(there(), isTrue, reason: 'It was never drawn');
}

/// The maps on [location], the one of the page on top the last, once it has
/// drawn [sources].
Future<List<FakeMapEngine>> _open(
  WidgetTester tester, {
  String? location,
  required List<String> sources,
}) async {
  final maps = FakeMapEngine.installEach();
  final c = await pumpApp(
    tester,
    vectorMaps: true,
    prefs: {
      'planner.savedPlaces': jsonEncode([_library.toJson()]),
    },
  );
  if (location != null) await pushTo(tester, c, location);
  await _draw(
    tester,
    () => sources.every((s) => maps.last.featuresOf(s).isNotEmpty),
  );
  return maps;
}

List<Object?> _names(FakeMapEngine engine, String source) => [
  for (final f in engine.featuresOf(source)) (f['properties'] as Map)['name'],
];

void main() {
  testWidgets('home has the places of this person, and they open', (
    tester,
  ) async {
    final engine = (await _open(tester, sources: ['places'])).last;
    expect(_names(engine, 'places'), ['Biblioteca']);
    engine.touch('places', 'p1');
    await settle(tester);
    expect(find.text('Biblioteca'), findsWidgets);
    expect(find.text('Ir aquí'), findsOneWidget);
    await tearDownApp(tester);
  });

  testWidgets('home opens where the phone is, not downtown', (tester) async {
    final maps = FakeMapEngine.installEach();
    final here = miniNetwork().stopById['metro_san_francisco']!.position;
    await pumpApp(tester, vectorMaps: true, openingPlace: here);
    expect(maps.last.opened, (here.latitude, here.longitude, 16.0));
    // The lines of the nearest stop lead before any fix comes.
    await _draw(tester, () => maps.last.featuresOf('near').isNotEmpty);
    expect(maps.last.featuresOf('near'), hasLength(1));
    await tearDownApp(tester);
  });

  testWidgets('without a place it opens on the whole city', (tester) async {
    final maps = FakeMapEngine.installEach();
    await pumpApp(tester, vectorMaps: true);
    const center = QuitoGeo.center;
    expect(maps.last.opened, (center.latitude, center.longitude, 14.0));
    await tearDownApp(tester);
  });

  testWidgets('the sign of a line opens the line', (tester) async {
    final engine = (await _open(tester, sources: ['signs'])).last;
    final signed = engine.featuresOf('signs');
    expect([for (final f in signed) f['id']], contains('metro_l1'));
    engine.touch('signs', 'metro_l1');
    await settle(tester);
    expect(find.byTooltip('Ampliar el mapa'), findsOneWidget);
    await tearDownApp(tester);
  });

  testWidgets('choosing a point shows the network and says where it is', (
    tester,
  ) async {
    final engine = (await _open(
      tester,
      location: '/pick',
      sources: ['stops', 'places'],
    )).last;
    expect(engine.featuresOf('stops'), isNotEmpty);
    expect(_names(engine, 'places'), ['Biblioteca']);
    expect(find.text('Elegir este punto'), findsOneWidget);
    expectNoLayoutErrors(tester);
    await tearDownApp(tester);
  });

  testWidgets('no line covers the names of the map', (tester) async {
    final maps = FakeMapEngine.installEach();
    final c = await pumpApp(tester, vectorMaps: true);
    void under(FakeMapEngine map) {
      for (final line in map.lines.keys) {
        var below = map.lines[line];
        while (map.lines.containsKey(below)) {
          below = map.lines[below];
        }
        expect(below, firstLabelLayer, reason: line);
      }
    }

    await _draw(tester, () => maps.last.lines.containsKey('lines-bus'));
    under(maps.last);
    await pushTo(tester, c, '/lines/metro_l1/map');
    await _draw(tester, () => maps.last.lines.containsKey('route-line'));
    under(maps.last);
    await startTrip(tester, c);
    await _draw(tester, () => maps.last.lines.containsKey('trip-ahead'));
    under(maps.last);
    await tearDownApp(tester);
  });

  testWidgets('another way on the map of a route takes its place', (
    tester,
  ) async {
    final maps = FakeMapEngine.installEach();
    final c = await pumpApp(tester, vectorMaps: true);
    final from = Uri.parse(routesLocation()).queryParameters;
    final q = RouteQuery.fromParams(from)!;
    await pushTo(tester, c, q.location('/0'));
    await _draw(tester, () => maps.last.featuresOf('route').isNotEmpty);
    final options = c.read(routeOptionsProvider(q.base)).requireValue;
    final others = c.read(otherWaysProvider((query: q.base, index: 0)));
    expect(others, isNotEmpty, reason: '${options.length} options');
    await _draw(
      tester,
      () => maps.last.featuresOf('route-ways-tags').length == others.length,
    );
    final opened = maps.length;
    maps.last.touch('route-ways-tags', '0');
    await settle(tester);
    expect(
      tester
          .widget<ItineraryDetailScreen>(find.byType(ItineraryDetailScreen))
          .index,
      others.first.index,
    );
    // On the same map, and the first one is now among the others.
    expect(maps, hasLength(opened));
    expectNoLayoutErrors(tester);
    await tearDownApp(tester);
  });

  group('The map of a line', () {
    testWidgets('small, names only the ends; whole, every station', (
      tester,
    ) async {
      final maps = await _open(
        tester,
        location: '/lines/metro_l1',
        sources: ['route-stops'],
      );
      final small = _names(maps.last, 'route-stops');
      expect(small.whereType<String>(), hasLength(2));
      expect(small.first, isNotNull);
      expect(small.last, isNotNull);

      await tester.tap(find.byTooltip('Ampliar el mapa'));
      await settle(tester);
      expect(find.byType(LineMapScreen), findsOneWidget);
      await _draw(tester, () => maps.last.featuresOf('route-stops').isNotEmpty);
      final whole = _names(maps.last, 'route-stops');
      expect(whole.whereType<String>(), hasLength(small.length));

      maps.last.touch('route-stops', '0');
      await settle(tester);
      expect(find.byType(BottomSheet), findsOneWidget);
      expect(find.text('${whole.first}'), findsWidgets);
      await tearDownApp(tester);
    });

    testWidgets('names make way for the route', (tester) async {
      final engine = (await _open(
        tester,
        location: '/lines/metro_l1/map',
        sources: ['route-stops'],
      )).last;
      // Its place is taken before those of the city's names, not before its
      // own signs; the stretches on foot come before everything. Up close, not
      // before the names of its streets, which are the city's last ones.
      final layers = engine.symbols.where((l) => l.startsWith('route-'));
      expect(layers.take(2), ['route-clear-near-route', 'route-clear-route']);
      expect(layers, contains('route-signs'));
      expect(layers.last, 'route-clear-walks-route');
      await tearDownApp(tester);
    });

    testWidgets('turns around', (tester) async {
      final line = miniNetwork().lines.firstWhere(
        (l) => l.mode == TransitMode.metro,
      );
      final engine = (await _open(
        tester,
        location: LineMapScreen.location(line, false),
        sources: ['route-stops'],
      )).last;
      final out = _names(engine, 'route-stops');
      await tester.tap(find.text('Hacia ${out.first}'));
      await _draw(
        tester,
        () => _names(engine, 'route-stops').firstOrNull == out.last,
      );
      expect(_names(engine, 'route-stops'), out.reversed);
      // The Metro does come back on its own track.
      expect(find.text('Vuelta estimada'), findsNothing);
      await tearDownApp(tester);
    });

    testWidgets('fits with the largest letters, day and night', (tester) async {
      for (final mode in [ThemeMode.light, ThemeMode.dark]) {
        final c = await pumpApp(
          tester,
          themeMode: mode,
          textScaler: const LargestAndroidText(),
          size: const Size(320, 640),
        );
        await pushTo(tester, c, '/lines/trole_c1/map?back=1');
        expect(find.byType(LineMapScreen), findsOneWidget);
        expect(find.text('Vuelta estimada'), findsOneWidget);
        // Read aloud, it names what is estimated.
        expect(
          find.bySemanticsLabel(RegExp('^Vuelta estimada: aún no')),
          findsOneWidget,
        );
        expectNoLayoutErrors(tester);
        await tearDownApp(tester);
      }
    });
  });
}
