import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_rotation_sensor/flutter_rotation_sensor.dart';

import 'location_controller.dart';

/// Signed shortest turn from [from] to [to], in degrees (-180..180].
double angleDelta(double from, double to) => ((to - from + 540) % 360) - 180;

/// Where the phone points (degrees from north), for the blue dot's cone and
/// the heading-up camera. Separate from GPS so widget tests can fake it.
abstract class CompassService {
  Stream<double> headings();
}

/// Rotation-vector sensor (gyroscope + magnetometer fusion on Android,
/// Core Motion on iOS). No permission needed on either.
class SensorCompassService implements CompassService {
  @override
  Stream<double> headings() {
    if (!RotationSensor.isPlatformSupported) return const Stream.empty();
    RotationSensor.samplingPeriod = SensorInterval.uiInterval;
    return RotationSensor.orientationStream.map(
      (e) => (e.eulerAngles.azimuth * 180 / math.pi) % 360,
    );
  }
}

final compassServiceProvider = Provider<CompassService>(
  (ref) => SensorCompassService(),
);

/// Smoothed compass heading, or null while nobody listens or the device
/// has no sensor. Screens [start] it while visible and [stop] it after,
/// so the sensor never runs in the background.
class CompassController extends Notifier<double?> {
  final Set<Object> _holders = {};
  StreamSubscription<double>? _sub;
  double? _smooth;

  @override
  double? build() {
    ref.onDispose(() => _sub?.cancel());
    return null;
  }

  void start(Object holder) {
    _holders.add(holder);
    if (_sub != null) return;
    try {
      _sub = ref
          .read(compassServiceProvider)
          .headings()
          .listen(
            _onHeading,
            onError: (Object _) {
              // No sensor / plugin: the dot simply shows no cone.
              _sub?.cancel();
              _sub = null;
            },
          );
    } catch (_) {
      _sub = null;
    }
  }

  void stop(Object holder) {
    _holders.remove(holder);
    if (_holders.isNotEmpty) return;
    _sub?.cancel();
    _sub = null;
    _smooth = null;
    if (ref.mounted) state = null;
  }

  void _onHeading(double h) {
    if (!ref.mounted || h.isNaN) return;
    final s = _smooth;
    // Circular low-pass: magnetometers shiver near steel (buses, the
    // Trolebús overhead lines).
    final next = s == null ? h : (s + 0.3 * angleDelta(s, h) + 360) % 360;
    _smooth = next;
    final shown = state;
    if (shown == null || angleDelta(shown, next).abs() >= 1.5) state = next;
  }
}

final compassProvider = NotifierProvider<CompassController, double?>(
  CompassController.new,
);

/// The heading the map shows for the rider: the GPS course while moving
/// (in a bus the phone points anywhere), else the compass.
final riderHeadingProvider = Provider<double?>((ref) {
  final course = ref.watch(locationControllerProvider.select((s) => s.heading));
  return course ?? ref.watch(compassProvider);
});
