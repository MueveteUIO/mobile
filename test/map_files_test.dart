import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:muevete_uio/features/map/vector/map_files.dart';
import 'package:muevete_uio/features/map/vector/map_style.dart';

/// The app's files, as if this were [version] of the map.
class _Bundle extends CachingAssetBundle {
  _Bundle(this.version, {this.missing});

  final String version;

  /// A file that cannot be read.
  final String? missing;
  int reads = 0;

  @override
  Future<ByteData> load(String key) {
    if (missing != null && key.endsWith(missing!)) {
      throw FileSystemException(key);
    }
    if (key.endsWith('version.txt')) {
      return Future.value(ByteData.sublistView(utf8.encode('$version\n')));
    }
    if (key.startsWith('assets/map/')) reads++;
    return rootBundle.load(key);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory home;

  setUp(() => home = Directory.systemTemp.createTempSync('mapa'));
  tearDown(() {
    MapFiles.folder = null;
    home.deleteSync(recursive: true);
  });

  List<String> folders() => [
    for (final d in home.listSync().whereType<Directory>())
      d.uri.pathSegments.lastWhere((s) => s.isNotEmpty),
  ];

  /// Every file of the map, as the engine will ask for it.
  Set<String> packed() => {
    for (final f in Directory('assets/map').listSync(recursive: true))
      if (f is File)
        f.path.replaceAll(r'\', '/').substring('assets/map/'.length),
  };

  test('every file of the map gets to the phone, byte by byte', () async {
    await MapFiles.unpack(into: home, bundle: _Bundle('uno'));

    expect(folders(), ['mapa-uno']);
    expect(MapFiles.folder, endsWith('mapa-uno'));
    // `pubspec.yaml` lists the folders one by one: one left out is caught here.
    for (final name in packed()..remove('version.txt')) {
      expect(
        File('${MapFiles.folder}/$name').readAsBytesSync(),
        File('assets/map/$name').readAsBytesSync(),
        reason: name,
      );
    }
  });

  test('the next time it is already there', () async {
    await MapFiles.unpack(into: home, bundle: _Bundle('uno'));
    MapFiles.folder = null;
    final again = _Bundle('uno');
    await MapFiles.unpack(into: home, bundle: again);

    expect(MapFiles.folder, endsWith('mapa-uno'));
    expect(again.reads, 0);
  });

  test('a new map takes the place of the old one and of a cut copy', () async {
    await MapFiles.unpack(into: home, bundle: _Bundle('uno'));
    Directory('${home.path}/mapa-dos.parte').createSync();
    final mine = Directory('${home.path}/viajes')..createSync();
    await MapFiles.unpack(into: home, bundle: _Bundle('dos'));

    expect(folders()..sort(), ['mapa-dos', 'viajes']);
    expect(mine.existsSync(), isTrue);
  });

  test('if it does not fit, the map comes from the network', () async {
    await MapFiles.unpack(
      into: home,
      bundle: _Bundle('uno', missing: 'map_uio.pmtiles'),
    );

    // Half a map is worse than none: the engine would show blanks.
    expect(MapFiles.folder, isNull);
    expect(folders(), isNot(contains('mapa-uno')));
    expect(mapStyle(dark: false, files: MapFiles.folder), contains('https://'));
  });

  test('the version is of these very files', () async {
    final all = BytesBuilder();
    for (final name in packed().toList()..sort()) {
      if (name == 'version.txt') continue;
      all
        ..add(utf8.encode('./$name\n'))
        ..add(File('assets/map/$name').readAsBytesSync());
    }
    expect(
      File('assets/map/version.txt').readAsStringSync().trim(),
      '${sha256.convert(all.takeBytes())}'.substring(0, 12),
      reason: 'Run tool/map_version',
    );
  });
}
