// The styles of the map, for the site. Run it with `tool/web_map`: it goes
// through `flutter test` because the app's code needs Flutter.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:muevete_uio/features/map/vector/map_style.dart';

void main() => test('the map of the site', () {
  final out = Platform.environment['OUT']!;
  for (final (name, dark) in [('dia', false), ('noche', true)]) {
    // The site puts its own address in place of {sitio}.
    final style = mapStyle(
      dark: dark,
      files: '{sitio}',
    ).replaceAll('file://{sitio}', '{sitio}');
    File('$out/$name.json').writeAsStringSync(style);
  }
});
