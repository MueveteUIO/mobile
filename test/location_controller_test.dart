// "Tu ubicación" is where the rider is now. A rider who opened the app at
// one place and asks for a route an hour later somewhere else must not get
// a route from the first place.

import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter/widgets.dart' show AppLifecycleState;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:muevete_uio/core/clock.dart';
import 'package:muevete_uio/features/map/application/location_controller.dart';
import 'package:muevete_uio/features/routing/application/places.dart';
import 'package:muevete_uio/features/routing/application/route_query.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _before = LatLng(-0.2526, -78.5222);
const _now = LatLng(-0.1835, -78.4847);

class _Gps implements LocationService {
  final fixes = StreamController<LocationFix>.broadcast();
  LocationStatus is_ = LocationStatus.granted;
  LatLng? next = _before;
  LatLng? last = _before;
  Duration slow = Duration.zero;
  int asked = 0;

  @override
  Future<LocationStatus> status() async => is_;
  @override
  Future<LocationStatus> request() async => LocationStatus.granted;
  @override
  Future<LatLng?> current() async {
    asked++;
    await Future<void>.delayed(const Duration(seconds: 1));
    return next ?? (throw TimeoutException('no fix'));
  }

  @override
  Future<LatLng?> lastKnown() async {
    await Future<void>.delayed(slow);
    return last;
  }

  @override
  Stream<LocationFix> watchFix({bool keepAlive = false}) => fixes.stream;
  @override
  Future<void> openAppSettings() async {}
  @override
  Future<void> openLocationSettings() async {}
}

/// The phone under the plugin: what the platform answers, and with which
/// settings it was asked.
class _Phone extends GeolocatorPlatform {
  bool on = true;
  Object? fails;
  final List<bool> chip = [];

  @override
  Future<bool> isLocationServiceEnabled() async => on;
  @override
  Future<LocationPermission> checkPermission() async =>
      LocationPermission.whileInUse;

  /// Google's provider fails with [fails]; the GPS chip always answers.
  Position _ask(LocationSettings? settings) {
    final forced = (settings! as AndroidSettings).forceLocationManager;
    chip.add(forced);
    if (fails case final e? when !forced) throw e;
    return Position(
      latitude: _now.latitude,
      longitude: _now.longitude,
      timestamp: DateTime(2026, 12, 22, 9),
      accuracy: 5,
      altitude: 2800,
      altitudeAccuracy: 5,
      heading: 0,
      headingAccuracy: 5,
      speed: 0,
      speedAccuracy: 1,
    );
  }

  @override
  Future<Position> getCurrentPosition({
    LocationSettings? locationSettings,
  }) async => _ask(locationSettings);

  @override
  Stream<Position> getPositionStream({
    LocationSettings? locationSettings,
  }) async* {
    yield _ask(locationSettings);
  }
}

