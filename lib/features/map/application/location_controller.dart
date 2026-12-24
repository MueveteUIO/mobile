import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show AppLifecycleListener;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/clock.dart';
import '../../../core/geo/geo.dart';
import '../../../core/theme/app_tokens.dart';
import '../../profile/application/settings_controller.dart';
import 'location_filter.dart';

/// Permission / service status as the UI needs it.
enum LocationStatus {
  /// Not checked yet.
  unknown,

  /// Never asked, or denied once (we can ask again).
  denied,

  /// Denied permanently: only the OS settings can fix it.
  deniedForever,

  /// GPS / location service switched off.
  serviceDisabled,

  /// Allowed.
  granted,
}

/// One GPS reading with the extras the blue dot needs.
@immutable
class LocationFix {
  const LocationFix(
    this.position, {
    this.accuracy,
    this.heading,
    this.speed,
    this.time,
  });

  final LatLng position;

  /// Horizontal accuracy radius (m).
  final double? accuracy;

  /// Course over ground (degrees from north), only meaningful when moving.
  final double? heading;

  /// Speed (m/s).
  final double? speed;

  /// When the receiver took the fix (null: now).
  final DateTime? time;

  /// [heading] when it can be believed: a receiver standing still makes
  /// one up.
  double? get course => switch (heading) {
    final h? when h >= 0 && (speed ?? 0) > 0.8 => h,
    _ => null,
  };
}

/// Thin wrapper over geolocator so widget tests can use a fake.
abstract class LocationService {
  Future<LocationStatus> status();
  Future<LocationStatus> request();

  /// A fresh fix. Throws when there is none: on Android also when the
  /// rider answers "No thanks" to the system location-accuracy dialog.
  Future<LatLng?> current();

  /// The OS cached fix, instantly (may be stale or null).
  Future<LatLng?> lastKnown();

  /// Continuous fixes with accuracy and heading. The app opens it once,
  /// through [LocationController.startTracking]: home map and trip mode
  /// share it instead of each keeping the GPS awake. With [keepAlive] the
  /// fixes go on with the screen off, and the system shows that they do.
  Stream<LocationFix> watchFix({bool keepAlive = false});
  Future<void> openAppSettings();
  Future<void> openLocationSettings();
}

/// Where the phone last was, read before the first frame so that the app opens
/// there. Null when it may not know, or when that is outside Quito.
final openingPlaceProvider = Provider<LatLng?>((ref) => null);

/// Reads it from the system, which has it at hand: no GPS and no question. The
/// app does not wait for a phone that takes its time.
Future<LatLng?> openingPlace(
  LocationService service, {
  Duration patience = const Duration(milliseconds: 400),
}) async {
  Future<LatLng?> read() async {
    if (await service.status() != LocationStatus.granted) return null;
    final last = await service.lastKnown();
    return last != null && QuitoGeo.contains(last) ? last : null;
  }

  return read().timeout(patience, onTimeout: () => null);
}

/// Production implementation (geolocator).
class GeolocatorLocationService implements LocationService {
  /// Android only: the rider declined Google's location-accuracy dialog,
  /// so the fused provider gives nothing. Fall back, like Google Maps, to
  /// the platform `LocationManager` (the GPS chip itself), which never
  /// shows that dialog. Remembered across launches: asking on every start
  /// what somebody already declined is nagging.
  late bool _legacy = _declinedRecently();

  GeolocatorLocationService([this._prefs]);

  final SharedPreferences? _prefs;

  static const _declinedKey = 'location.googleDeclinedAt';
  static const _askAgainAfter = Duration(days: 30);

  bool _declinedRecently() {
    final at = _prefs?.getInt(_declinedKey);
    return at != null &&
        DateTime.now().difference(DateTime.fromMillisecondsSinceEpoch(at)) <
            _askAgainAfter;
  }

  void _useGpsChip() {
    _legacy = true;
    _prefs?.setInt(_declinedKey, DateTime.now().millisecondsSinceEpoch);
  }

  /// Whether [error] is the "No thanks" to that dialog. The plugin says the
  /// same when the phone's location is off, and that is no answer to it.
  Future<bool> _declined(Object error) async =>
      _android &&
      !_legacy &&
      error is LocationServiceDisabledException &&
      await Geolocator.isLocationServiceEnabled();

