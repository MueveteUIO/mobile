// Prints the report of each trip in qa/. Run it with `tool/qa report`: it
// goes through `flutter test` because the app's code needs Flutter.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:muevete_uio/data/models/models.dart';
import 'package:muevete_uio/features/qa/application/qa_report.dart';
import 'package:muevete_uio/features/qa/domain/trip_recording.dart';
import 'package:muevete_uio/features/routing/domain/routing.dart';

void main() {
  test('report', () {
    final files =
        Directory('qa')
            .listSync()
            .whereType<File>()
            .where((f) => f.path.endsWith('.jsonl'))
            .toList()
          ..sort((a, b) => a.path.compareTo(b.path));
    // The walks of the replay go by the same streets as on the phone.
    final graph = NetworkGraph.build(
      TransitNetwork.parse(
        File('assets/data/transit_uio.json').readAsStringSync(),
      ),
      config: const RoutingConfig(),
      streets: StreetGraph.parse(
        File('assets/data/walk_uio.bin').readAsBytesSync(),
      ),
    );
    final out = StringBuffer();
    for (final f in files) {
      final recording = TripRecording.parse(f.readAsStringSync());
      final start = recording.start;
      if (start == null) continue;
      out.writeln('\n${start.at}  ${start.title}  (${start.build})');
      for (final (label, value) in QaReport(
        recording,
        walks: graph.walks,
      ).rows) {
        out.writeln('  $label: $value');
      }
    }
    stdout.writeln(files.isEmpty ? 'No hay viajes grabados.' : out);
  });
}
