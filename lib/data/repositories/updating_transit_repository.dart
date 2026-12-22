import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../api/muevete_api.dart';
import '../models/models.dart';
import 'transit_repository.dart';

/// The network that ships with the app, replaced by a newer one from the API
/// when there is one. The app always opens at once and without signal; what
/// was downloaded takes effect the next time it starts, never mid-trip.
class UpdatingTransitRepository implements TransitRepository {
  UpdatingTransitRepository({
    required this.bundled,
    required this.api,
    required this.folder,
    required this.readEtag,
    required this.writeEtag,
  });

  final TransitRepository bundled;
  final MueveteApi api;
  final Future<Directory> Function() folder;
  final String? Function() readEtag;
  final Future<Object?> Function(String?) writeEtag;

  Future<TransitNetwork>? _cache;
  Future<bool>? _updating;

  Future<File> _file() async => File('${(await folder()).path}/network.json');

  @override
  Future<TransitNetwork> load() => _cache ??= _load().onError((e, st) {
    _cache = null; // allow retry
    Error.throwWithStackTrace(e!, st);
  });

  Future<TransitNetwork> _load() async {
    final shipped = await bundled.load();
    var current = shipped;
    try {
      final f = await _file();
      if (f.existsSync()) {
        final saved = await compute(
          TransitNetwork.parse,
          await f.readAsString(),
          debugLabel: 'parseSavedNetwork',
        );
        // After an app update the bundled copy may be the newer one.
        if (compareVersions(saved.meta.version, shipped.meta.version) >= 0) {
          current = saved;
        }
      }
    } catch (e) {
      debugPrint('Saved network unusable, using the bundled one ($e)');
    }
    unawaited(update(current));
    return current;
  }

  /// "2026.11.10" is newer than "2026.11.9".
  @visibleForTesting
  static int compareVersions(String a, String b) {
    final x = a.split('.'), y = b.split('.');
    for (var i = 0; i < x.length || i < y.length; i++) {
      int part(List<String> v) => i < v.length ? int.tryParse(v[i]) ?? 0 : 0;
      final c = part(x).compareTo(part(y));
      if (c != 0) return c;
    }
    return 0;
  }

  /// Downloads a newer network, if any, for the next start. One at a time:
  /// two would write over the same file.
  Future<bool> update(TransitNetwork current) =>
      _updating ??= _update(current).whenComplete(() => _updating = null);

  Future<bool> _update(TransitNetwork current) async {
    try {
      final f = await _file();
      final news = await api.network(f.existsSync() ? readEtag() : null);
      if (news == null) return false;
      final parsed = await compute(TransitNetwork.parse, news.json);
      // A half-empty answer is a broken server, not a city without buses.
      if (parsed.lines.length < current.lines.length * 0.7) return false;
      final tmp = File('${f.path}.tmp');
      await tmp.writeAsString(news.json, flush: true);
      await tmp.rename(f.path);
      await writeEtag(news.etag);
      return true;
    } catch (e) {
      debugPrint('Network not updated ($e)');
      return false;
    }
  }
}
