// Recording a trip and replaying it: the report must say what happened.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:muevete_uio/data/models/models.dart';
import 'package:muevete_uio/features/map/application/location_controller.dart';
import 'package:muevete_uio/features/planner/application/recurring_trips.dart';
import 'package:muevete_uio/features/qa/application/qa_recorder.dart';
import 'package:muevete_uio/features/qa/application/qa_report.dart';
import 'package:muevete_uio/features/qa/domain/trip_recording.dart';
import 'package:muevete_uio/features/routing/domain/routing.dart';
import 'package:muevete_uio/features/tracking/application/trip_follower.dart';

import 'fixtures/fixtures.dart';
import 'fixtures/straight_trip.dart';
import 'widgets/harness.dart' show FakeLocationService;

DateTime _at(int s) => tripStart.add(Duration(seconds: s));

QaFix _fix(int s, double north) => QaFix(
  _at(s),
  position: metres(0, north),
  accuracy: 8,
  speed: 8,
  heading: 0,
  time: _at(s),
);

/// The rider got on at second 20, off at second 395, and the bus rode at
/// 8 m/s in between. No GPS from [lostFrom] to [lostTo].
TripRecording _ride({int lostFrom = 0, int lostTo = 0}) => TripRecording([
  QaStart(
    tripStart,
    title: 'Casa a Trabajo',
    trip: straightTrip(line: miniNetwork().lines.first),
  ),
  for (var s = 0; s < 20; s++) _fix(s, 0),
  QaMarked(_at(20), mark: QaMark.boarded),
  for (var s = 20; s <= 395; s++)
    if (s < lostFrom || s >= lostTo) _fix(s, (s - 20) * 8.0),
  QaMarked(_at(395), mark: QaMark.alighted),
]);