  bool get _android =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  // No minimum distance: a rider standing at the stop still needs fixes, for
  // the wait to count and for a wrong first position to be corrected.
  LocationSettings _settings({Duration? timeLimit, bool keepAlive = false}) {
    if (_android) {
      return AndroidSettings(
        accuracy: LocationAccuracy.high,
        timeLimit: timeLimit,
        forceLocationManager: _legacy,
        // The plugin's default is one fix every 5 s: a bus covers 70 m
        // in that time and trip mode misses stops. Navigation apps ask
        // for one per second.
        intervalDuration: const Duration(seconds: 1),
        foregroundNotificationConfig: keepAlive
            ? const ForegroundNotificationConfig(
                notificationTitle: 'Viaje en curso',
                notificationText: 'Te avisamos cuándo bajarte',
                notificationChannelName: 'Viaje en curso',
                notificationIcon: AndroidResource(
                  name: 'ic_stat_trip',
                  defType: 'drawable',
                ),
                color: AppBrandColors.blue,
                enableWakeLock: true,
                setOngoing: true,
              )
            : null,
      );
    }
    if (keepAlive && !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS) {
      return AppleSettings(
        accuracy: LocationAccuracy.high,
        timeLimit: timeLimit,
        // iOS pauses a phone that does not move: a bus at a red light.
        pauseLocationUpdatesAutomatically: false,
        showBackgroundLocationIndicator: true,
      );
    }
    return LocationSettings(
      accuracy: LocationAccuracy.high,
      timeLimit: timeLimit,
    );
  }

  LocationStatus _map(LocationPermission p) => switch (p) {
    LocationPermission.always ||
    LocationPermission.whileInUse => LocationStatus.granted,
    LocationPermission.deniedForever => LocationStatus.deniedForever,
    _ => LocationStatus.denied,
  };

  @override
  Future<LocationStatus> status() async {
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        return LocationStatus.serviceDisabled;
      }
      return _map(await Geolocator.checkPermission());
    } catch (_) {
      return LocationStatus.denied;
    }
  }

  @override
  Future<LocationStatus> request() async {
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        return LocationStatus.serviceDisabled;
      }
      return _map(await Geolocator.requestPermission());
    } catch (_) {
      return LocationStatus.denied;
    }
  }

  @override
  Future<LatLng?> current() async {
    Future<Position> fix() => Geolocator.getCurrentPosition(
      locationSettings: _settings(timeLimit: const Duration(seconds: 10)),
    );
    Position p;
    try {
      p = await fix();
    } catch (e) {
      if (!await _declined(e)) rethrow;
      _useGpsChip();
      p = await fix();
    }
    return LatLng(p.latitude, p.longitude);
  }

  @override
  Future<LatLng?> lastKnown() async {
    try {
      final last = await Geolocator.getLastKnownPosition();
      return last == null ? null : LatLng(last.latitude, last.longitude);
    } catch (_) {
      return null;
    }
  }

  @override
  Stream<LocationFix> watchFix({bool keepAlive = false}) async* {
    Stream<LocationFix> fixes() =>
        Geolocator.getPositionStream(
          locationSettings: _settings(keepAlive: keepAlive),
        ).map(
          (p) => LocationFix(
            LatLng(p.latitude, p.longitude),
            accuracy: p.accuracy,
            heading: p.heading,
            speed: p.speed,
            time: p.timestamp,
          ),
        );
    if (!_legacy) {
      try {
        await for (final f in fixes()) {
          yield f;
        }
        return;
      } catch (e) {
        if (!await _declined(e)) rethrow;
        _useGpsChip();
      }
    }
    yield* fixes();
  }

  @override
  Future<void> openAppSettings() async {
    try {
      await Geolocator.openAppSettings();
    } catch (_) {}
  }

  @override
  Future<void> openLocationSettings() async {
    try {
      await Geolocator.openLocationSettings();
    } catch (_) {}
  }
}

final locationServiceProvider = Provider<LocationService>(
  (ref) => GeolocatorLocationService(ref.watch(sharedPreferencesProvider)),
);

/// Current location state.
@immutable
class LocationState {
  const LocationState({
    this.status = LocationStatus.unknown,
    this.position,
    this.busy = false,
    this.accuracy,
    this.heading,
    this.fixAt,
  });

  final LocationStatus status;
  final LatLng? position;
  final bool busy;

  /// Accuracy radius of [position] (m), when known.
  final double? accuracy;

  /// GPS course (degrees) while moving; null when standing still.
  final double? heading;

  /// When [position] last came from the GPS (null: a cached one).
  final DateTime? fixAt;

  bool get granted => status == LocationStatus.granted;