/// Out to the phone's settings, or just its quick settings, and back.
void _awayAndBack() {
  final binding = TestWidgetsFlutterBinding.instance;
  for (final s in [AppLifecycleState.inactive, AppLifecycleState.resumed]) {
    binding.handleAppLifecycleStateChanged(s);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  /// Located at [_before], and then an hour with the phone in the pocket.
  void anHourLater(
    void Function(FakeAsync async, _Gps gps, LocationController c) body, {
    bool tracking = false,
  }) {
    fakeAsync((async) {
      final start = DateTime(2026, 12, 22, 9);
      final gps = _Gps();
      final container = ProviderContainer(
        overrides: [
          locationServiceProvider.overrideWithValue(gps),
          clockProvider.overrideWithValue(() => start.add(async.elapsed)),
        ],
      );
      final c = container.read(locationControllerProvider.notifier);
      async.flushMicrotasks();
      if (tracking) c.startTracking();
      c.locate();
      async.elapse(const Duration(seconds: 2));
      expect(c.now, _before);
      async.elapse(const Duration(hours: 1));
      expect(c.now, isNull);
      body(async, gps, c);
      container.dispose();
      async.flushTimers();
    });
  }

  test('an old position is asked again', () {
    anHourLater((async, gps, c) {
      gps.next = _now;
      LatLng? got;
      c.fresh().then((p) => got = p);
      async.elapse(const Duration(seconds: 2));
      expect(got, _now);
      expect(c.now, _now);
    });
  });

  test('without a fix there is no answer, not the old one', () {
    anHourLater((async, gps, c) {
      gps.next = null;
      Object? got = 'nothing yet';
      c.fresh().then((p) => got = p);
      async.elapse(const Duration(seconds: 2));
      expect(got, isNull);
    });
  });

  test('the live stream answers by itself', () {
    anHourLater(tracking: true, (async, gps, c) {
      final asked = gps.asked;
      LatLng? got;
      c.fresh().then((p) => got = p);
      async.elapse(const Duration(seconds: 1));
      expect(got, isNull);
      gps.fixes.add(const LocationFix(_now, accuracy: 10));
      async.flushMicrotasks();
      expect(got, _now);
      expect(gps.asked, asked, reason: 'one request at a time');
    });
  });

  test('a silent stream gives way to a request', () {
    anHourLater(tracking: true, (async, gps, c) {
      gps.next = _now;
      LatLng? got;
      c.fresh().then((p) => got = p);
      async.elapse(const Duration(seconds: 8));
      expect(got, _now);
    });
  });

  test('location turned on in the settings is noticed on the way back', () {
    fakeAsync((async) {
      final gps = _Gps()..is_ = LocationStatus.serviceDisabled;
      final container = ProviderContainer(
        overrides: [locationServiceProvider.overrideWithValue(gps)],
      );
      final c = container.read(locationControllerProvider.notifier);
      LocationStatus status() =>
          container.read(locationControllerProvider).status;
      async.flushMicrotasks();
      expect(status(), LocationStatus.serviceDisabled);

      gps.is_ = LocationStatus.granted;
      _awayAndBack();
      async.flushMicrotasks();
      expect(status(), LocationStatus.granted);

      // Off and on again with a trip open: it goes on being followed.
      c.startTracking();
      expect(c.tracking, isTrue);
      gps.is_ = LocationStatus.serviceDisabled;
      gps.fixes.addError(const LocationServiceDisabledException());
      async.flushMicrotasks();
      expect(status(), LocationStatus.serviceDisabled);
      expect(c.tracking, isFalse);
      gps.is_ = LocationStatus.granted;
      _awayAndBack();
      async.flushMicrotasks();
      expect(c.tracking, isTrue);
      container.dispose();
      async.flushTimers();
    });
  });

  test('no fix in time does not keep the live stream from starting', () {
    fakeAsync((async) {
      final gps = _Gps()..next = null;
      final container = ProviderContainer(
        overrides: [locationServiceProvider.overrideWithValue(gps)],
      );
      final c = container.read(locationControllerProvider.notifier);
      async.flushMicrotasks();
      c
        ..locate()
        ..startTracking();
      expect(c.tracking, isFalse, reason: 'one request at a time');
      async.elapse(const Duration(seconds: 2));
      expect(c.tracking, isTrue);
      container.dispose();
      async.flushTimers();
    });
  });

  group("Google's provider is given up only when the rider declines it", () {
    late _Phone phone;
    late SharedPreferences prefs;
    late GeolocatorPlatform real;
    const declined = 'location.googleDeclinedAt';

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      prefs = await SharedPreferences.getInstance();
      real = GeolocatorPlatform.instance;
      GeolocatorPlatform.instance = phone = _Phone();
    });
    tearDown(() => GeolocatorPlatform.instance = real);

    test('declined: the GPS chip, and not asked again', () async {
      phone.fails = const LocationServiceDisabledException();
      final service = GeolocatorLocationService(prefs);
      expect(await service.current(), _now);
      expect(phone.chip, [false, true]);
      expect(prefs.getInt(declined), isNotNull);
      expect((await service.watchFix().first).position, _now);
      expect(phone.chip.last, isTrue);
    });

    test('location off: nothing was declined', () async {
      phone
        ..on = false
        ..fails = const LocationServiceDisabledException();
      final service = GeolocatorLocationService(prefs);
      const off = TypeMatcher<LocationServiceDisabledException>();
      await expectLater(service.current(), throwsA(off));
      await expectLater(service.watchFix().first, throwsA(off));
      expect(phone.chip, [false, false]);
      expect(prefs.getInt(declined), isNull);
    });

    test('no fix in time, indoors: nothing was declined', () async {
      phone.fails = TimeoutException('no fix');
      final service = GeolocatorLocationService(prefs);
      await expectLater(service.current(), throwsA(isA<TimeoutException>()));
      expect(phone.chip, [false]);
      expect(prefs.getInt(declined), isNull);
    });
  });

  group('the place the app opens at', () {
    test('is where the phone last was', () async {
      expect(await openingPlace(_Gps()), _before);
    });

    test('is not asked for without permission', () async {
      final gps = _Gps()..is_ = LocationStatus.denied;
      expect(await openingPlace(gps), isNull);
    });

    test('is not one outside Quito', () async {
      final gps = _Gps()..last = const LatLng(-2.19, -79.88);
      expect(await openingPlace(gps), isNull);
    });

    test('does not hold the app back', () async {
      final gps = _Gps()..slow = const Duration(seconds: 5);
      expect(
        await openingPlace(gps, patience: const Duration(milliseconds: 20)),
        isNull,
      );
    });
  });

  test('a link from here has no coordinates of the rider', () {
    final q = RouteQuery(
      origin: Place.current(_before),
      destination: Place.point(const LatLng(-0.2, -78.49), name: 'Casa'),
      departAt: DateTime(2026, 12, 22, 9),
    );
    final params = Uri.parse(q.location()).queryParameters;
    expect(params['from'], 'here');
    expect(RouteQuery.needsHere(params), isTrue);
    expect(RouteQuery.fromParams(params), isNull);

    final resolved = RouteQuery.fromParams(params, here: _now)!;
    expect(resolved.origin.position, _now);
    expect(resolved.origin.spoken, 'tu ubicación');
    // Its own links keep the place it was planned from.
    final next = Uri.parse(resolved.location('/0')).queryParameters;
    expect(RouteQuery.needsHere(next), isFalse);

    final draft = RouteQuery.draft(params);
    expect(draft.origin, isNull);
    expect(draft.destination?.name, 'Casa');
    expect(draft.departAt, q.departAt);
  });

  test('a link keeps that the rider accepts to walk further', () {
    final q = RouteQuery(
      origin: Place.point(_before, name: 'Aquí'),
      destination: Place.point(_now, name: 'Allá'),
    );
    expect(q.further, isFalse);
    expect(Uri.parse(q.location()).queryParameters, isNot(contains('walk')));
    final link = Uri.parse(q.walkingMore().location()).queryParameters;
    expect(RouteQuery.fromParams(link)!.further, isTrue);
  });
}
