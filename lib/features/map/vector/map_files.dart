import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

/// The map of Quito that travels with the app: its streets, its letters and
/// its pictograms (`assets/map`).
///
/// The map engine only opens files, not what is packed inside the app, so
/// [unpack] puts them on the phone once per version. From then on the map
/// needs no signal and spends no data.
abstract final class MapFiles {
  static const _assets = 'assets/map/';

  /// Where they are. Null until [unpack] ends, or if the phone had no room:
  /// then the same style draws the map of OpenFreeMap, with signal.
  static String? folder;

  /// Unpacks the files if this version of the map is not on the phone yet.
  /// [into] and [bundle] are for tests.
  static Future<void> unpack({Directory? into, AssetBundle? bundle}) async {
    final from = bundle ?? rootBundle;
    try {
      final version = (await from.loadString('${_assets}version.txt')).trim();
      final home = into ?? await getApplicationSupportDirectory();
      final done = Directory('${home.path}/mapa-$version');
      if (!done.existsSync()) await _copy(from, home, done);
      folder = done.path;
    } on Object catch (e) {
      debugPrint('MapFiles: $e');
    }
  }

  static Future<void> _copy(
    AssetBundle from,
    Directory home,
    Directory done,
  ) async {
    // Whatever an older version or a copy cut short left behind.
    if (home.existsSync()) {
      for (final old in home.listSync().whereType<Directory>()) {
        if (_name(old).startsWith('mapa-')) old.deleteSync(recursive: true);
      }
    }
    final half = Directory('${done.path}.parte');
    final files = await AssetManifest.loadFromAssetBundle(from);
    for (final asset in files.listAssets()) {
      if (!asset.startsWith(_assets)) continue;
      final data = await from.load(asset);
      final file = File('${half.path}/${asset.substring(_assets.length)}');
      await file.parent.create(recursive: true);
      await file.writeAsBytes(Uint8List.sublistView(data));
    }
    // Its final name says that it is whole.
    await half.rename(done.path);
  }

  static String _name(Directory d) =>
      d.uri.pathSegments.lastWhere((s) => s.isNotEmpty);
}
