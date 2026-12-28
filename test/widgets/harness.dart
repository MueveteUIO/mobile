import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:muevete_uio/app.dart';
import 'package:muevete_uio/core/notifications.dart';
import 'package:muevete_uio/core/theme/app_tokens.dart';
import 'package:muevete_uio/data/api/muevete_api.dart';
import 'package:muevete_uio/data/providers.dart';
import 'package:muevete_uio/features/map/application/compass.dart';
import 'package:muevete_uio/features/map/application/location_controller.dart';
import 'package:muevete_uio/features/map/traffic/road_network.dart';
import 'package:muevete_uio/features/planner/application/departure_notices.dart';
import 'package:muevete_uio/features/planner/application/recurring_trips.dart';
import 'package:muevete_uio/features/profile/application/settings_controller.dart'
    show mapTilesEnabledProvider;
import 'package:muevete_uio/features/routing/application/places.dart';
import 'package:muevete_uio/features/map/vector/vector_map.dart';
import 'package:muevete_uio/features/routing/domain/routing_providers.dart';
import 'package:muevete_uio/features/routing/application/route_query.dart';
import 'package:muevete_uio/features/tracking/application/live_trip.dart';
import 'package:muevete_uio/features/tracking/application/trip_alerts.dart';
import 'package:muevete_uio/features/tracking/application/trip_follower.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../fixtures/fixtures.dart';

/// Location service fake with a fixed status / position.
class FakeLocationService implements LocationService {
  FakeLocationService({
    this.current_ = LocationStatus.denied,
    this.position,
    this.failTracking = false,
    this.failCurrent = false,
    Stream<LocationFix>? fixes,
  }) : fixes = fixes?.asBroadcastStream();

  /// Live fixes to emit (trip-mode and follow tests); empty by default.
  /// Trip mode closes the stream and opens it again to keep it alive.
  final Stream<LocationFix>? fixes;

  LocationStatus current_;
  final LatLng? position;
  int requests = 0;

  /// The fix stream errors (Android "No thanks" on the accuracy dialog).
  bool failTracking;
  int trackingStarts = 0;

  /// The last stream opened goes on with the screen off.
  bool keptAlive = false;

  /// The one-shot fix throws (also Android's "No thanks").
  bool failCurrent;

  /// A stream was opened while a one-shot fix was still pending: on
  /// Android that stacks two system location dialogs.
  bool overlapped = false;
  bool _locating = false;
  bool _streaming = false;

  @override
  Future<LocationStatus> status() async => current_;

  @override
  Future<LocationStatus> request() async {
    requests++;
    return current_;
  }

  @override
  Future<LatLng?> current() async {
    if (_streaming) overlapped = true;
    _locating = true;
    await Future<void>.delayed(const Duration(milliseconds: 50));
    _locating = false;
    if (failCurrent) throw StateError('location accuracy declined');
    return current_ == LocationStatus.granted ? position : null;
  }

  @override
  Future<LatLng?> lastKnown() async =>
      current_ == LocationStatus.granted ? position : null;

  @override
  Stream<LocationFix> watchFix({bool keepAlive = false}) {
    trackingStarts++;
    keptAlive = keepAlive;
    if (_locating) overlapped = true;
    final source = failTracking
        ? Stream<LocationFix>.error(StateError('location services disabled'))
        : (fixes ?? const Stream<LocationFix>.empty());
    // Open (and asking the OS) from listen until cancel; an empty
    // stream stands for a GPS that is on but has not fixed yet.
    StreamSubscription<LocationFix>? sub;
    late final StreamController<LocationFix> out;
    out = StreamController<LocationFix>(
      onListen: () {
        _streaming = true;
        sub = source.listen(out.add, onError: out.addError);
      },
      // async: the future has to belong to the test's fake clock, and the
      // one from cancel() does not.
      onCancel: () async {
        _streaming = false;
        unawaited(sub?.cancel());
      },
    );
    return out.stream;
  }

