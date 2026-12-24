// What the app replaces of the map engine on Android, which no widget test
// draws.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

String _res(String path) =>
    File('android/app/src/main/res/$path').readAsStringSync();

void main() {
  test('the map speaks Spanish on a phone in any language', () {
    final texts = _res('values/map_texts.xml');
    expect(texts, contains('maplibre_mapActionDescription'));
    expect(_res('values-es/map_texts.xml'), texts);
  });
}
