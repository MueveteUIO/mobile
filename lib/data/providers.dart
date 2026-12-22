import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:path_provider/path_provider.dart';

import '../core/clock.dart';
import 'api/muevete_api.dart';
import 'models/models.dart';
import 'repositories/api_reports_repository.dart';
import 'repositories/firestore_reports_repository.dart';
import 'repositories/reports_repository.dart';
import 'repositories/transit_repository.dart';
import 'repositories/updating_transit_repository.dart';
import 'storage.dart';

export 'models/models.dart';
export 'repositories/firestore_reports_repository.dart';
export 'repositories/reports_repository.dart';
export 'repositories/transit_repository.dart';
export 'storage.dart';

/// The MuéveteUIO API, or null in a build without one: the app is complete on
/// its own, the API adds what other riders know.
final mueveteApiProvider = Provider<MueveteApi?>((ref) {
  final base = Uri.tryParse(MueveteApi.configuredUrl);
  if (base == null || !base.hasAuthority) return null;
  const key = 'api.installId';
  final prefs = ref.watch(sharedPreferencesProvider);
  var id = prefs.getString(key);
  if (id == null) prefs.setString(key, id = MueveteApi.newInstallId());
  final api = MueveteApi(base, installId: id);
  ref.onDispose(api.close);
  return api;
});

/// Transit data source (override in tests with [StaticTransitRepository]).
final transitRepositoryProvider = Provider<TransitRepository>((ref) {
  final bundled = AssetTransitRepository();
  final api = ref.watch(mueveteApiProvider);
  if (api == null) return bundled;
  const key = 'network.etag';
  final prefs = ref.watch(sharedPreferencesProvider);
  return UpdatingTransitRepository(
    bundled: bundled,
    api: api,
    folder: getApplicationSupportDirectory,
    readEtag: () => prefs.getString(key),
    writeEtag: (v) => prefs.setString(key, v ?? ''),
  );
});

/// The loaded transit network.
final transitNetworkProvider = FutureProvider<TransitNetwork>(
  (ref) => ref.watch(transitRepositoryProvider).load(),
);

/// Whether Firebase was initialized at startup (set in `main.dart`). When
/// `false` (web preview, tests, offline first launch) reports stay local.
final firebaseReadyProvider = Provider<bool>((ref) => false);

/// Whether the local reports repository should simulate community activity
/// (only used when Firebase is not available). Override with `false` in tests.
final simulateReportsProvider = Provider<bool>((ref) => true);

/// Reports repository: the API when this build has one, else shared Cloud
/// Firestore when Firebase is ready, otherwise in-memory with 30 min expiry (and optional demo simulation).
final reportsRepositoryProvider = Provider<ReportsRepository>((ref) {
  if (ref.watch(mueveteApiProvider) case final api?) {
    final repo = ApiReportsRepository(api, clock: ref.watch(clockProvider));
    ref.onDispose(repo.dispose);
    return repo;
  }
  if (ref.watch(firebaseReadyProvider)) {
    return FirestoreReportsRepository(
      firestore: FirebaseFirestore.instance,
      auth: FirebaseAuth.instance,
    );
  }
  final simulate = ref.watch(simulateReportsProvider);
  final repo = InMemoryReportsRepository(simulate: simulate);
  if (simulate) {
    // Give the simulator real stops/lines once the network is available.
    ref.listen(transitNetworkProvider, (_, next) {
      final network = next.value;
      if (network != null) repo.network = network;
    }, fireImmediately: true);
    repo.seedDemo();
  }
  ref.onDispose(repo.dispose);
  return repo;
});

/// Query for [nearbyReportsProvider].
class NearbyQuery {
  /// Creates a query.
  const NearbyQuery(this.center, {this.radiusM = 2000});

  /// Center.
  final LatLng center;

  /// Radius in meters.
  final double radiusM;

  @override
  bool operator ==(Object other) =>
      other is NearbyQuery &&
      other.center == center &&
      other.radiusM == radiusM;

  @override
  int get hashCode => Object.hash(center, radiusM);
}

/// Live reports around a point.
final nearbyReportsProvider = StreamProvider.autoDispose
    .family<List<UserReport>, NearbyQuery>((ref, q) {
      return ref
          .watch(reportsRepositoryProvider)
          .watchNearby(q.center, q.radiusM);
    });