  @override
  Future<void> openAppSettings() async {}

  @override
  Future<void> openLocationSettings() async {}
}

/// Keeps the notifications instead of showing them.
class FakeTripAlerts implements TripAlerts {
  final List<(TripCue, {bool vibrate})> shown = [];
  final List<TripCue> said = [];

  /// Corners, buses to take and the arrival, aloud.
  final List<String> told = [];
  bool prepared = false;

  /// Holds the permission dialog open until it completes.
  Completer<void>? dialog;

  @override
  Future<void> prepare() async {
    prepared = true;
    await dialog?.future;
  }

  @override
  Future<void> show(TripAlert alert, {required bool vibrate}) async =>
      shown.add((alert.cue, vibrate: vibrate));

  @override
  Future<void> say(TripAlert alert) async => said.add(alert.cue);

  @override
  Future<void> tell(String words) async => told.add(words);

  @override
  Future<void> clear() async => shown.clear();
}

/// A phone whose notifications the test decides.
class FakeDepartureNotices implements DepartureNotices {
  FakeDepartureNotices({this.allowed = true, this.exact = true});

  bool allowed;
  bool exact;

  /// What the rider answers when asked.
  bool answer = true;

  /// What the phone holds, and how many times it was handed over.
  List<DepartureNotice> scheduled = const [];
  int calls = 0;

  @override
  bool get supported => true;

  @override
  Future<NoticeAccess> access() async =>
      (allowed: allowed, exact: allowed && exact);

  @override
  Future<bool> ask() async => allowed = allowed || answer;

  @override
  Future<void> askExact() async => exact = true;

  @override
  Future<void> schedule(
    List<DepartureNotice> notices, {
    required bool exact,
  }) async {
    calls++;
    scheduled = notices;
  }
}

/// Notifications the test taps by hand.
class FakeAppNotifications extends AppNotifications {
  FakeAppNotifications({this.launch});

  final String? launch;
  final tapped = StreamController<String>.broadcast();

  @override
  Stream<String> get taps => tapped.stream;

  @override
  Future<bool> ready() async => false;

  @override
  Future<String?> launchPayload() async => launch;
}

/// Compass fake: no sensor unless a test feeds headings.
class FakeCompassService implements CompassService {
  FakeCompassService([this.stream]);

  final Stream<double>? stream;

  @override
  Stream<double> headings() => stream ?? const Stream.empty();
}

/// Repository that always fails (dataset missing / invalid).
class FailingTransitRepository implements TransitRepository {
  @override
  Future<TransitNetwork> load() =>
      Future.error(const FormatException('transit_uio.json inválido'));
}

/// The largest text of Android 14: twice the size for what is small, and the
/// same size for what already was large.
class LargestAndroidText extends TextScaler {
  const LargestAndroidText();

  static const _sizes = [
    (8.0, 16.0),
    (10.0, 20.0),
    (12.0, 24.0),
    (14.0, 26.0),
    (18.0, 30.0),
    (20.0, 34.0),
    (24.0, 36.0),
    (30.0, 38.0),
    (100.0, 100.0),
  ];

  @override
  double scale(double fontSize) {
    if (fontSize <= _sizes.first.$1) return fontSize * 2;
    for (var i = 1; i < _sizes.length; i++) {
      final (from, small) = _sizes[i - 1];
      final (to, large) = _sizes[i];
      if (fontSize <= to) {
        return small + (large - small) * (fontSize - from) / (to - from);
      }
    }
    return fontSize;
  }

  @override
  double get textScaleFactor => 2;
}

/// Loads the letters of the app: the square ones of the tests are wider.
Future<void> loadBodyFont(WidgetTester tester) => tester.runAsync(() {
  final font = FontLoader(AppTypography.bodyFamily);
  for (final weight in ['Regular', 'Bold']) {
    font.addFont(
      rootBundle.load('assets/fonts/AtkinsonHyperlegible-$weight.ttf'),
    );
  }
  return font.load();
});

