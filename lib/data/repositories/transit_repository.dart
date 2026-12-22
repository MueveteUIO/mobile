import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../models/models.dart';

/// Source of the transit network (offline asset today; GTFS/Firebase later).
abstract class TransitRepository {
  /// Loads (and caches) the network.
  Future<TransitNetwork> load();
}

/// Loads `assets/data/transit_uio.json` and parses it in a background
/// isolate via [compute]. The result is cached for the repository lifetime.
class AssetTransitRepository implements TransitRepository {
  /// Creates the repository. [bundle] defaults to [rootBundle].
  AssetTransitRepository({
    AssetBundle? bundle,
    this.assetPath = defaultAssetPath,
  }) : _bundle = bundle ?? rootBundle;

  /// Default dataset location.
  static const String defaultAssetPath = 'assets/data/transit_uio.json';

  /// Asset path to load.
  final String assetPath;
  final AssetBundle _bundle;
  Future<TransitNetwork>? _cache;

  @override
  Future<TransitNetwork> load() =>
      _cache ??= _load().catchError((Object e, StackTrace st) {
        _cache = null; // allow retry
        Error.throwWithStackTrace(e, st);
      });

  Future<TransitNetwork> _load() async {
    final raw = await _bundle.loadString(assetPath, cache: false);
    // Small payloads are cheaper to parse inline than to spawn an isolate.
    if (raw.length < 20000) return TransitNetwork.parse(raw);
    return compute(
      TransitNetwork.parse,
      raw,
      debugLabel: 'parseTransitNetwork',
    );
  }
}

/// In-memory repository, handy for tests and previews.
class StaticTransitRepository implements TransitRepository {
  /// Wraps an already-built [network].
  StaticTransitRepository(this.network);

  /// The network returned by [load].
  final TransitNetwork network;

  @override
  Future<TransitNetwork> load() async => network;
}
