import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// What Google Play shows: its limits, and figures that go stale on their own.
void main() {
  const dir = 'android/fastlane/metadata/android/es-419';
  String text(String name) => File('$dir/$name.txt').readAsStringSync().trim();

  test('the texts fit in the store', () {
    expect(text('title').length, lessThanOrEqualTo(30));
    expect(text('short_description').length, lessThanOrEqualTo(80));
    expect(text('full_description').length, lessThanOrEqualTo(4000));
  });

  test('the figures are those of the network the app carries', () {
    final network = jsonDecode(
      File('assets/data/transit_uio.json').readAsStringSync(),
    ) as Map<String, dynamic>;
    final lines = (network['lines'] as List).length;
    // Without the corners: those we worked out.
    final mapped = (network['stops'] as List).where((s) => s['approx'] != true);
    final stops = '${mapped.length}'.replaceFirst(RegExp(r'(?=\d{3}$)'), '.');
    expect(
      text('full_description'),
      contains('$lines líneas y $stops paradas'),
    );
    expect(File('tool/store.py').readAsStringSync(), contains('$lines líneas'));
  });

  test('the pictures have the sizes the store takes', () {
    // Width and height are the first two numbers of a PNG's first chunk.
    (int, int) size(File f) {
      final b = f.readAsBytesSync().buffer.asByteData();
      return (b.getUint32(16), b.getUint32(20));
    }

    expect(size(File('$dir/images/icon.png')), (512, 512));
    expect(size(File('$dir/images/featureGraphic.png')), (1024, 500));
    final shots = Directory('$dir/images/phoneScreenshots')
        .listSync()
        .whereType<File>()
        .toList();
    expect(shots.length, inInclusiveRange(2, 8));
    for (final f in shots) {
      expect(size(f), (1080, 1920), reason: f.path);
    }
  });
}
