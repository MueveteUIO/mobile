// "Tu ubicación" is where the rider is now. A rider who opened the app at
// one place and asks for a route an hour later somewhere else must not get
// a route from the first place.

import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:muevete_uio/core/clock.dart';
import 'package:muevete_uio/features/map/application/location_controller.dart';
import 'package:muevete_uio/features/routing/application/places.dart';
import 'package:muevete_uio/features/routing/application/route_query.dart';

const _before = LatLng(-0.2526, -78.5222);
const _now = LatLng(-0.1835, -78.4847);

class _Gps implements LocationService {
  final fixes = StreamController<LocationFix>.broadcast();
  LatLng? next = _before;
  int asked = 0;

  @override
  Future<LocationStatus> status() async => LocationStatus.granted;
  @override
  Future<LocationStatus> request() async => LocationStatus.granted;
  @override
  Future<LatLng?> current() async {
    asked++;
    await Future<void>.delayed(const Duration(seconds: 1));
    return next ?? (throw TimeoutException('no fix'));
  }

  @override
  Future<LatLng?> lastKnown() async => _before;
  @override
  Stream<LocationFix> watchFix({bool keepAlive = false}) => fixes.stream;
  @override
  Future<void> openAppSettings() async {}
  @override
  Future<void> openLocationSettings() async {}
}

void main() {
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
}