/// Whether [text] is written whole and in one line.
void expectOneLine(WidgetTester tester, Finder text, {String? reason}) {
  final found = find.descendant(
    of: text,
    matching: find.byType(RichText),
    matchRoot: true,
  );
  expect(found, findsWidgets, reason: reason);
  for (final p in tester.renderObjectList<RenderParagraph>(found)) {
    expect(p.didExceedMaxLines, isFalse, reason: reason);
    expect(
      p.getMaxIntrinsicWidth(double.infinity),
      lessThanOrEqualTo(p.constraints.maxWidth),
      reason: reason,
    );
  }
}

/// Pumps the full app with test overrides and returns its container.
Future<ProviderContainer> pumpApp(
  WidgetTester tester, {
  String? location,
  bool onboarded = true,
  Map<String, Object> prefs = const {},
  double textScale = 1,
  TextScaler? textScaler,
  Size size = const Size(360, 800),
  ThemeMode? themeMode,
  LocationService? locationService,
  CompassService? compass,
  TransitRepository? repository,
  MueveteApi? api,
  DateTime Function()? clock,
  TripAlerts? alerts,
  DepartureNotices? notices,
  AppNotifications? notifications,
  bool vectorMaps = false,
  LatLng? openingPlace,
  Uint8List? streets,
}) async {
  tester.view.physicalSize = size * 3;
  tester.view.devicePixelRatio = 3;
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

  SharedPreferences.setMockInitialValues({
    'settings.onboardingDone': onboarded,
    if (themeMode != null) 'settings.themeMode': themeMode.name,
    ...prefs,
  });
  final sp = await SharedPreferences.getInstance();
  // The hour the tests run at must not decide what they find. It moves on, as
  // on a phone: two fixes never come at the same time.
  final running = Stopwatch()..start();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(sp),
        transitRepositoryProvider.overrideWithValue(
          repository ?? StaticTransitRepository(miniNetwork()),
        ),
        mueveteApiProvider.overrideWithValue(api),
        clockProvider.overrideWithValue(
          clock ?? () => monday(10).add(running.elapsed),
        ),
        mapTilesEnabledProvider.overrideWithValue(false),
        // The maps of a phone, drawn on a [FakeMapEngine].
        vectorMapsProvider.overrideWithValue(vectorMaps),
        openingPlaceProvider.overrideWithValue(openingPlace),
        roadNetworkProvider.overrideWith((ref) async => testRoads),
        streetsSourceProvider.overrideWithValue(() async => streets),
        // Widget tests search landmarks and the mini network only.
        placesSourceProvider.overrideWithValue(
          () async =>
              (pois: '{"places":[]}', curated: null, known: null, sites: null),
        ),
        locationServiceProvider.overrideWithValue(
          locationService ?? FakeLocationService(),
        ),
        tripAlertsProvider.overrideWithValue(alerts ?? FakeTripAlerts()),
        appNotificationsProvider.overrideWithValue(
          notifications ?? FakeAppNotifications(),
        ),
        departureNoticesProvider.overrideWithValue(
          notices ?? FakeDepartureNotices(),
        ),
        compassServiceProvider.overrideWithValue(
          compass ?? FakeCompassService(),
        ),
      ],
      retry: (_, _) => null,
      child: textScaler == null
          ? const MuevemeApp()
          : Builder(
              builder: (context) => MediaQuery(
                data: MediaQuery.of(context).copyWith(textScaler: textScaler),
                child: const MuevemeApp(),
              ),
            ),
    ),
  );
  await settle(tester);
  final container = ProviderScope.containerOf(
    tester.element(find.byType(MuevemeApp)),
  );
  if (location != null) {
    container.read(routerProvider).go(location);
    await settle(tester);
  }
  return container;
}