void main() {
  test('a recording survives the file, and a line cut in half', () {
    final trip = straightTrip(line: miniNetwork().lines.first);
    final written = [
      QaStart(tripStart, title: 'A a B', build: 'abc1234', trip: trip),
      _fix(1, 0),
      QaStep(_at(2), to: 1, by: StepBy.rider),
      QaMarked(_at(3), mark: QaMark.note, text: 'Iba lleno'),
      QaRoute(_at(3), trip),
      QaScreen(_at(4), on: false),
    ];
    final file = [
      for (final e in written) jsonEncode(e.toJson()),
      '{"e":"fix","at":17',
    ].join('\n');
    final read = TripRecording.parse(file);
    expect(
      [for (final e in read.events) jsonEncode(e.toJson())],
      [for (final e in written) jsonEncode(e.toJson())],
    );
    final line = read.start!.trip!.legs.first.line!;
    expect(line.displayName, trip.legs.first.line!.displayName);
  });

  test('the report compares the app with the rider', () {
    final report = QaReport(_ride());
    final ride = report.rides.single;
    expect(ride.boardedBy, StepBy.gps);
    expect(ride.boardingDelay!.inSeconds, inInclusiveRange(0, 40));
    // Told at the stop before: 500 m at 8 m/s, about a minute.
    expect(ride.cues.keys, [TripCue.prepare, TripCue.getOff]);
    expect(ride.warning!.inSeconds, inInclusiveRange(45, 80));
    expect(report.interval, const Duration(seconds: 1));
    expect(report.accuracy, 8);
    expect(report.longestGap, const Duration(seconds: 1));
    expect(report.offRoute, 0);
  });

  test('a tunnel up to the stop leaves the last call for the stop', () {
    final report = QaReport(_ride(lostFrom: 200, lostTo: 393));
    final ride = report.rides.single;
    expect(ride.cues.keys, [TripCue.here]);
    expect(ride.warning!.inSeconds, inInclusiveRange(0, 3));
    expect(report.longestGap, const Duration(seconds: 194));
    expect(
      report.rows.map((r) => r.$1),
      containsAll(['Aviso para s6', 'Hueco más largo']),
    );
  });

  test('steps the rider tapped move the replay too', () {
    final report = QaReport(
      TripRecording([
        QaStart(tripStart, title: 'A a B', trip: straightTrip()),
        QaStep(_at(5), to: 1, by: StepBy.rider),
        // What the GPS did is worked out again, not copied.
        QaStep(_at(6), to: 5, by: StepBy.gps),
      ]),
    );
    expect(report.rides.single.boardedBy, StepBy.rider);
    expect(report.rides.single.cues, isEmpty);
  });

  test('stations the timetable passed are passed again', () {
    final metro = miniNetwork().lineById['metro_l1'];
    final report = QaReport(
      TripRecording([
        QaStart(
          tripStart,
          title: 'A a B',
          trip: straightTrip(line: metro),
        ),
        QaStep(_at(5), to: 1, by: StepBy.rider),
        for (var s = 1; s <= 5; s++)
          QaStep(_at(6 + s * 100), to: s + 1, by: StepBy.clock),
        QaStep(_at(620), to: 7, by: StepBy.rider),
      ]),
    );
    final ride = report.rides.single;
    expect(ride.boardedBy, StepBy.rider);
    expect(ride.cues.keys, [TripCue.prepare, TripCue.getOff]);
  });

  test('the replay goes on with the plan the app changed to', () {
    final line = miniNetwork().lines.first;
    final first = straightTrip();
    final report = QaReport(
      TripRecording([
        QaStart(tripStart, title: 'A a B', build: 'abc1234', trip: first),
        for (var s = 0; s < 20; s++) _fix(s, 0),
        QaRoute(_at(20), straightTrip(line: line)),
        for (var s = 20; s <= 395; s++) _fix(s, (s - 20) * 8.0),
      ]),
    );
    expect(report.rides.single.leg.line!.id, line.id);
    expect(report.rides.single.boardedBy, StepBy.gps);
    // What the rider pastes in a message.
    final lines = report.text.split('\n');
    expect(lines.first, startsWith('A a B, '));
    expect(lines.first, endsWith('(abc1234)'));
    expect(lines, hasLength(report.rows.length + 1));
  });

  test('a plan changed by mistake in a detour is not repeated', () {
    final lines = miniNetwork().lines;
    final report = QaReport(
      TripRecording([
        QaStart(
          tripStart,
          title: 'A a B',
          build: 'abc1234',
          trip: straightTrip(line: lines.first),
        ),
        for (var s = 0; s < 20; s++) _fix(s, 0),
        for (var s = 20; s <= 395; s++) ...[
          // The next street over, 200 m away, for two minutes.
          QaFix(
            _at(s),
            position: metres(s >= 120 && s < 240 ? 200 : 0, (s - 20) * 8.0),
            accuracy: 8,
            speed: 8,
            heading: 0,
            time: _at(s),
          ),
          if (s == 200) QaRoute(_at(s), straightTrip(line: lines.last)),
        ],
      ]),
    );
    expect(report.rides.single.leg.line!.id, lines.first.id);
    expect(lines.last.id, isNot(lines.first.id));
    expect(report.rides.single.cues, contains(TripCue.getOff));
  });

  test('on another bus, the marks are of that bus', () {
    final [mine, other, ...] = miniNetwork().lines;
    final stops = [
      namedStop('origin', metres(300, 400)),
      namedStop('e1', metres(900, 400)),
    ];
    final path = [for (final s in stops) s.position];
    final report = QaReport(
      TripRecording([
        QaStart(
          tripStart,
          title: 'A a B',
          trip: straightTrip(line: mine),
        ),
        for (var s = 0; s < 20; s++) _fix(s, 0),
        QaMarked(_at(20), mark: QaMark.boarded),
        QaRoute(
          _at(60),
          Itinerary(
            legs: [
              Leg(
                type: LegType.ride,
                line: other,
                from: stops.first,
                to: stops.last,
                path: path,
                duration: const Duration(seconds: 100),
                startTime: _at(60),
                distanceMeters: 600,
              ),
            ],
            duration: const Duration(seconds: 100),
            cost: 0,
            transfers: 0,
            walkMeters: 0,
            departAt: _at(60),
          ),
        ),
        for (var s = 60; s <= 135; s++)
          QaFix(
            _at(s),
            position: metres(300 + (s - 60) * 8.0, 400),
            accuracy: 8,
            time: _at(s),
          ),
        QaMarked(_at(136), mark: QaMark.alighted),
      ]),
    );
    final ride = report.rides.single;
    expect(ride.leg.line!.id, other.id);
    expect((ride.markedOn, ride.markedOff), (_at(20), _at(136)));
    expect(ride.warning, const Duration(seconds: 76));
    expect(report.rows.first.$2, 'no era el bus del plan');
  });

  group('recorder', () {
    TestWidgetsFlutterBinding.ensureInitialized();
    late Directory folder;
    setUp(() => folder = Directory.systemTemp.createTempSync('qa'));
    tearDown(() => folder.deleteSync(recursive: true));

    ProviderContainer container({required bool enabled}) {
      final c = ProviderContainer(
        overrides: [
          qaEnabledProvider.overrideWithValue(enabled),
          qaFolderProvider.overrideWithValue(() async => folder),
          clockProvider.overrideWithValue(() => tripStart),
          locationServiceProvider.overrideWithValue(FakeLocationService()),
        ],
      );
      addTearDown(c.dispose);
      return c;
    }

    test('writes each event as it happens', () async {
      final c = container(enabled: true);
      final recorder = c.read(qaRecorderProvider.notifier);
      final trip = Object();
      await recorder.start(trip, title: 'A a B', trip: straightTrip());
      c.read(locationControllerProvider.notifier).onRawFix!(
        LocationFix(metres(0, 0), accuracy: 5),
        _at(1),
      );
      recorder
        ..step(1, StepBy.rider)
        ..mark(QaMark.boarded);
      // Still recording: nothing waits for the end of the trip.
      final file = folder.listSync().single as File;
      expect(file.path, endsWith('2027-01-04T070000.jsonl'));
      expect(TripRecording.parse(file.readAsStringSync()).events, [
        isA<QaStart>(),
        isA<QaFix>(),
        isA<QaStep>(),
        isA<QaMarked>(),
      ]);
      // The screen of an older trip going away does not stop this one.
      await recorder.stop(Object());
      expect(c.read(qaRecorderProvider), isNotNull);
      await recorder.stop(trip);
      expect(c.read(qaRecorderProvider), isNull);
    });

    test('never writes in the store build', () async {
      final c = container(enabled: false);
      await c
          .read(qaRecorderProvider.notifier)
          .start(Object(), title: 'A a B', trip: straightTrip());
      expect(c.read(qaRecorderProvider), isNull);
      expect(folder.listSync(), isEmpty);
      expect(c.read(locationControllerProvider.notifier).onRawFix, isNull);
    });
  });

  test('a line keeps the names riders use through its own JSON', () {
    for (final l in miniNetwork().lines) {
      final back = TransitLine.fromJson(l.toJson());
      expect(back.displayName, l.displayName);
      expect(back.badgeLabel, l.badgeLabel);
    }
  });
}
