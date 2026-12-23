import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

import '../../../core/clock.dart';
import '../../map/application/location_controller.dart';
import '../../routing/domain/itinerary.dart';
import '../domain/trip_recording.dart';

/// QA builds (`--dart-define=MUEVETE_QA=true`, see tool/qa) record the trips
/// of whoever is testing, on their phone. The store build never does.
const bool kQa = bool.fromEnvironment('MUEVETE_QA');

/// The commit of this build.
const String kQaBuild = String.fromEnvironment('MUEVETE_BUILD');

final qaEnabledProvider = Provider<bool>((ref) => kQa);

/// Where recordings go: a folder that `adb pull` can read and other apps
/// cannot.
final qaFolderProvider = Provider<Future<Directory> Function()>(
  (ref) => () async {
    final base =
        (Platform.isAndroid ? await getExternalStorageDirectory() : null) ??
        await getApplicationDocumentsDirectory();
    return Directory('${base.path}/qa').create(recursive: true);
  },
);

/// Writes a [TripRecording] while it happens. The state is the recording
/// under way, or null.
class QaRecorder extends Notifier<QaStart?> {
  RandomAccessFile? _file;
  AppLifecycleListener? _life;

  /// Who started it. A new trip opens before the old screen is gone, and
  /// that one must not stop this recording.
  Object? _by;

  @override
  QaStart? build() {
    ref.onDispose(_close);
    return null;
  }

  Future<void> start(
    Object by, {
    required String title,
    Itinerary? trip,
  }) async {
    if (!ref.read(qaEnabledProvider)) return;
    _close();
    _by = by;
    final folder = await ref.read(qaFolderProvider)();
    if (!ref.mounted || !identical(_by, by)) return;
    final now = ref.read(clockProvider)();
    final name = now.toIso8601String().substring(0, 19).replaceAll(':', '');
    _file = File('${folder.path}/$name.jsonl')
        .openSync(mode: FileMode.writeOnlyAppend);
    final start = QaStart(now, title: title, build: kQaBuild, trip: trip);
    _write(start);
    _life = AppLifecycleListener(
      onHide: () => _write(QaScreen(_now, on: false)),
      onShow: () => _write(QaScreen(_now, on: true)),
    );
    ref.read(locationControllerProvider.notifier).onRawFix = (f, at) => _write(
      QaFix(
        at,
        position: f.position,
        accuracy: f.accuracy,
        speed: f.speed,
        heading: f.heading,
        time: f.time,
      ),
    );
    state = start;
  }

  void route(Itinerary trip) => _write(QaRoute(_now, trip));

  void step(int to, StepBy by) => _write(QaStep(_now, to: to, by: by));

  void mark(QaMark mark, [String text = '']) =>
      _write(QaMarked(_now, mark: mark, text: text));

  Future<void> stop(Object by) async {
    if (!identical(_by, by)) return;
    _close();
    // Screens call this from dispose(), where providers cannot change.
    await null;
    if (ref.mounted && _by == null) state = null;
  }

  DateTime get _now => ref.read(clockProvider)();

  /// Straight to the file: a trip ends as often with a dead battery as with
  /// the button.
  void _write(QaEvent e) =>
      _file?.writeStringSync('${jsonEncode(e.toJson())}\n');

  void _close() {
    _by = null;
    _life?.dispose();
    _life = null;
    _file?.closeSync();
    _file = null;
  }
}

final qaRecorderProvider = NotifierProvider<QaRecorder, QaStart?>(
  QaRecorder.new,
);