/// Pumps frames for a bounded time (maps/sheets may keep ticking).
Future<void> settle(WidgetTester tester, [int frames = 30]) async {
  for (var i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
  expectPlainZeros(tester);
}

/// No digit on screen wears the body face, whose zero reads as "Ø"
/// (DESIGN.md, The Numerals Rule). The way out is [NumText].
void expectPlainZeros(WidgetTester tester) {
  final slashed = <String>{};
  for (final p in tester.allRenderObjects.whereType<RenderParagraph>()) {
    void walk(InlineSpan span, TextStyle inherited) {
      final style = inherited.merge(span.style);
      if (span is! TextSpan) return;
      if ((span.text ?? '').contains('0') &&
          style.fontFamily == AppTypography.bodyFamily) {
        slashed.add(p.text.toPlainText());
      }
      for (final child in span.children ?? const <InlineSpan>[]) {
        walk(child, style);
      }
    }

    walk(p.text, const TextStyle());
  }
  expect(slashed, isEmpty, reason: 'Usa NumText para estos textos');
}

/// Unmounts the app and flushes pending timers (debounces, undo window).
Future<void> tearDownApp(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 10));
}

/// Fails the test when any overflow / layout exception was reported.
void expectNoLayoutErrors(WidgetTester tester) {
  final errors = <Object>[];
  Object? e;
  while ((e = tester.takeException()) != null) {
    errors.add(e!);
  }
  expect(errors, isEmpty, reason: errors.join('\n'));
}

/// Navigates with the app router.
Future<void> goTo(WidgetTester tester, ProviderContainer c, String loc) async {
  c.read(routerProvider).go(loc);
  await settle(tester);
}

/// Pushes with the app router.
Future<void> pushTo(
  WidgetTester tester,
  ProviderContainer c,
  String loc,
) async {
  unawaited(c.read(routerProvider).push(loc));
  await settle(tester);
}

String routesLocation([String suffix = '']) => RouteQuery(
  origin: Place.point(ccElRecreo, name: 'CC El Recreo'),
  destination: Place.point(epn, name: 'EPN'),
  departAt: monday(10),
).location(suffix);

/// Sets off along the first route of [query], as the button of its detail does.
Future<LiveTrip> startTrip(
  WidgetTester tester,
  ProviderContainer c, [
  RouteQuery? query,
]) async {
  final q =
      query ??
      RouteQuery.fromParams(Uri.parse(routesLocation()).queryParameters)!;
  await pushTo(tester, c, q.location('/0'));
  c
      .read(liveTripProvider.notifier)
      .start(q, c.read(routeOptionsProvider(q.base)).requireValue.first);
  await goTo(tester, c, LiveTrip.link);
  final trip = c.read(liveTripProvider);
  return trip!;
}

/// Current router location.
String currentLocation(ProviderContainer c) =>
    c.read(routerProvider).routerDelegate.currentConfiguration.uri.toString();

/// Two avenues around El Recreo for traffic-layer widget tests.
final RoadNetwork testRoads = RoadNetwork(
  version: '2026-11-17',
  attribution: 'OpenStreetMap',
  segments: [
    RoadSegment(
      id: 0,
      name: 'Avenida Pedro Vicente Maldonado',
      roadClass: RoadClass.trunk,
      oneway: false,
      weight: 1.25,
      points: const [LatLng(-0.250, -78.523), LatLng(-0.255, -78.524)],
    ),
    RoadSegment(
      id: 1,
      name: 'Avenida Napo',
      roadClass: RoadClass.primary,
      oneway: false,
      weight: 1.06,
      points: const [LatLng(-0.240, -78.515), LatLng(-0.245, -78.517)],
    ),
  ],
);

/// "Paso 2 de 9": trip mode's position, as TalkBack reads the progress bar.
String? tripStep(WidgetTester tester) => tester
    .widget<Semantics>(
      find.byWidgetPredicate(
        (w) => w is Semantics && w.properties.label == 'Progreso del viaje',
      ),
    )
    .properties
    .value;