  /// A live position older than this is drawn grey: the rider may have
  /// moved (tunnel, GPS lost) and the dot must not pretend otherwise.
  static const staleAfter = Duration(seconds: 30);

  bool staleAt(DateTime now) =>
      fixAt != null && now.difference(fixAt!) > staleAfter;

  /// This state after [f] arrives at [now] and goes through [filter]. The
  /// replay of a recorded trip runs it too.
  LocationState after(LocationFix f, LocationFilter filter, DateTime now) {
    final p = filter.add(
      f.position,
      accuracy: f.accuracy,
      speed: f.speed,
      heading: f.course,
      at: f.time ?? now,
    );
    // Rejected (a wild jump): keep the dot where it was, but alive.
    if (p == null) return copyWith(busy: false, fixAt: now);
    return LocationState(
      status: status,
      position: p,
      accuracy: f.accuracy,
      heading: f.course,
      fixAt: now,
    );
  }

  LocationState copyWith({
    LocationStatus? status,
    LatLng? position,
    bool? busy,
    double? accuracy,
    double? heading,
    DateTime? fixAt,
  }) => LocationState(
    status: status ?? this.status,
    position: position ?? this.position,
    busy: busy ?? this.busy,
    accuracy: accuracy ?? this.accuracy,
    heading: heading ?? this.heading,
    fixAt: fixAt ?? this.fixAt,
  );
}

/// Location permission requested **in context** (never at startup): the UI
/// shows a rationale first and then calls [requestAndLocate].
class LocationController extends Notifier<LocationState> {
  LocationService get _service => ref.read(locationServiceProvider);

  @override
  LocationState build() {
    // Silent check (does not prompt) so the button can show its state, also
    // when the rider comes back from the settings.
    Future.microtask(refreshStatus);
    final life = AppLifecycleListener(onResume: refreshStatus);
    ref.onDispose(life.dispose);
    ref.onDispose(_cancel);
    return LocationState(position: ref.read(openingPlaceProvider));
  }

  Future<LocationStatus> refreshStatus() async {
    final s = await _service.status();
    if (ref.mounted) _setStatus(s);
    return s;
  }

  /// Location turned on is the rider's answer to whatever failed before.
  void _setStatus(LocationStatus s) {
    final back = s == LocationStatus.granted && !state.granted;
    if (back) _stalled = false;
    state = state.copyWith(status: s);
    if (back && _holders.isNotEmpty) _begin();
  }

  /// A one-shot fix is on its way. Every location request can pop the
  /// system location-accuracy dialog on Android, so nothing else asks
  /// meanwhile: the live stream waits for it (two requests at once stack
  /// two dialogs).
  bool _locating = false;

  Future<LatLng?>? _pending;

  /// A new fix, if permission is already granted. Null when there is none:
  /// the last known place stays on the map, but it is not the answer.
  /// Asking again while one is on its way waits for the same one.
  Future<LatLng?> locate() =>
      _pending ??= _locate().whenComplete(() => _pending = null);

  Future<LatLng?> _locate() async {
    _locating = true;
    var failed = false;
    try {
      final s = await refreshStatus();
      if (s != LocationStatus.granted || !ref.mounted) return null;
      state = state.copyWith(busy: true);
      // The cached fix answers at once, like Google Maps; the fresh one
      // refines it a moment later.
      if (state.position == null) {
        final last = await _service.lastKnown();
        if (!ref.mounted) return null;
        if (last != null) state = state.copyWith(position: last);
      }
      LatLng? p;
      try {
        p = await _service.current();
      } on TimeoutException {
        // Indoors: no fix yet, and the live stream goes on trying.
      } catch (_) {
        failed = true;
      }
      if (!ref.mounted) return p;
      state = state.copyWith(position: p, busy: false);
      if (p != null) {
        final now = _now;
        _fixed(p, now);
        state = state.copyWith(fixAt: now);
      }
      return p;
    } finally {
      _locating = false;
      if (ref.mounted) {
        // "No thanks" (or no fix at all): a stream now would only pop the
        // dialog again. A tap on the location button retries.
        if (failed && _tracking == null) _stalled = true;
        if (_holders.isNotEmpty) _begin();
      }
    }
  }

  DateTime get _now => ref.read(clockProvider)();

  /// When a fix last moved the position (not one the filter threw away).
  DateTime? _fixedAt;
  Completer<LatLng?>? _next;

  void _fixed(LatLng p, DateTime at) {
    _fixedAt = at;
    _next?.complete(p);
    _next = null;
  }

