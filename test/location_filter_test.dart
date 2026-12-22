import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:movilidad_uio/core/geo/geo.dart';
import 'package:movilidad_uio/features/map/application/compass.dart';
import 'package:movilidad_uio/features/map/application/location_filter.dart';

const _plaza = LatLng(-0.2202, -78.5120); // Plaza Grande
const _d = Distance();
final _t0 = DateTime(2026, 11, 19, 8);

DateTime _at(double s) => _t0.add(Duration(milliseconds: (s * 1000).round()));

class _StreamCompass implements CompassService {
  _StreamCompass(this.values);
  final Stream<double> values;
  @override
  Stream<double> headings() => values;
}

void main() {
  group('LocationFilter', () {
    test('the first fix passes through untouched', () {
      final f = LocationFilter();
      expect(f.add(_plaza, accuracy: 8, at: _t0), _plaza);
    });

    test('a rider standing still jitters far less than the raw GPS', () {
      final f = LocationFilter();
      final rnd = math.Random(7);
      var rawWorst = 0.0, outWorst = 0.0;
      for (var i = 0; i < 60; i++) {
        // ±15 m urban-canyon noise around the true position.
        final raw = _d.offset(
          _plaza,
          rnd.nextDouble() * 15,
          rnd.nextDouble() * 360,
        );
        final out = f.add(raw, accuracy: 15, at: _at(i.toDouble()))!;
        if (i < 10) continue; // let it converge
        rawWorst = math.max(rawWorst, GeoUtils.haversine(raw, _plaza));
        outWorst = math.max(outWorst, GeoUtils.haversine(out, _plaza));
      }
      expect(outWorst, lessThan(rawWorst / 2));
      expect(outWorst, lessThan(8));
    });

    test('a coarse network fix right after a precise one is ignored', () {
      final f = LocationFilter();
      f.add(_plaza, accuracy: 6, at: _t0);
      final far = _d.offset(_plaza, 400, 90);
      expect(f.add(far, accuracy: 900, at: _at(2)), isNull);
      expect(f.estimate, _plaza);
    });

    test('an impossible jump is dropped, a real relocation is not', () {
      final f = LocationFilter();
      f.add(_plaza, accuracy: 5, at: _t0);
      final norte = _d.offset(_plaza, 6000, 0);
      // 6 km in 1 s: a glitch.
      expect(f.add(norte, accuracy: 5, at: _at(1)), isNull);
      expect(f.add(norte, accuracy: 5, at: _at(2)), isNull);
      expect(f.add(norte, accuracy: 5, at: _at(3)), isNull);
      // Still there after three fixes: believe it (left a tunnel).
      expect(f.add(norte, accuracy: 5, at: _at(4)), norte);
    });

    test('standing at a stop, the dot settles instead of wandering', () {
      double worst(LocationFilter f, {double? speed}) {
        final rnd = math.Random(11);
        var w = 0.0;
        for (var i = 0; i < 60; i++) {
          final raw = _d.offset(
            _plaza,
            rnd.nextDouble() * 12,
            rnd.nextDouble() * 360,
          );
          final out = f.add(
            raw,
            accuracy: 12,
            speed: speed,
            at: _at(i.toDouble()),
          )!;
          if (i >= 10) w = math.max(w, GeoUtils.haversine(out, _plaza));
        }
        return w;
      }

      final unknown = worst(LocationFilter());
      final still = worst(LocationFilter(), speed: 0);
      expect(still, lessThan(unknown));
      expect(still, lessThan(4));
    });

    test('follows a moving bus without lagging behind it', () {
      final f = LocationFilter();
      const speed = 12.0; // ~43 km/h, Ecovía between stations
      LatLng truth = _plaza;
      LatLng? out;
      final rnd = math.Random(3);
      for (var i = 0; i < 40; i++) {
        truth = _d.offset(_plaza, speed * i, 10);
        final raw = _d.offset(
          truth,
          rnd.nextDouble() * 5,
          rnd.nextDouble() * 360,
        );
        out = f.add(
          raw,
          accuracy: 5,
          speed: speed,
          heading: 10,
          at: _at(i.toDouble()),
        );
      }
      expect(GeoUtils.haversine(out!, truth), lessThan(5));
    });
  });

  group('snapToPolyline', () {
    final line = [
      _plaza,
      _d.offset(_plaza, 100, 90),
      _d.offset(_d.offset(_plaza, 100, 90), 100, 0),
    ];

    test('projects onto the nearest segment and measures along it', () {
      final p = _d.offset(_d.offset(_plaza, 100, 90), 50, 0);
      final off = _d.offset(p, 12, 90); // 12 m east of the second segment
      final s = GeoUtils.snapToPolyline(off, line)!;
      expect(s.distance, closeTo(12, 0.5));
      expect(s.along, closeTo(150, 1));
      expect(GeoUtils.haversine(s.point, p), lessThan(0.5));
    });

    test('handles empty and single-point lines', () {
      expect(GeoUtils.snapToPolyline(_plaza, const []), isNull);
      final one = GeoUtils.snapToPolyline(_plaza, [_plaza])!;
      expect(one.distance, 0);
    });
  });

  group('Compass', () {
    test('angleDelta takes the short way round north', () {
      expect(angleDelta(350, 10), closeTo(20, 1e-9));
      expect(angleDelta(10, 350), closeTo(-20, 1e-9));
      expect(angleDelta(90, 270).abs(), closeTo(180, 1e-9));
    });

    test(
      'smooths across north and stops the sensor with its last holder',
      () async {
        var listening = false;
        late void Function(double) emit;
        final values = Stream<double>.multi((c) {
          listening = true;
          emit = c.add;
          c.onCancel = () => listening = false;
        });
        final c = ProviderContainer(
          overrides: [
            compassServiceProvider.overrideWithValue(_StreamCompass(values)),
          ],
        );
        addTearDown(c.dispose);
        final ctrl = c.read(compassProvider.notifier);
        final a = Object(), b = Object();
        ctrl
          ..start(a)
          ..start(b);
        await Future<void>.delayed(Duration.zero);
        expect(listening, isTrue);
        emit(355);
        emit(5); // crossing north must not swing through 180
        await Future<void>.delayed(Duration.zero);
        final h = c.read(compassProvider)!;
        expect(angleDelta(0, h).abs(), lessThan(5));
        ctrl.stop(a);
        expect(listening, isTrue, reason: 'b still uses it');
        ctrl.stop(b);
        await Future<void>.delayed(Duration.zero);
        expect(listening, isFalse);
        expect(c.read(compassProvider), isNull);
      },
    );
  });
}
