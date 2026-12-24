// What the app replaces of the map engine on Android, which no widget test
// draws.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:muevete_uio/core/brand/mark_shape.dart';

String _res(String path) =>
    File('android/app/src/main/res/$path').readAsStringSync();

void main() {
  test('the map speaks Spanish on a phone in any language', () {
    final texts = _res('values/map_texts.xml');
    expect(texts, contains('maplibre_mapActionDescription'));
    expect(_res('values-es/map_texts.xml'), texts);
  });

  test('only the shared pictures leave the app', () {
    const main = 'android/app/src/main';
    final manifest = File('$main/AndroidManifest.xml').readAsStringSync();
    final provider = RegExp(
      '<provider.*?</provider>',
      dotAll: true,
    ).firstMatch(manifest)![0]!;
    expect(provider, contains(r'android:authorities="${applicationId}.share"'));
    expect(provider, contains('android:exported="false"'));
    expect(
      RegExp('<[a-z-]+-path .*')
          .allMatches(_res('xml/share_paths.xml'))
          .single[0],
      '<cache-path name="share" path="share/" />',
    );
    final activity = File('$main/kotlin/ec/mueveteuio/app/MainActivity.kt')
        .readAsStringSync();
    expect(activity, contains('File(cacheDir, "share")'));
    expect(activity, contains(r'"$packageName.share"'));
  });

  test('the app starts with its mark, and never keeps anyone waiting', () {
    final route = MarkShape.route
        .map((p) => '${p.dx},${p.dy}'.replaceAll('.0', ''))
        .join(' ');
    expect(_res('drawable/splash_trip.xml'), contains('M$route'));
    for (final theme in ['values-v31', 'values-night-v31']) {
      final styles = _res('$theme/styles.xml');
      expect(styles, contains('@drawable/splash_trip'));
      // More than a second and Android cuts it.
      final ms = RegExp(r'AnimationDuration">(\d+)<').firstMatch(styles)!;
      expect(int.parse(ms[1]!), lessThanOrEqualTo(1000));
    }
  });
}
