// The rules of the texts that a machine can check.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:muevete_uio/core/widgets/formatters.dart';

void main() {
  // Middle dots glue facts together instead of saying them. A comma, a
  // "a las" or another line does it better.
  test('no text joins its parts with dots', () {
    final dots = RegExp('[\\u00b7\\u2022]');
    final found = [
      for (final dir in ['lib', 'docs', 'assets/data'])
        for (final f in Directory(dir).listSync(recursive: true))
          if (f is File && RegExp(r'\.(dart|md|json)$').hasMatch(f.path))
            if (dots.hasMatch(f.readAsStringSync())) f.path,
      for (final f in Directory('.').listSync())
        if (f is File && f.path.endsWith('.md'))
          if (dots.hasMatch(f.readAsStringSync())) f.path,
    ];
    expect(found, isEmpty);
  });

  test('nobody arrives "in 0 minutes"', () {
    final at = DateTime(2027, 1, 4, 8, 25);
    String left(int seconds) =>
        Fmt.arrival(at, now: at.subtract(Duration(seconds: seconds)));
    expect(left(12 * 60), 'Llegas 08:25, en 12 min');
    expect(left(30), 'Llegas 08:25, en 1 min');
    expect(left(29), 'Llegas 08:25');
    expect(left(-40), 'Llegas 08:25');
    expect(Fmt.arrival(at, now: at, about: true), 'Llegas ~08:25');
  });
}
