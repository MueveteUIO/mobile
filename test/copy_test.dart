// The rules of the texts that a machine can check.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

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
}