  /// The position if it is from the last seconds.
  LatLng? get now {
    final at = _fixedAt;
    return at != null && _now.difference(at) < const Duration(seconds: 10)
        ? state.position
        : null;
  }

  /// Where the rider is now, to plan from: [now], or else the next fix.
  /// Null when there is none, never where they were an hour ago.
  Future<LatLng?> fresh() async {
    if (now case final p?) return p;
    // The open stream answers by itself: back from the background it takes
    // a moment to wake up.
    if (_tracking != null) {
      final p = await (_next ??= Completer()).future.timeout(
        const Duration(seconds: 6),
        onTimeout: () => null,
      );
      if (p != null || !ref.mounted) return p;
    }
    return locate();
  }

  StreamSubscription<LocationFix>? _tracking;
  final LocationFilter _filter = LocationFilter();

  /// Screens currently using the live stream (home map, trip mode).
  final Set<Object> _holders = {};

  /// Those of [_holders] that need it with the screen off (a trip).
  final Set<Object> _keepers = {};

  /// How the open stream was asked for, and whether it is being replaced.
  bool _keptAlive = false;
  bool _reopening = false;

  /// Sees every raw fix before the filter (the QA recorder).
  void Function(LocationFix fix, DateTime at)? onRawFix;

  static final Object _defaultHolder = Object();

  /// Whether continuous tracking is on.
  bool get tracking => _tracking != null;

  /// The tracking stream failed (on Android, "No thanks" on the system
  /// location-accuracy dialog). Automatic restarts stop here so the dialog
  /// does not come back on its own; a tap on the location button retries.
  bool _stalled = false;

  /// Streams filtered GPS fixes into [state] while at least one [holder]
  /// (a screen) wants them. Needs the permission already granted; a no-op
  /// otherwise. [userInitiated] is a deliberate tap and clears a previous
  /// failure. [keepAlive] goes on with the screen off until this holder
  /// stops.
  void startTracking({
    Object? holder,
    bool userInitiated = false,
    bool keepAlive = false,
  }) {
    _holders.add(holder ?? _defaultHolder);
    if (keepAlive) _keepers.add(holder ?? _defaultHolder);
    if (userInitiated) _stalled = false;
    _begin();
    _matchKeepAlive();
  }

  void _begin() {
    if (_tracking != null ||
        !state.granted ||
        _stalled ||
        _locating ||
        _reopening) {
      return;
    }
    _keptAlive = _keepers.isNotEmpty;
    _tracking = _service
        .watchFix(keepAlive: _keptAlive)
        .listen(
          _onFix,
          onError: (Object _) {
            _stalled = true;
            _cancel();
            // Turned off, or declined? Only the first ends by itself.
            refreshStatus();
          },
        );
  }

  /// The platform takes the setting when the stream opens: to change it,
  /// close and open again. The filter keeps what it knows.
  Future<void> _matchKeepAlive() async {
    final open = _tracking;
    if (open == null || _keptAlive == _keepers.isNotEmpty) return;
    _reopening = true;
    _tracking = null;
    try {
      await open.cancel();
    } catch (_) {
      // Closed by the platform already.
    } finally {
      _reopening = false;
    }
    if (ref.mounted && _holders.isNotEmpty) _begin();
  }

  void _onFix(LocationFix f) {
    if (!ref.mounted) return;
    final at = _now;
    onRawFix?.call(f, at);
    final before = state.position;
    state = state.after(f, _filter, at);
    if (state.position case final p? when !identical(p, before)) _fixed(p, at);
  }

  /// Releases [holder]'s claim; the GPS stops when nobody needs it.
  void stopTracking({Object? holder}) {
    _holders.remove(holder ?? _defaultHolder);
    _keepers.remove(holder ?? _defaultHolder);
    if (_holders.isEmpty) {
      _cancel();
    } else {
      _matchKeepAlive();
    }
  }

  void _cancel() {
    _tracking?.cancel();
    _tracking = null;
    _filter.reset();
  }

  /// Asks the OS permission (after the in-app rationale) and locates.
  Future<LocationStatus> requestAndLocate() async {
    final s = await _service.request();
    if (!ref.mounted) return s;
    _setStatus(s);
    if (s == LocationStatus.granted) await locate();
    return s;
  }

  Future<void> openSettings() async {
    if (state.status == LocationStatus.serviceDisabled) {
      await _service.openLocationSettings();
    } else {
      await _service.openAppSettings();
    }
  }
}

final locationControllerProvider =
    NotifierProvider<LocationController, LocationState>(LocationController.new);
